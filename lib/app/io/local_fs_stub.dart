import 'package:cross_file/cross_file.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Sur le web, le sélecteur rend une URL blob : on la considère présente.
bool localFileExists(String path) => path.isNotEmpty;

/// Taille lue via [XFile] (blob ou chemin).
Future<int> localFileLength(String path) => XFile(path).length();

/// Le web n'a pas de dossier documents : on garde l'URL du sélecteur.
Future<String> persistLocalPhoto(String tempPath,
        {required String side}) async =>
    tempPath;

/// Le web ne range aucune photo sur disque.
Future<List<String>> storedPhotos() async => const [];

/// Rien à chiffrer ni à nettoyer sur le web.
Future<void> preparePhotoFolder() async {}
Future<void> sealStoredPhotos() async {}
DateTime? storedPhotoDate(String path) => null;
Future<void> dropPickerLeftovers(DateTime before) async {}

/// Le web n'a pas de fichier disque à effacer.
Future<void> deleteLocalFile(String path) async {}

/// Pièce jointe multipart lue en mémoire (pas de `fromPath` sur le web).
Future<http.MultipartFile> localMultipartFile(String field, String path) async {
  final bytes = await XFile(path).readAsBytes();
  final name = p.basename(path);
  return http.MultipartFile.fromBytes(
    field,
    bytes,
    filename: name.isEmpty ? 'photo.jpg' : name,
  );
}

/// Aperçu d'une photo choisie dans le navigateur.
Widget localPathImage(String path, {BoxFit? fit}) =>
    Image.network(path, fit: fit);
