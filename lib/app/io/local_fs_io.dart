import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/local/local_cipher.dart';

/// Dossier actuel des photos, connu dès le lancement ([preparePhotoFolder]).
String? _photoFolder;

/// À appeler au lancement, avant la file d'envoi.
Future<void> preparePhotoFolder() async {
  try {
    await _photoDirectory();
  } catch (e) {
    debugPrint('[ERROR][preparePhotoFolder] $e');
  }
}

Future<Directory> _photoDirectory() async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(docs.path, 'cni'));
  _photoFolder = dir.path;
  return dir;
}

/// Fichier désigné par un chemin enregistré.
///
/// Le dossier de l'application peut changer de place : mise à jour sur iPhone,
/// application déplacée ou téléphone restauré sur Android. Une photo rangée est
/// alors retrouvée par son nom dans le dossier actuel.
File _localFile(String path) {
  final file = File(path);
  final folder = _photoFolder;
  if (folder == null ||
      p.basename(p.dirname(path)) != 'cni' ||
      file.existsSync()) {
    return file;
  }
  final moved = File(p.join(folder, p.basename(path)));
  return moved.existsSync() ? moved : file;
}

/// Fichier local présent (mobile / desktop).
bool localFileExists(String path) => _localFile(path).existsSync();

/// Taille d'un fichier local, en octets.
Future<int> localFileLength(String path) => _localFile(path).length();

/// Copie une photo hors du cache temporaire vers le stockage de l'app, chiffrée.
Future<String> persistLocalPhoto(String tempPath,
    {required String side}) async {
  final dir = await _photoDirectory();
  if (!await dir.exists()) await dir.create(recursive: true);
  final dest = File(
      p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}_$side.jpg'));
  if (!await _sealInto(File(tempPath), dest)) {
    await File(tempPath).copy(dest.path);
  }
  return dest.path;
}

/// Photos rangées par [persistLocalPhoto] (dossier Documents/cni).
Future<List<String>> storedPhotos() async {
  final dir = await _photoDirectory();
  if (!await dir.exists()) return const [];
  return [
    await for (final f in dir.list())
      if (f is File) f.path
  ];
}

/// Efface un fichier local s'il existe encore (photos CNI après envoi).
Future<void> deleteLocalFile(String path) async {
  if (path.isEmpty) return;
  final file = _localFile(path);
  if (await file.exists()) await file.delete();
}

/// Pièce jointe multipart depuis un chemin disque.
///
/// Le serveur reçoit la photo normale : elle n'est chiffrée que sur le téléphone.
Future<http.MultipartFile> localMultipartFile(String field, String path) async {
  final file = _localFile(path);
  if (!_isSealedFile(file)) {
    return http.MultipartFile.fromPath(field, file.path);
  }
  return http.MultipartFile.fromBytes(field, await _openFile(file.path),
      filename: p.basename(path));
}

/// Aperçu d'une photo locale.
Widget localPathImage(String path, {BoxFit? fit}) {
  final file = _localFile(path);
  if (file.existsSync() && _isSealedFile(file)) {
    return _SealedImage(file.path, key: ValueKey(file.path), fit: fit);
  }
  return Image.file(file, fit: fit, errorBuilder: _noImage);
}

Widget _noImage(BuildContext context, Object error, StackTrace? stack) =>
    const SizedBox.shrink();

/// Aperçu d'une photo chiffrée : lue en mémoire, jamais réécrite en clair.
class _SealedImage extends StatefulWidget {
  const _SealedImage(this.path, {super.key, this.fit});
  final String path;
  final BoxFit? fit;

  @override
  State<_SealedImage> createState() => _SealedImageState();
}

class _SealedImageState extends State<_SealedImage> {
  late final _bytes = _openFile(widget.path);

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _bytes,
        builder: (context, snapshot) => snapshot.data == null
            ? const SizedBox.shrink()
            : Image.memory(snapshot.data!,
                fit: widget.fit, errorBuilder: _noImage),
      );
}

/// Début d'une photo chiffrée (une photo JPEG commence autrement).
const _header = [0x4D, 0x42, 0x45, 0x4E, 0x43, 0x32]; // MBENC2

bool _isSealedFile(File file) {
  final reader = file.openSync();
  try {
    return listEquals(reader.readSync(_header.length), _header);
  } finally {
    reader.closeSync();
  }
}

/// Écrit [source] chiffré dans [target]. `false` sans clé.
/// Le fichier final n'apparaît que complet, même si l'app est coupée.
Future<bool> _sealInto(File source, File target) async {
  final key = LocalCipher.keyBytes;
  if (key == null) return false;
  final sealed = await compute(_seal, (key, await source.readAsBytes()));
  final partial = File('${target.path}.tmp');
  await partial.writeAsBytes(sealed, flush: true);
  await partial.rename(target.path);
  return true;
}

Uint8List _seal((List<int>, Uint8List) job) {
  LocalCipher.useKey(job.$1);
  return Uint8List.fromList([..._header, ...LocalCipher.sealBytes(job.$2)]);
}

Future<Uint8List> _openFile(String path) async {
  final key = LocalCipher.keyBytes;
  // Coffre du téléphone muet : la photo attend le prochain lancement.
  if (key == null) throw StateError('WAIT: Photo pas encore lisible');
  final clear = await compute(_open, (key, await File(path).readAsBytes()));
  if (clear == null) {
    throw StateError('PHOTO: Photo illisible sur ce téléphone. Reprenez-la.');
  }
  return clear;
}

Uint8List? _open((List<int>, Uint8List) job) {
  LocalCipher.useKey(job.$1);
  return LocalCipher.openBytes(Uint8List.sublistView(job.$2, _header.length));
}

/// Chiffre les photos rangées en clair par une ancienne version.
Future<void> sealStoredPhotos() async {
  if (!LocalCipher.ready) return;
  for (final path in await storedPhotos()) {
    try {
      final file = File(path);
      if (path.endsWith('.tmp') || _isSealedFile(file)) continue;
      await _sealInto(file, file);
    } catch (e) {
      debugPrint('[ERROR][sealStoredPhotos] $e');
    }
  }
}

/// Date de rangement d'une photo ([persistLocalPhoto] la met dans le nom).
DateTime? storedPhotoDate(String path) {
  final millis = int.tryParse(p.basename(path).split('_').first);
  return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
}

/// Efface les copies en clair laissées par l'appareil photo ou la galerie dans
/// le dossier temporaire, avant [before] (le lancement : plus rien ne s'en
/// sert). Téléphones seulement : ailleurs, le chemin peut être l'original.
Future<void> dropPickerLeftovers(DateTime before) async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  final folders = {
    (await getTemporaryDirectory()).path,
    Directory.systemTemp.path,
  };
  for (final folder in folders) {
    await dropImagesIn(Directory(folder), before);
  }
}

/// Images de [folder] et de ses sous-dossiers directs, plus vieilles que [before].
@visibleForTesting
Future<void> dropImagesIn(Directory folder, DateTime before,
    {bool nested = true}) async {
  const images = {'.jpg', '.jpeg', '.png', '.heic', '.webp'};
  try {
    if (!await folder.exists()) return;
    await for (final entry in folder.list(followLinks: false)) {
      if (entry is Directory && nested) {
        await dropImagesIn(entry, before, nested: false);
      } else if (entry is File &&
          images.contains(p.extension(entry.path).toLowerCase()) &&
          (await entry.lastModified()).isBefore(before)) {
        await entry.delete();
      }
    }
  } catch (e) {
    debugPrint('[ERROR][dropImagesIn] $e');
  }
}
