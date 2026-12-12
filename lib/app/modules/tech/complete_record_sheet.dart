import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../data/mock_data.dart';
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/producer_repository.dart';
import '../../widgets/buttons.dart';

/// Ce qui manque à une fiche, d'après la liste des producteurs (CNI et téléphone masqués).
List<String> missingRecordFields(Map<String, dynamic> row) {
  bool empty(String key) => (row[key] ?? '').toString().trim().isEmpty;
  return [
    if (empty('cniMasked')) 'CNI',
    if (empty('phoneMasked')) 'téléphone',
    if (empty('village')) 'village',
    if (row['age'] == null && empty('birthDate')) 'âge',
  ];
}

/// Choisit un producteur déjà enregistré dont la fiche n'est pas remplie, ouvre le
/// formulaire de sa fiche, puis la fiche elle-même pour ajouter les photos de la CNI.
/// Aucun second producteur n'est créé.
Future<void> completeProducerRecord() async {
  final picked = await Get.bottomSheet<Producer>(
    const _IncompleteRecordsSheet(),
    isScrollControlled: true,
    barrierColor: const Color(0x8C0A140F),
    enterBottomSheetDuration: const Duration(milliseconds: 380),
  );
  if (picked == null) return;
  final updated = await Get.toNamed(Routes.newProducer, arguments: picked);
  if (updated is Producer) {
    await Get.toNamed(Routes.producer, arguments: updated);
  }
}

class _IncompleteRecordsSheet extends StatefulWidget {
  const _IncompleteRecordsSheet();

  @override
  State<_IncompleteRecordsSheet> createState() =>
      _IncompleteRecordsSheetState();
}

class _IncompleteRecordsSheetState extends State<_IncompleteRecordsSheet> {
  final _rows = <(Producer, List<String>)>[];
  Timer? _typing;
  String _query = '';
  String? _error;
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;

  /// Numéro de la recherche en cours : une réponse plus ancienne est ignorée.
  int _search = 0;

  @override
  void initState() {
    super.initState();
    _loadNext();
  }

  @override
  void dispose() {
    _typing?.cancel();
    super.dispose();
  }

  /// Faux si le serveur ne connaît pas encore le filtre « à remplir » : on trie alors ici.
  bool _serverFilters = true;

  Future<void> _loadNext() async {
    final search = _search;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await Get.find<ProducerRepository>().fetchPage(
          page: _page + 1,
          limit: _serverFilters ? 20 : 100,
          q: _query,
          incomplete: _serverFilters);
      if (!mounted || search != _search) return;
      final found = [
        for (final (index, producer) in result.items.indexed)
          (producer, missingRecordFields(result.rawItems[index]))
      ];
      if (!_serverFilters) found.removeWhere((row) => row.$2.isEmpty);
      _page = result.page;
      _hasMore = result.hasMore;
      _rows.addAll(found);
      // Page sans fiche à remplir : on avance jusqu'à en trouver une.
      if (_rows.isEmpty && _hasMore) return await _loadNext();
      setState(() => _loading = false);
    } on ApiException catch (error) {
      if (!mounted || search != _search) return;
      if (_serverFilters && error.status == 400) {
        _serverFilters = false;
        return _loadNext();
      }
      setState(() {
        _error = error.userMessage;
        _loading = false;
      });
    }
  }

  void _onQuery(String value) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 400), () {
      _search++;
      _query = value.trim();
      _page = 0;
      _rows.clear();
      _loadNext();
    });
  }

  @override
  Widget build(BuildContext context) => Container(
        height: MediaQuery.sizeOf(context).height * .8,
        decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: EdgeInsets.fromLTRB(
            16, 20, 16, MediaQuery.viewInsetsOf(context).bottom),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Quel dossier remplir ?', style: display(20))),
            SquareIconButton(icon: Symbols.close_rounded, onTap: Get.back),
          ]),
          Text('Choisissez un producteur pour continuer.',
              style: jakarta(13, color: AppColors.muted)),
          const SizedBox(height: 12),
          TextField(
            onChanged: _onQuery,
            decoration: InputDecoration(
                hintText: 'Nom ou code',
                prefixIcon: const Sym(Symbols.search_rounded, size: 22),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none)),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: ListView(
              padding:
                  EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
              children: [
                for (final (producer, missing) in _rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      child: ListTile(
                        title: Text(producer.name,
                            style: jakarta(15, weight: FontWeight.w800)),
                        // Ce qui manque ressort en ambre, le chevron en vert plein.
                        subtitle: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(top: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                                color: AppColors.amberSoft,
                                borderRadius: BorderRadius.circular(99)),
                            child: Text(
                                missing.isEmpty
                                    ? 'À vérifier'
                                    : 'Manque : ${missing.join(', ')}',
                                style: jakarta(12,
                                    weight: FontWeight.w800,
                                    color: AppColors.amberInk)),
                          ),
                        ),
                        trailing: Container(
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              color: AppColors.forest,
                              borderRadius: BorderRadius.circular(12)),
                          child: const Sym(Symbols.chevron_right_rounded,
                              size: 24, color: AppColors.lime),
                        ),
                        onTap: () => Get.back(result: producer),
                      ),
                    ),
                  ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(
                        child:
                            CircularProgressIndicator(color: AppColors.forest)),
                  )
                else if (_error != null)
                  FlatButton(
                      label: '$_error · Réessayer', onTap: () => _loadNext())
                else if (_rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text('Aucun dossier à remplir.',
                        textAlign: TextAlign.center,
                        style: jakarta(13, color: AppColors.muted)),
                  )
                else if (_hasMore)
                  FlatButton(label: 'Voir plus', onTap: _loadNext),
              ],
            ),
          ),
        ]),
      );
}
