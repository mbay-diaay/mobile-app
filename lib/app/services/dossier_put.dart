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

/// Construit le brouillon à enregistrer depuis le formulaire dossier.
Map<String, dynamic> buildDossierEditDraft({
  required Map<String, dynamic> draft,
  required Map<String, dynamic> typed,
  required bool cniUnknown,
}) {
  final next = <String, dynamic>{
    ...draft,
    ...typed,
  };
  next.remove('_cniUnknown');
  next.remove('_cniCleared');
  final typedCni = _digits(typed['cni']);
  final knownCni = _digits(draft['cni']);
  if (cniUnknown) {
    if (typedCni.isEmpty) {
      next.remove('cni');
      next['_cniUnknown'] = true;
    } else {
      next['cni'] = typedCni;
    }
  } else if (typedCni.isEmpty && knownCni.isNotEmpty) {
    next['cni'] = '';
    next['_cniCleared'] = true;
  } else if (typedCni.isEmpty) {
    next.remove('cni');
    next['_cniUnknown'] = true;
  } else {
    next['cni'] = typedCni;
  }
  return next;
}

/// Relit le dossier puis fusionne. Une CNI vide n'écrase le serveur
/// que si [_cniCleared] est vrai.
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
  final queuedCni = _digits(queued['cni']);
  if (queuedCni.isNotEmpty) {
    next['cni'] = queuedCni;
  } else if (cleared) {
    next['cni'] = '';
  } else {
    final serverCni = serverDraft['cni'];
    if (_digits(serverCni).isNotEmpty) {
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
