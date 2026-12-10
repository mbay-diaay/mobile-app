import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../services/api_client.dart';
import '../../services/session_service.dart';
import '../../services/technician_api_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import '../../widgets/local_paging.dart';
import '../../widgets/permission_gate.dart';

TechnicianApiService get _tech => Get.isRegistered<TechnicianApiService>()
    ? Get.find<TechnicianApiService>()
    : Get.put(TechnicianApiService(), permanent: true);

InputDecoration _dec(String label) => InputDecoration(
      labelText: label,
      filled: true,
      fillColor: AppColors.sage,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    );

Widget _box({required Widget child}) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: child,
    );

/// Prix du marché — create + cancel.
class TechPricesPage extends StatefulWidget {
  const TechPricesPage({super.key});

  @override
  State<TechPricesPage> createState() => _TechPricesPageState();
}

class _TechPricesPageState extends State<TechPricesPage> {
  final items = <Map<String, dynamic>>[].obs;
  final error = RxnString();
  final paging = LocalPaging(pageSize: 30, animCap: 8);
  final product = TextEditingController(text: 'Oignon');
  final market = TextEditingController(text: 'Thiaroye');
  final price = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    error.value = null;
    try {
      items.assignAll(await _tech.latestPrices());
      if (items.isEmpty) items.assignAll(await _tech.prices());
      paging.reset();
    } on ApiException catch (e) {
      error.value = e.userMessage;
    }
  }

  Future<void> _create() async {
    final p = int.tryParse(price.text.replaceAll(' ', '')) ?? 0;
    if (product.text.trim().isEmpty || market.text.trim().isEmpty || p <= 0) {
      showToast('Produit, marché et prix requis', icon: Symbols.error_rounded);
      return;
    }
    try {
      await _tech.createPrice({
        'product': product.text.trim(),
        'market': market.text.trim(),
        'unit': 'kg',
        'priceFcfa': p,
        'observedAt': DateTime.now().toIso8601String().substring(0, 10),
      });
      price.clear();
      await _load();
      showToast('Prix enregistré', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  Future<void> _cancel(String id) async {
    try {
      await _tech.cancelPrice(id, reason: 'Erreur de saisie');
      await _load();
      showToast('Relevé annulé', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    product.dispose();
    market.dispose();
    price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Prix du marché', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: PermissionGate(
          permission: 'price.read',
          child: Obx(() {
            final all = items.toList();
            final visible = paging.visibleOf(all);
            final more = paging.hasMore(all.length);
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                PermissionGate(
                  permission: 'price.write',
                  hideIfDenied: true,
                  child: _box(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Relevé terrain',
                              style: jakarta(15, weight: FontWeight.w800)),
                          const SizedBox(height: 8),
                          TextField(
                              controller: product, decoration: _dec('Produit')),
                          const SizedBox(height: 8),
                          TextField(
                              controller: market, decoration: _dec('Marché')),
                          const SizedBox(height: 8),
                          TextField(
                            controller: price,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly
                            ],
                            decoration: _dec('Prix (FCFA / kg)'),
                          ),
                          const SizedBox(height: 12),
                          SwipeCta(
                            label: 'Glissez pour enregistrer',
                            icon: Symbols.sell_rounded,
                            onConfirm: _create,
                          ),
                        ]),
                  ),
                ),
                const SizedBox(height: 8),
                if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral))
                else if (all.isEmpty)
                  Text('Aucun prix relevé.',
                      style: jakarta(13, color: AppColors.muted))
                else ...[
                  if (all.length > paging.pageSize)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '${visible.length} / ${all.length} relevés',
                        style: jakarta(11,
                            weight: FontWeight.w600, color: AppColors.muted),
                      ),
                    ),
                  for (final e in visible)
                    _box(
                      child: Row(children: [
                        Expanded(
                          child: Text(
                            '${e['product'] ?? '?'} · ${e['market'] ?? ''} · ${e['priceFcfa'] ?? e['price'] ?? 0} F',
                            style: jakarta(13, weight: FontWeight.w700),
                          ),
                        ),
                        if (e['id'] != null)
                          PermissionGate(
                            permission: 'price.write',
                            hideIfDenied: true,
                            child: TextButton(
                              onPressed: () => _cancel(e['id'].toString()),
                              child: Text('Annuler',
                                  style: jakarta(12,
                                      weight: FontWeight.w700,
                                      color: AppColors.coral)),
                            ),
                          ),
                      ]),
                    ),
                  if (more || paging.loadingMore.value)
                    PagedListFooter(
                      hasMore: more,
                      loading: paging.loadingMore.value,
                      onLoadMore: () => paging.loadMore(all.length),
                    ),
                ],
              ],
            );
          }),
        ),
      ),
    );
  }
}

/// Opérations : liste + create/patch/delete + photos ≤4.
class TechOperationsPage extends StatefulWidget {
  const TechOperationsPage({super.key});

  @override
  State<TechOperationsPage> createState() => _TechOperationsPageState();
}

class _TechOperationsPageState extends State<TechOperationsPage> {
  final upcoming = <Map<String, dynamic>>[].obs;
  final ops = <Map<String, dynamic>>[].obs;
  final error = RxnString();
  final upcomingPaging = LocalPaging(pageSize: 20, animCap: 6);
  final opsPaging = LocalPaging(pageSize: 30, animCap: 8);
  final planId = TextEditingController();
  final kind = TextEditingController(text: 'semis');
  final note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    error.value = null;
    try {
      upcoming.assignAll(await _tech.upcoming());
      ops.assignAll(await _tech.operations());
      upcomingPaging.reset();
      opsPaging.reset();
    } on ApiException catch (e) {
      error.value = e.userMessage;
    }
  }

  Future<void> _create() async {
    if (planId.text.trim().isEmpty) {
      showToast('planId requis', icon: Symbols.error_rounded);
      return;
    }
    try {
      await _tech.createOperation({
        'planId': planId.text.trim(),
        'lineIndex': 0,
        'kind': kind.text.trim(),
        'doneAt': DateTime.now().toIso8601String().substring(0, 10),
        if (note.text.trim().isNotEmpty) 'note': note.text.trim(),
      });
      note.clear();
      await _load();
      showToast('Opération enregistrée', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  Future<void> _delete(String id) async {
    try {
      await _tech.deleteOperation(id);
      await _load();
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  Future<void> _patch(String id) async {
    try {
      await _tech.patchOperation(id, {
        'note': 'Mise à jour terrain ${DateTime.now().toIso8601String()}',
      });
      await _load();
      showToast('Opération mise à jour', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  Future<void> _photo(String id) async {
    final file = await ImagePicker()
        .pickImage(source: ImageSource.camera, imageQuality: 70);
    if (file == null) return;
    try {
      await _tech.uploadOperationPhoto(id, file.path);
      showToast('Photo ajoutée (max 4)', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    planId.dispose();
    kind.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Opérations culture', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: PermissionGate(
          permission: 'operation.read',
          child: Obx(() {
            final up = upcoming.toList();
            final recent = ops.toList();
            final upVis = upcomingPaging.visibleOf(up);
            final opVis = opsPaging.visibleOf(recent);
            final upMore = upcomingPaging.hasMore(up.length);
            final opMore = opsPaging.hasMore(recent.length);
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                PermissionGate(
                  permission: 'operation.write',
                  hideIfDenied: true,
                  child: _box(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Nouvelle opération',
                              style: jakarta(15, weight: FontWeight.w800)),
                          const SizedBox(height: 8),
                          TextField(
                              controller: planId, decoration: _dec('planId')),
                          const SizedBox(height: 8),
                          TextField(controller: kind, decoration: _dec('Type')),
                          const SizedBox(height: 8),
                          TextField(controller: note, decoration: _dec('Note')),
                          const SizedBox(height: 12),
                          SwipeCta(
                            label: 'Glissez pour enregistrer',
                            icon: Symbols.agriculture_rounded,
                            onConfirm: _create,
                          ),
                        ]),
                  ),
                ),
                if (error.value != null)
                  Text(error.value!,
                      style: jakarta(13, color: AppColors.coral)),
                Text(
                    up.length > upcomingPaging.pageSize
                        ? 'À venir / en retard · ${upVis.length}/${up.length}'
                        : 'À venir / en retard',
                    style: jakarta(16, weight: FontWeight.w800)),
                const SizedBox(height: 8),
                if (up.isEmpty)
                  Text('Rien à signaler.',
                      style: jakarta(12, color: AppColors.muted))
                else ...[
                  for (final e in upVis)
                    _box(
                        child: Text(_opSummary(e),
                            style: jakarta(13, weight: FontWeight.w600))),
                  if (upMore || upcomingPaging.loadingMore.value)
                    PagedListFooter(
                      hasMore: upMore,
                      loading: upcomingPaging.loadingMore.value,
                      onLoadMore: () => upcomingPaging.loadMore(up.length),
                    ),
                ],
                const SizedBox(height: 12),
                Text(
                    recent.length > opsPaging.pageSize
                        ? 'Récentes · ${opVis.length}/${recent.length}'
                        : 'Récentes',
                    style: jakarta(16, weight: FontWeight.w800)),
                const SizedBox(height: 8),
                for (final e in opVis)
                  _box(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _opSummary(e, includeDate: true),
                            style: jakarta(13, weight: FontWeight.w700),
                          ),
                          if (e['id'] != null)
                            PermissionGate(
                              permission: 'operation.write',
                              hideIfDenied: true,
                              child: Row(children: [
                                TextButton(
                                  onPressed: () => _photo(e['id'].toString()),
                                  child: Text('Photo',
                                      style: jakarta(12,
                                          weight: FontWeight.w700,
                                          color: AppColors.forest)),
                                ),
                                TextButton(
                                  onPressed: () => _patch(e['id'].toString()),
                                  child: Text('Modifier',
                                      style: jakarta(12,
                                          weight: FontWeight.w700,
                                          color: AppColors.forest)),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    try {
                                      await _tech.deleteOperationPhoto(
                                          e['id'].toString(), 0);
                                      showToast('Photo 0 retirée',
                                          icon: Symbols.check_circle_rounded);
                                    } on ApiException catch (err) {
                                      showToast(err.userMessage,
                                          icon: Symbols.error_rounded);
                                    }
                                  },
                                  child: Text('Photo−',
                                      style: jakarta(12,
                                          weight: FontWeight.w700,
                                          color: AppColors.muted)),
                                ),
                                TextButton(
                                  onPressed: () => _delete(e['id'].toString()),
                                  child: Text('Supprimer',
                                      style: jakarta(12,
                                          weight: FontWeight.w700,
                                          color: AppColors.coral)),
                                ),
                              ]),
                            ),
                        ]),
                  ),
                if (opMore || opsPaging.loadingMore.value)
                  PagedListFooter(
                    hasMore: opMore,
                    loading: opsPaging.loadingMore.value,
                    onLoadMore: () => opsPaging.loadMore(recent.length),
                  ),
              ],
            );
          }),
        ),
      ),
    );
  }
}

/// Dossiers : liste + create + détail/édition/submit/docs.
class TechDossiersPage extends StatefulWidget {
  const TechDossiersPage({super.key});

  @override
  State<TechDossiersPage> createState() => _TechDossiersPageState();
}

class _TechDossiersPageState extends State<TechDossiersPage> {
  final items = <Map<String, dynamic>>[].obs;
  final error = RxnString();
  final paging = LocalPaging(pageSize: 30, animCap: 8);
  final notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    error.value = null;
    try {
      items.assignAll(await _tech.dossiers());
      paging.reset();
    } on ApiException catch (e) {
      error.value = e.userMessage;
    }
  }

  Future<void> _create() async {
    String scoop = Get.find<SessionService>().scoop;
    try {
      final me = await Get.find<ApiClient>().get('/me');
      if (me is Map && me['scoopId'] != null) scoop = me['scoopId'].toString();
    } catch (_) {}
    if (scoop.isEmpty) {
      showToast('scoopId introuvable', icon: Symbols.error_rounded);
      return;
    }
    try {
      final created = await _tech.createDossier(
        scoopId: scoop,
        draft: {
          'notes': notes.text.trim(),
          'from': 'tech-app',
          'at': DateTime.now().toIso8601String(),
        },
      );
      notes.clear();
      await _load();
      final id = created['id']?.toString();
      if (id != null) Get.to(() => TechDossierDetailPage(id: id));
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Dossiers', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: PermissionGate(
          permission: 'dossier.create',
          child: Obx(() {
            final all = items.toList();
            final visible = paging.visibleOf(all);
            final more = paging.hasMore(all.length);
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _box(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Nouveau brouillon',
                            style: jakarta(15, weight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        TextField(
                            controller: notes,
                            maxLines: 2,
                            decoration: _dec('Notes')),
                        const SizedBox(height: 12),
                        SwipeCta(
                          label: 'Glissez pour créer',
                          icon: Symbols.folder_rounded,
                          onConfirm: _create,
                        ),
                      ]),
                ),
                if (error.value != null)
                  Text(error.value!, style: jakarta(13, color: AppColors.coral))
                else if (all.isEmpty)
                  Text('Aucun dossier.',
                      style: jakarta(13, color: AppColors.muted))
                else ...[
                  if (all.length > paging.pageSize)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '${visible.length} / ${all.length} dossiers',
                        style: jakarta(11,
                            weight: FontWeight.w600, color: AppColors.muted),
                      ),
                    ),
                  for (final e in visible)
                    Pressable(
                      onTap: e['id'] == null
                          ? null
                          : () => Get.to(() =>
                              TechDossierDetailPage(id: e['id'].toString())),
                      child: _box(
                        child: Text(
                          _dossierSummary(e),
                          style: jakarta(13, weight: FontWeight.w700),
                        ),
                      ),
                    ),
                  if (more || paging.loadingMore.value)
                    PagedListFooter(
                      hasMore: more,
                      loading: paging.loadingMore.value,
                      onLoadMore: () => paging.loadMore(all.length),
                    ),
                ],
              ],
            );
          }),
        ),
      ),
    );
  }
}

class TechDossierDetailPage extends StatefulWidget {
  const TechDossierDetailPage({super.key, required this.id});
  final String id;

  @override
  State<TechDossierDetailPage> createState() => _TechDossierDetailPageState();
}

class _TechDossierDetailPageState extends State<TechDossierDetailPage> {
  Map<String, dynamic>? data;
  String? error;
  bool loading = true;
  final notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      data = await _tech.dossier(widget.id);
      final draft = data?['draft'];
      if (draft is Map && draft['notes'] != null) {
        notes.text = draft['notes'].toString();
      }
    } on ApiException catch (e) {
      error = e.userMessage;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _save() async {
    try {
      await _tech.updateDossier(widget.id, {
        ...(data?['draft'] is Map
            ? Map<String, dynamic>.from(data!['draft'] as Map)
            : <String, dynamic>{}),
        'notes': notes.text.trim(),
      });
      await _load();
      showToast('Brouillon enregistré', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  Future<void> _submit() async {
    try {
      await _tech.submitDossier(widget.id);
      await _load();
      showToast('Dossier soumis', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  Future<void> _doc() async {
    final file = await ImagePicker()
        .pickImage(source: ImageSource.gallery, imageQuality: 80);
    if (file == null) return;
    try {
      await _tech.uploadDossierDocument(widget.id, file.path);
      await _load();
      showToast('Pièce jointe', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Dossier', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: loading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.forest))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (error != null)
                    Text(error!, style: jakarta(13, color: AppColors.coral))
                  else ...[
                    Text('Statut : ${data?['status'] ?? '—'}',
                        style: jakarta(14, weight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    TextField(
                        controller: notes,
                        maxLines: 4,
                        decoration: _dec('Notes brouillon')),
                    const SizedBox(height: 12),
                    SwipeCta(
                      label: 'Glissez pour enregistrer',
                      icon: Symbols.save_rounded,
                      onConfirm: _save,
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: TextButton(
                          onPressed: _doc,
                          child: Text('Joindre une pièce',
                              style: jakarta(13,
                                  weight: FontWeight.w700,
                                  color: AppColors.forest)),
                        ),
                      ),
                      PermissionGate(
                        permission: 'dossier.submit',
                        hideIfDenied: true,
                        child: TextButton(
                          onPressed: _submit,
                          child: Text('Soumettre',
                              style: jakarta(13,
                                  weight: FontWeight.w800,
                                  color: AppColors.forest)),
                        ),
                      ),
                    ]),
                    if (data?['documents'] is List) ...[
                      const SizedBox(height: 8),
                      Text('Pièces',
                          style: jakarta(15, weight: FontWeight.w800)),
                      for (final raw in (data!['documents'] as List))
                        if (raw is Map)
                          Row(children: [
                            Expanded(
                                child: Text(
                                    _docSummary(Map<String, dynamic>.from(raw)),
                                    style: jakarta(12))),
                            if (raw['id'] != null)
                              TextButton(
                                onPressed: () async {
                                  try {
                                    await _tech.deleteDossierDocument(
                                        widget.id, raw['id'].toString());
                                    await _load();
                                  } on ApiException catch (e) {
                                    showToast(e.userMessage,
                                        icon: Symbols.error_rounded);
                                  }
                                },
                                child: Text('Retirer',
                                    style: jakarta(12,
                                        weight: FontWeight.w700,
                                        color: AppColors.coral)),
                              ),
                          ]),
                    ],
                  ],
                ],
              ),
      ),
    );
  }
}

/// Aide planification (`plan.assist`).
class TechAssistPlanPage extends StatefulWidget {
  const TechAssistPlanPage({super.key});

  @override
  State<TechAssistPlanPage> createState() => _TechAssistPlanPageState();
}

class _TechAssistPlanPageState extends State<TechAssistPlanPage> {
  final producerId = TextEditingController();
  final name = TextEditingController(text: 'Campagne assistée');
  final crop = TextEditingController(text: 'Oignon');
  final area = TextEditingController(text: '1');
  String? campaignName;

  Future<void> _campaign() async {
    if (producerId.text.trim().isEmpty) {
      showToast('producerId requis', icon: Symbols.error_rounded);
      return;
    }
    try {
      final created = await _tech.createAssistedCampaign(
        producerId: producerId.text.trim(),
        name: name.text.trim(),
        startDate: DateTime.now().toIso8601String().substring(0, 10),
        endDate: DateTime.now()
            .add(const Duration(days: 180))
            .toIso8601String()
            .substring(0, 10),
      );
      campaignName = (created['name'] ?? name.text.trim()).toString();
      showToast('Campagne créée', icon: Symbols.check_circle_rounded);
      setState(() {});
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  Future<void> _plan() async {
    final ha = double.tryParse(area.text.replaceAll(',', '.')) ?? 0;
    final camp = campaignName ?? name.text.trim();
    if (producerId.text.trim().isEmpty || camp.isEmpty || ha <= 0) {
      showToast('Producteur, campagne et surface requis',
          icon: Symbols.error_rounded);
      return;
    }
    try {
      await _tech.createAssistedPlan({
        'producerId': producerId.text.trim(),
        'campaign': camp,
        'lines': [
          {
            'crop': crop.text.trim(),
            'areaHa': ha,
            'expectedKg': (ha * 20000).round(),
            'sowingMonth': DateTime.now().month,
          }
        ],
      });
      showToast('Plan assisté créé', icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    producerId.dispose();
    name.dispose();
    crop.dispose();
    area.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Aide planification', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: PermissionGate(
          permission: 'plan.assist',
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Crée la campagne personnelle d’un producteur puis son plan (validation coop si campagne officielle).',
                style: jakarta(12, color: AppColors.muted),
              ),
              const SizedBox(height: 12),
              TextField(controller: producerId, decoration: _dec('producerId')),
              const SizedBox(height: 8),
              TextField(controller: name, decoration: _dec('Nom campagne')),
              const SizedBox(height: 12),
              SwipeCta(
                label: 'Glissez · campagne',
                icon: Symbols.calendar_month_rounded,
                onConfirm: _campaign,
              ),
              const SizedBox(height: 16),
              TextField(controller: crop, decoration: _dec('Culture')),
              const SizedBox(height: 8),
              TextField(
                controller: area,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: _dec('Surface (ha)'),
              ),
              const SizedBox(height: 12),
              SwipeCta(
                label: 'Glissez · plan',
                icon: Symbols.agriculture_rounded,
                onConfirm: _plan,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lectures agro + alertes — libellés humains, jamais dump key:value / Map.
class TechAgroBrowsePage extends StatefulWidget {
  const TechAgroBrowsePage({super.key});

  @override
  State<TechAgroBrowsePage> createState() => _TechAgroBrowsePageState();
}

class _TechAgroBrowsePageState extends State<TechAgroBrowsePage> {
  final sections = <_AgroSection>[].obs;
  final error = RxnString();
  final loading = false.obs;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    error.value = null;
    loading.value = true;
    sections.clear();
    try {
      Future<void> add(
          String title, Future<List<Map<String, dynamic>>> f) async {
        final list = await f;
        sections.add(_AgroSection(
          title: title,
          total: list.length,
          rows: [
            for (final e in list.take(8)) _agroItemSummary(e),
          ],
        ));
      }

      await add('Alertes', _tech.alerts());
      await add('Campagnes', _tech.agroCampaigns());
      await add('Calendriers', _tech.agroCalendars());
      await add('Plans', _tech.agroPlans());
      await add('Rotation', _tech.agroRotation());
      await add('Production', _tech.agroProduction());
    } on ApiException catch (e) {
      error.value = e.userMessage;
    } finally {
      loading.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Agro & alertes', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
          actions: [
            IconButton(
                onPressed: _load, icon: const Icon(Symbols.refresh_rounded))
          ],
        ),
        body: Obx(() {
          if (loading.value && sections.isEmpty) {
            return const Center(
                child: CircularProgressIndicator(color: AppColors.forest));
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (error.value != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(error.value!,
                      style: jakarta(13, color: AppColors.coral)),
                ),
              if (sections.isEmpty && error.value == null)
                Text('Aucune donnée agro pour ce périmètre.',
                    style: jakarta(13, color: AppColors.muted)),
              for (final s in sections) ...[
                Text('${s.title} (${s.total})',
                    style: jakarta(16, weight: FontWeight.w800)),
                const SizedBox(height: 8),
                if (s.rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('Rien à afficher.',
                        style: jakarta(12, color: AppColors.muted)),
                  )
                else
                  for (final row in s.rows)
                    _box(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(row.title,
                              style: jakarta(13, weight: FontWeight.w700)),
                          if (row.sub != null) ...[
                            const SizedBox(height: 2),
                            Text(row.sub!,
                                style: jakarta(12, color: AppColors.muted)),
                          ],
                        ],
                      ),
                    ),
                const SizedBox(height: 8),
              ],
            ],
          );
        }),
      ),
    );
  }
}

class _AgroSection {
  const _AgroSection({
    required this.title,
    required this.total,
    required this.rows,
  });
  final String title;
  final int total;
  final List<_AgroRow> rows;
}

class _AgroRow {
  const _AgroRow({required this.title, this.sub});
  final String title;
  final String? sub;
}

/// Stats périmètre + scoops/orgs.
class TechPerimeterPage extends StatefulWidget {
  const TechPerimeterPage({super.key});

  @override
  State<TechPerimeterPage> createState() => _TechPerimeterPageState();
}

class _TechPerimeterPageState extends State<TechPerimeterPage> {
  Map<String, dynamic>? overview;
  Map<String, dynamic>? prodStats;
  final scoops = <Map<String, dynamic>>[].obs;
  final orgs = <Map<String, dynamic>>[].obs;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => error = null);
    try {
      overview = await _tech.statsOverview();
      prodStats = await _tech.producersStats();
      scoops.assignAll(await _tech.scoops());
      orgs.assignAll(await _tech.organisations());
    } on ApiException catch (e) {
      error = e.userMessage;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Périmètre', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (error != null)
              Text(error!, style: jakarta(13, color: AppColors.coral)),
            Text('Vue d’ensemble', style: jakarta(16, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            _box(
                child: _PerimeterStatsBlock(
              overview: overview,
              prodStats: prodStats,
            )),
            const SizedBox(height: 12),
            Text('Coopératives (${scoops.length})',
                style: jakarta(16, weight: FontWeight.w800)),
            for (final e in scoops)
              Pressable(
                onTap: e['id'] == null
                    ? null
                    : () async {
                        try {
                          final d = await _tech.scoop(e['id'].toString());
                          showToast('${d['name'] ?? d['id']}',
                              icon: Symbols.apartment_rounded);
                        } on ApiException catch (err) {
                          showToast(err.userMessage,
                              icon: Symbols.error_rounded);
                        }
                      },
                child: _box(
                    child: Text('${e['name'] ?? e['id']}',
                        style: jakarta(13, weight: FontWeight.w700))),
              ),
            Text('GIE (${orgs.length})',
                style: jakarta(16, weight: FontWeight.w800)),
            for (final e in orgs)
              Pressable(
                onTap: e['id'] == null
                    ? null
                    : () async {
                        try {
                          final d =
                              await _tech.organisation(e['id'].toString());
                          showToast('${d['name'] ?? d['id']}',
                              icon: Symbols.groups_rounded);
                        } on ApiException catch (err) {
                          showToast(err.userMessage,
                              icon: Symbols.error_rounded);
                        }
                      },
                child: _box(
                    child: Text('${e['name'] ?? e['id']}',
                        style: jakarta(13, weight: FontWeight.w700))),
              ),
          ],
        ),
      ),
    );
  }
}

String _scalar(dynamic v) {
  if (v == null) return '';
  if (v is Map || v is List) return '';
  final s = '$v'.trim();
  if (s.isEmpty || s == 'null') return '';
  // UUID / ids techniques : ne pas afficher en libellé principal.
  if (RegExp(r'^[0-9a-fA-F-]{20,}$').hasMatch(s)) return '';
  return s;
}

String _firstScalar(Map<String, dynamic> e, List<String> keys) {
  for (final k in keys) {
    final s = _scalar(e[k]);
    if (s.isNotEmpty) return s;
  }
  return '';
}

String _opSummary(Map<String, dynamic> e, {bool includeDate = false}) {
  final kind = _firstScalar(e, ['kind', 'step', 'type']);
  final who = _firstScalar(e, ['producerName', 'producer', 'crop', 'name']);
  final when = includeDate
      ? _firstScalar(e, ['doneAt', 'dueAt', 'date', 'scheduledAt'])
      : '';
  final parts = <String>[
    if (kind.isNotEmpty) kind else 'Opération',
    if (who.isNotEmpty) who,
    if (when.isNotEmpty) when,
  ];
  return parts.join(' · ');
}

String _dossierSummary(Map<String, dynamic> e) {
  final status = _firstScalar(e, ['status']);
  final code = _firstScalar(e, ['code', 'reference', 'ref']);
  final notes = () {
    final draft = e['draft'];
    if (draft is Map) {
      return _scalar(draft['notes']);
    }
    return _firstScalar(e, ['notes', 'label', 'title']);
  }();
  final statusLabel = status.isEmpty ? 'brouillon' : status;
  if (code.isNotEmpty) return '$code · $statusLabel';
  if (notes.isNotEmpty) {
    final short = notes.length > 48 ? '${notes.substring(0, 48)}…' : notes;
    return '$short · $statusLabel';
  }
  return 'Dossier · $statusLabel';
}

String _docSummary(Map<String, dynamic> d) {
  final name =
      _firstScalar(d, ['name', 'filename', 'fileName', 'label', 'type']);
  if (name.isNotEmpty) return name;
  return 'Pièce jointe';
}

_AgroRow _agroItemSummary(Map<String, dynamic> e) {
  final title = _firstScalar(e, [
    'title',
    'name',
    'kind',
    'crop',
    'product',
    'type',
    'code',
    'label',
    'message',
  ]);
  final subParts = <String>[
    _firstScalar(e, ['status', 'state', 'severity']),
    _firstScalar(e,
        ['producerName', 'producer', 'scoopName', 'campaign', 'campaignName']),
    _firstScalar(e, ['village', 'locality', 'areaHa', 'ha']),
    _firstScalar(
        e, ['startDate', 'endDate', 'date', 'observedAt', 'createdAt']),
  ].where((s) => s.isNotEmpty).toList();
  return _AgroRow(
    title: title.isEmpty ? 'Élément' : title,
    sub: subParts.isEmpty ? null : subParts.join(' · '),
  );
}

/// Affiche stats overview / producteurs en libellés, jamais Map.toString().
class _PerimeterStatsBlock extends StatelessWidget {
  const _PerimeterStatsBlock({this.overview, this.prodStats});

  final Map<String, dynamic>? overview;
  final Map<String, dynamic>? prodStats;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      ..._flatRows(overview, prefix: ''),
      ..._flatRows(prodStats, prefix: overview == null ? '' : 'Producteurs · '),
    ];
    if (rows.isEmpty) {
      return Row(
        children: [
          const Icon(Symbols.info_rounded, size: 18, color: AppColors.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Aucune statistique disponible pour ce périmètre.',
                style: jakarta(13, color: AppColors.muted, height: 1.35)),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final r in rows.take(16))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 140,
                  child: Text(r.$1,
                      style: jakarta(12,
                          color: AppColors.muted, weight: FontWeight.w600)),
                ),
                Expanded(
                  child: Text(r.$2,
                      style: jakarta(13,
                          weight: FontWeight.w600, color: AppColors.ink)),
                ),
              ],
            ),
          ),
      ],
    );
  }

  List<(String, String)> _flatRows(Map<String, dynamic>? map,
      {required String prefix}) {
    if (map == null || map.isEmpty) return const [];
    final out = <(String, String)>[];
    void walk(String path, dynamic value, {int depth = 0}) {
      if (value == null) return;
      if (value is Map) {
        if (depth >= 2 || value.isEmpty) {
          final parts = <String>[];
          value.forEach((k, v) {
            if (v == null) return;
            if (v is Map || v is List) return;
            parts.add('${_label('$k')} : ${_fmt(v)}');
          });
          if (parts.isNotEmpty) {
            out.add(('$prefix$path', parts.join(' · ')));
          }
          return;
        }
        value.forEach((k, v) {
          final next = path.isEmpty ? _label('$k') : '$path · ${_label('$k')}';
          walk(next, v, depth: depth + 1);
        });
        return;
      }
      if (value is List) {
        out.add(('$prefix$path', '${value.length} élément(s)'));
        return;
      }
      out.add(('$prefix$path', _fmt(value)));
    }

    map.forEach((k, v) => walk(_label(k), v));
    return out;
  }

  String _label(String key) {
    switch (key) {
      case 'producers':
      case 'producersCount':
      case 'totalProducers':
        return 'Producteurs';
      case 'plots':
      case 'plotsCount':
      case 'totalPlots':
        return 'Parcelles';
      case 'areaHa':
      case 'totalAreaHa':
        return 'Hectares';
      case 'scoops':
      case 'scoopsCount':
        return 'Coopératives';
      case 'campaigns':
      case 'campaignsCount':
        return 'Campagnes';
      case 'active':
        return 'Actifs';
      case 'pending':
        return 'En attente';
      case 'archived':
        return 'Archivés';
      default:
        if (key.isEmpty) return key;
        return key[0].toUpperCase() + key.substring(1);
    }
  }

  String _fmt(dynamic v) {
    if (v is bool) return v ? 'Oui' : 'Non';
    if (v is num) {
      if (v == v.roundToDouble()) return '${v.round()}';
      return v.toStringAsFixed(1).replaceAll('.', ',');
    }
    final s = '$v'.trim();
    return s.isEmpty ? '—' : s;
  }
}
