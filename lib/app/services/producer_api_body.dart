// Corps HTTP réellement acceptés par l'API producteur (OpenAPI de production).
// Les identifiants locaux restent dans la file, jamais dans le JSON envoyé.

/// `OwnExpenseDto` : `plotId` seulement, jamais `plotCode`.
Map<String, dynamic> ownExpenseBody(Map body, {String? plotId}) {
  final id = (plotId ?? '${body['plotId'] ?? ''}').trim();
  final campaign = '${body['campaign'] ?? ''}'.trim();
  return {
    'crop': body['crop'],
    if (campaign.isNotEmpty) 'campaign': campaign,
    'category': body['category'],
    'label': body['label'],
    'amountFcfa': body['amountFcfa'],
    'expenseDate': body['expenseDate'],
    if (id.isNotEmpty && id != 'null' && !id.startsWith('local:')) 'plotId': id,
  };
}

/// Vrai si la charge est liée à une parcelle encore sans identifiant serveur.
bool expenseNeedsPlotId(Map body, [Map? payload]) {
  final id = '${body['plotId'] ?? payload?['plotId'] ?? ''}'.trim();
  if (id.isNotEmpty && id != 'null' && !id.startsWith('local:')) return false;
  final code = '${body['plotCode'] ?? payload?['plotCode'] ?? ''}'.trim();
  final client =
      '${body['plotClientId'] ?? payload?['plotClientId'] ?? ''}'.trim();
  return code.isNotEmpty || client.isNotEmpty;
}

/// `OwnPlotDto` / `SurveyPlotDto` : pas de `clientId` ni `clientMutationId`.
/// En saisie déclarée, pas de centroid : la surface suffit, sans position inventée.
Map<String, dynamic> plotBodyForApi(Map body) {
  final out = Map<String, dynamic>.from(body);
  out.remove('clientId');
  out.remove('clientMutationId');
  if ('${out['mode'] ?? ''}' == 'declaree') {
    out.remove('centroid');
  }
  return out;
}
