import 'api_client.dart';

/// `PUT /dossiers/:id` : le dépôt API local ne dit pas si le corps
/// remplace toute la fiche. On relit donc le dossier, on n'y change
/// que les champs voulus, et on n'envoie jamais une CNI vide
/// que le technicien n'a pas effacée lui-même.

bool isDossierDraftPut(String method, String path) {
  if (method.toUpperCase() != 'PUT') return false;
  final parts = [
    for (final p in path.split('/'))
      if (p.isNotEmpty) p
  ];
  return parts.length == 2 && parts.first == 'dossiers';
}

String? dossierIdFromPutPath(String path) {
  final parts = [
    for (final p in path.split('/'))
      if (p.isNotEmpty) p
  ];
  if (parts.length == 2 && parts.first == 'dossiers') return parts[1];
  return null;
}

Map<String, dynamic> draftFromPutBody(Object? body) {
  if (body is Map && body['draft'] is Map) {
    return Map<String, dynamic>.from(body['draft'] as Map);
  }
  if (body is Map) return Map<String, dynamic>.from(body);
  return <String, dynamic>{};
}

String _digits(dynamic v) => '$v'.replaceAll(RegExp(r'\D'), '');

/// N° complet : 13 chiffres, sans masque (`*`, `•`, lettres…).
bool isCompleteCni(dynamic v) {
  final raw = '${v ?? ''}'.trim();
  if (raw.isEmpty) return false;
  if (RegExp(r'[*•·xX]').hasMatch(raw)) return false;
  return _digits(raw).length == 13;
}

/// Masqué ou trop court : jamais à renvoyer au serveur.
bool isUnknownCni(dynamic v) {
  final raw = '${v ?? ''}'.trim();
  if (raw.isEmpty) return true;
  return !isCompleteCni(raw);
}

/// Texte du champ CNI : hors ligne seulement si les données viennent du téléphone.
String cniFormHint({required bool fromPhone}) =>
    fromPhone ? 'N° CNI non affiché hors ligne' : '13 chiffres';

/// Libellé fiche : « — » en ligne sans numéro, texte hors ligne seulement depuis le téléphone.
String cniFicheMissingLabel({required bool fromPhone}) =>
    fromPhone ? 'N° CNI non affiché hors ligne' : '—';

bool _sameDraftValue(String key, dynamic a, dynamic b) {
  if (a == b) return true;
  if (key == 'phone') {
    return _digits(a) == _digits(b);
  }
  if (a is num && b is num) return a == b;
  final as = '${a ?? ''}'.trim();
  final bs = '${b ?? ''}'.trim();
  if (as == bs) return true;
  final an = num.tryParse(as);
  final bn = num.tryParse(bs);
  return an != null && bn != null && an == bn;
}

/// Construit le brouillon à enregistrer : seulement les champs modifiés.
/// Une CNI masquée ou incomplète est traitée comme inconnue, jamais renvoyée.
Map<String, dynamic> buildDossierEditDraft({
  required Map<String, dynamic> draft,
  required Map<String, dynamic> typed,
  required bool cniUnknown,
}) {
  final next = <String, dynamic>{};
  for (final e in typed.entries) {
    if (e.key == 'cni' || e.key.startsWith('_')) continue;
    if (!_sameDraftValue(e.key, draft[e.key], e.value)) {
      next[e.key] = e.value;
    }
  }
  final typedCni = _digits(typed['cni']);
  final unknown = cniUnknown || isUnknownCni(draft['cni']);
  if (unknown) {
    if (isCompleteCni(typedCni)) {
      next['cni'] = typedCni;
    } else {
      next['_cniUnknown'] = true;
    }
  } else if (typedCni.isEmpty) {
    next['cni'] = '';
    next['_cniCleared'] = true;
  } else if (typedCni != _digits(draft['cni'])) {
    if (isCompleteCni(typedCni)) {
      next['cni'] = typedCni;
    } else {
      next['_cniUnknown'] = true;
    }
  }
  return next;
}

/// Fusionne une modification de dossier encore en file avec la suivante.
/// Les champs de la seconde l'emportent ; une CNI laissée vide (inconnue)
/// ne retire pas celle saisie la première fois.
Map<String, dynamic> mergeDossierEditDrafts(
  Map<String, dynamic>? previous,
  Map<String, dynamic> next,
) {
  if (previous == null || previous.isEmpty) return {...next};
  final out = <String, dynamic>{
    for (final e in previous.entries)
      if (!e.key.startsWith('_') && e.key != 'cni') e.key: e.value,
    for (final e in next.entries)
      if (!e.key.startsWith('_') && e.key != 'cni') e.key: e.value,
  };
  if (isCompleteCni(next['cni'])) {
    out['cni'] = _digits(next['cni']);
  } else if (next['_cniCleared'] == true) {
    out['cni'] = '';
    out['_cniCleared'] = true;
  } else if (isCompleteCni(previous['cni'])) {
    out['cni'] = _digits(previous['cni']);
  } else if (previous['_cniCleared'] == true) {
    out['cni'] = '';
    out['_cniCleared'] = true;
  } else if (previous['_cniUnknown'] == true || next['_cniUnknown'] == true) {
    out['_cniUnknown'] = true;
  }
  return out;
}

/// Applique une modification partielle sur le brouillon local (affichage).
Map<String, dynamic> applyDossierEditLocally(
  Map<String, dynamic> current,
  Map<String, dynamic> changed,
) {
  final next = <String, dynamic>{...current};
  for (final e in changed.entries) {
    if (e.key.startsWith('_')) continue;
    if (e.key == 'cni' &&
        isUnknownCni(e.value) &&
        '${e.value ?? ''}'.isNotEmpty) {
      continue;
    }
    next[e.key] = e.value;
  }
  return next;
}

/// Relit le dossier puis fusionne. Une CNI vide n'écrase le serveur
/// que si [_cniCleared] est vrai. Une CNI masquée n'est jamais renvoyée.
Future<Map<String, dynamic>> mergeDossierDraftForPut(
  ApiClient client,
  String id,
  Map<String, dynamic> queued,
) async {
  final live = await client.get('/dossiers/$id');
  final serverDraft = live is Map && live['draft'] is Map
      ? Map<String, dynamic>.from(live['draft'] as Map)
      : (live is Map ? Map<String, dynamic>.from(live) : <String, dynamic>{});
  final next = <String, dynamic>{...serverDraft};
  final cleared = queued['_cniCleared'] == true;
  for (final e in queued.entries) {
    if (e.key.startsWith('_')) continue;
    if (e.key == 'cni') continue;
    next[e.key] = e.value;
  }
  final queuedCni = queued['cni'];
  if (isCompleteCni(queuedCni)) {
    next['cni'] = _digits(queuedCni);
  } else if (cleared) {
    next['cni'] = '';
  } else {
    final serverCni = serverDraft['cni'];
    if (isCompleteCni(serverCni)) {
      next['cni'] = serverCni;
    } else {
      next.remove('cni');
    }
  }
  next.remove('_cniUnknown');
  next.remove('_cniCleared');
  return next;
}

Future<dynamic> putDossierDraft(
  ApiClient client,
  String id,
  Map<String, dynamic> queued,
) async {
  final merged = await mergeDossierDraftForPut(client, id, queued);
  return client.request('PUT', '/dossiers/$id', body: {'draft': merged});
}

/// Retire toute CNI d'une structure, sans en recopier la valeur.
dynamic stripCniDeep(dynamic value) {
  if (value is List) {
    return [for (final e in value) stripCniDeep(e)];
  }
  if (value is Map) {
    return <String, dynamic>{
      for (final e in value.entries)
        if ('${e.key}' != 'cni') '${e.key}': stripCniDeep(e.value),
    };
  }
  return value;
}

bool payloadHasCni(dynamic value) {
  if (value is List) return value.any(payloadHasCni);
  if (value is Map) {
    if (value.containsKey('cni') && '${value['cni'] ?? ''}'.trim().isNotEmpty) {
      return true;
    }
    return value.values.any(payloadHasCni);
  }
  return false;
}
