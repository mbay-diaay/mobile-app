import '../core/phone_sn.dart';
import 'dossier_put.dart';
import 'producer_repository.dart';

/// Téléphone masqué (`•`, `*`, `·`) : jamais à renvoyer au serveur.
bool isMaskedPhone(dynamic v) {
  final raw = '${v ?? ''}'.trim();
  return raw.contains('•') || raw.contains('*') || raw.contains('·');
}

String _digits(dynamic v) => '${v ?? ''}'.replaceAll(RegExp(r'\D'), '');

String _text(dynamic v) => '${v ?? ''}'.trim();

int? _age(dynamic v) {
  if (v is num) return v.round();
  return int.tryParse(_text(v));
}

String _sexApi(dynamic v) {
  final s = _text(v);
  return switch (s) {
    'Femme' || 'F' => 'F',
    'Homme' || 'H' => 'H',
    _ => s,
  };
}

String _day(dynamic v) {
  final raw = _text(v);
  if (raw.length >= 10) return raw.substring(0, 10);
  return raw;
}

/// `PATCH /producers/{id}` : seulement les champs réellement modifiés.
/// Un téléphone masqué et une CNI masquée ou incomplète ne partent jamais.
Map<String, dynamic> buildProducerEditPatch({
  required Map<String, dynamic> original,
  required Map<String, dynamic> typed,
}) {
  final next = <String, dynamic>{};

  void putIfChanged(String key, dynamic a, dynamic b) {
    if (_text(a) != _text(b)) next[key] = b is String ? b.trim() : b;
  }

  putIfChanged('firstName', original['firstName'], typed['firstName']);
  putIfChanged('lastName', original['lastName'], typed['lastName']);
  putIfChanged('village', original['village'], typed['village']);
  putIfChanged('orgId', original['orgId'], typed['orgId']);

  final sex0 = _sexApi(original['sex']);
  final sex1 = _sexApi(typed['sex']);
  if (sex1.isNotEmpty && sex1 != sex0) next['sex'] = sex1;

  final age0 = _age(original['age']);
  final age1 = _age(typed['age']);
  if (age1 != null && age1 != age0) next['age'] = age1;

  final birth0 = _day(original['birthDate']);
  final birth1 = _day(typed['birthDate']);
  if (birth1.isNotEmpty && birth1 != birth0) next['birthDate'] = birth1;

  final phone1 = typed['phone'];
  if (!isMaskedPhone(phone1) && _digits(phone1) != _digits(original['phone'])) {
    final api = ProducerRepository.apiPhone('$phone1');
    if (api != null && !isMaskedPhone(api)) next['phone'] = api;
  }

  final typedCni = typed['cni'];
  if (isCompleteCni(typedCni)) {
    final origDigits =
        isCompleteCni(original['cni']) ? _digits(original['cni']) : '';
    final typedDigits = _digits(typedCni);
    if (typedDigits != origDigits) next['cni'] = typedDigits;
  }

  return next;
}

/// `PATCH /producers/{id}/plots/{plotId}` : `name` et/ou `areaHa` selon le changement.
/// L'API accepte un corps partiel : on n'envoie pas le champ resté identique.
Map<String, dynamic> buildPlotEditPatch({
  required String name0,
  required double area0,
  required String name,
  required double areaHa,
}) {
  final body = <String, dynamic>{};
  if (name.trim() != name0.trim()) body['name'] = name.trim();
  if ((areaHa - area0).abs() >= 0.00005) body['areaHa'] = areaHa;
  return body;
}

/// `PATCH /me` : seulement ce qui a changé (nom, téléphone, sexe, âge).
Map<String, dynamic> buildProfilePatch({
  required String name0,
  required String name,
  required String phone0,
  required String phone,
  required String sex0,
  required String sex,
  required int? age0,
  required int? age,
}) {
  final body = <String, dynamic>{};
  if (name.trim() != name0.trim()) body['name'] = name.trim();
  if (!isMaskedPhone(phone) &&
      PhoneSn.digits(phone) != PhoneSn.digits(phone0) &&
      PhoneSn.digits(phone).isNotEmpty) {
    body['phone'] = PhoneSn.forApi(phone);
  }
  if ((sex == 'F' || sex == 'H') && sex != sex0) body['sex'] = sex;
  if (age != null && age != age0) body['age'] = age;
  return body;
}

/// Fusionne une correction déjà en file avec la suivante (éditions hors ligne).
Map<String, dynamic> mergePatchBodies(
  Map<String, dynamic>? previous,
  Map<String, dynamic> next,
) =>
    {...?previous, ...next};
