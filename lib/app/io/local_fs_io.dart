import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Fichier local présent (mobile / desktop).
bool localFileExists(String path) => File(path).existsSync();

/// Taille d'un fichier local, en octets.
Future<int> localFileLength(String path) => File(path).length();

/// Copie une photo hors du cache temporaire vers le stockage de l'app.
Future<String> persistLocalPhoto(String tempPath,
    {required String side}) async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(docs.path, 'cni'));
  if (!await dir.exists()) await dir.create(recursive: true);
  final dest = File(
      p.join(dir.path, '${DateTime.now().millisecondsSinceEpoch}_$side.jpg'));
  await File(tempPath).copy(dest.path);
  return dest.path;
}

/// Photos rangées par [persistLocalPhoto] (dossier Documents/cni).
Future<List<String>> storedPhotos() async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(docs.path, 'cni'));
  if (!await dir.exists()) return const [];
  return [
    await for (final f in dir.list())
      if (f is File) f.path
  ];
}

/// Efface un fichier local s'il existe encore (photos CNI après envoi).
Future<void> deleteLocalFile(String path) async {
  if (path.isEmpty) return;
  final file = File(path);
  if (await file.exists()) await file.delete();
}

/// Pièce jointe multipart depuis un chemin disque.
Future<http.MultipartFile> localMultipartFile(String field, String path) =>
    http.MultipartFile.fromPath(field, path);

/// Aperçu d'une photo locale.
Widget localPathImage(String path, {BoxFit? fit}) =>
    Image.file(File(path), fit: fit);
