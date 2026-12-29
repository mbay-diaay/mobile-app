import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/data/local/app_database.dart';
import 'package:mbay_diaay/app/data/local/local_cipher.dart';
import 'package:mbay_diaay/app/io/local_fs_io.dart';
import 'package:mbay_diaay/app/services/session_service.dart';

/// Photos en attente (CNI, dossiers, opérations) : chiffrées, puis effacées.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final key = List<int>.generate(32, (i) => i * 7 % 256);
  // Vraie image PNG d'un pixel.
  final photo = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');
  late Directory root;
  late File shot;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('mbay_photos');
    shot = File('${root.path}/shot.jpg')..writeAsBytesSync(photo);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => root.path);
    LocalCipher.useKey(key);
  });
  tearDown(() async {
    LocalCipher.reset();
    Get.reset();
    if (root.existsSync()) await root.delete(recursive: true);
  });

  Future<Uint8List> sent(String path) async =>
      (await localMultipartFile('file', path)).finalize().toBytes();

  test('illisible sur le téléphone, envoyée normale au serveur', () async {
    final path = await persistLocalPhoto(shot.path, side: 'front');
    final onDisk = File(path).readAsBytesSync();
    expect(latin1.decode(onDisk), isNot(contains(latin1.decode(photo))));
    expect(latin1.decode(onDisk).startsWith('MBENC2'), isTrue);
    expect(await sent(path), photo);
    final part = await localMultipartFile('file', path);
    expect(part.length, photo.length);
    expect(part.filename, endsWith('_front.jpg'));
    // La photo d'origine reste au formulaire tant que l'app est ouverte.
    expect(shot.existsSync(), isTrue);
  });

  test('sans clé : gardée en clair, puis chiffrée au passage suivant',
      () async {
    LocalCipher.reset();
    final path = await persistLocalPhoto(shot.path, side: 'front');
    expect(File(path).readAsBytesSync(), photo);
    LocalCipher.useKey(key);
    await sealStoredPhotos();
    expect(File(path).readAsBytesSync(), isNot(photo));
    expect(await sent(path), photo);
    final once = File(path).readAsBytesSync();
    await sealStoredPhotos();
    expect(File(path).readAsBytesSync(), once);
  });

  test('clé perdue : on demande de reprendre la photo', () async {
    final path = await persistLocalPhoto(shot.path, side: 'front');
    LocalCipher.useKey(List<int>.filled(32, 9));
    await expectLater(
        sent(path),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', startsWith('PHOTO:'))));
  });

  testWidgets('aperçu d’une photo chiffrée', (tester) async {
    await tester.runAsync(() async {
      final path = await persistLocalPhoto(shot.path, side: 'front');
      await tester.pumpWidget(MaterialApp(home: localPathImage(path)));
      for (var i = 0; i < 40 && find.byType(Image).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('dossier de l’app déplacé (mise à jour) : photo retrouvée', () async {
    final saved = await persistLocalPhoto(shot.path, side: 'front');
    final before = root;
    root = await Directory.systemTemp.createTemp('mbay_moved');
    await Directory('${before.path}/cni').rename('${root.path}/cni');
    await before.delete(recursive: true);
    expect(File(saved).existsSync(), isFalse);

    await preparePhotoFolder();
    expect(localFileExists(saved), isTrue);
    expect(await localFileLength(saved), greaterThan(photo.length));
    expect(await sent(saved), photo);
    await deleteLocalFile(saved);
    expect(await storedPhotos(), isEmpty);
    // Vraiment absente, ou hors du dossier des photos : jamais confondue.
    expect(localFileExists(saved), isFalse);
    expect(localFileExists('/ailleurs/1_front.jpg'), isFalse);
  });

  group('tri des photos', () {
    late AppDatabase db;
    late SessionService session;

    /// Photo rangée il y a [age], attendue par une saisie de statut [status].
    Future<File> stored(String side, Duration age, {String? status}) async {
      final millis = DateTime.now().subtract(age).millisecondsSinceEpoch;
      final file = File('${root.path}/cni/${millis}_$side.jpg');
      await file.create(recursive: true);
      await file.writeAsBytes(photo);
      if (status != null) {
        await db.enqueueOutbox(
          clientMutationId: 'piece:$side',
          entity: 'http',
          operation: 'post',
          payloadJson: jsonEncode({'filePath': file.path}),
        );
        final row = (await db.outboxByMutationId('piece:$side'))!;
        await db.markOutbox(row.id, status: status);
      }
      return file;
    }

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      Get.put(db);
      session = SessionService();
    });
    tearDown(() => db.close());

    test('envoyée : effacée. En attente, bloquée ou refusée : gardée',
        () async {
      const day = Duration(days: 1);
      final gone = await stored('sent', day, status: 'sent');
      final orphan = await stored('orphan', day);
      final kept = [
        await stored('pending', day, status: 'pending'),
        await stored('dead', day, status: 'dead'),
        await stored('refused', day, status: 'refused'),
        // Saisie peut-être en cours d'enregistrement.
        await stored('fresh', const Duration(minutes: 5)),
      ];
      await session.tidyStoredPhotos();
      expect(gone.existsSync(), isFalse);
      expect(orphan.existsSync(), isFalse);
      for (final file in kept) {
        expect(file.existsSync(), isTrue, reason: file.path);
        expect(file.readAsBytesSync(), isNot(photo), reason: 'chiffrée');
        expect(await sent(file.path), photo);
      }
    });

    test('contenu des saisies illisible : aucune photo effacée', () async {
      final waiting =
          await stored('pending', const Duration(days: 1), status: 'pending');
      LocalCipher.reset();
      await session.tidyStoredPhotos();
      expect(waiting.existsSync(), isTrue);
    });
  });

  test('copies temporaires : seules les images d’avant le lancement partent',
      () async {
    final launch = DateTime.now();
    File at(String name, Duration age) => File('${root.path}/tmp/$name')
      ..createSync(recursive: true)
      ..setLastModifiedSync(launch.subtract(age));
    const hour = Duration(hours: 1);
    final old = [at('image_picker_1.jpg', hour), at('uuid/pick.PNG', hour)];
    final kept = [
      at('new.jpg', -hour),
      at('tiles.db', hour),
      at('a/b/deep.jpg', hour),
    ];
    await dropImagesIn(Directory('${root.path}/tmp'), launch);
    expect(old.where((f) => f.existsSync()), isEmpty);
    expect(kept.every((f) => f.existsSync()), isTrue);
  });
}
