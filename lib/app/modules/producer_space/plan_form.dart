import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/crop_cycle.dart';
import '../../services/api_client.dart';
import '../../services/offline.dart';
import '../../services/producer_me_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import 'campaigns_tab.dart' show showNewCampaignSheet;
import '../../services/session_service.dart';
import '../../routes/app_routes.dart';
import 'money_forms.dart' show commonCrops, FormChoice, FormInputBox;
import 'my_plots.dart';
import 'space_data.dart';
import 'space_widgets.dart';

/// Formulaire de plan encore ouvert : le relevé y revient, sans en ouvrir un second.
class PlanFormHold {
  PlanFormHold._();

  static PlanFormViewState? current;
  static Map<String, dynamic>? pendingPlot;

  static bool get isOpen => current != null && current!.mounted;

  static void offerSurveyedPlot(Map<String, dynamic> plot) {
    pendingPlot = plot;
    current?.applySurveyedPlot(plot);
  }
}

/// Ouvre « Planifier mes cultures » (option : période déjà choisie).
/// Recharge l'espace au retour si un plan a été enregistré.
Future<void> openPlanForm({String? campaign}) async {
  final saved = await Get.to<bool>(
    () => PlanFormView(campaign: campaign),
    // Nommée : le relevé d'une parcelle revient ici (et pas à l'accueil).
    routeName: Routes.producerPlanForm,
    transition: Transition.cupertino,
    duration: Motion.page,
  );
  if (saved == true) await Get.find<ProducerSpace>().load();
}

// ───────────────────────────── ligne de travail

/// Une culture du plan, en cours d'édition (`PlanLineDto`).
class _Line {
  _Line({
    required this.crop,
    required this.areaHa,
    this.sowingMonth = '',
    this.sowingDate = '',
    this.expectedKg,
    List<_Input>? inputs,
    this.extra = const {},
    this.plotKey = '',
    this.plotTitle = '',
    this.plotId,
  }) : inputs = inputs ?? [];

  factory _Line.fromPlan(PlanLine l) => _Line(
        crop: l.crop,
        areaHa: l.areaHa,
        sowingMonth: l.sowingMonth,
        sowingDate: l.sowingDate,
        expectedKg: l.expectedKg > 0 ? l.expectedKg.round() : null,
        inputs: [
          for (final i in (l.raw['inputs'] as List? ?? const []))
            if (i is Map)
              _Input('${i['name'] ?? ''}', (i['quantity'] as num?) ?? 0,
                  '${i['unit'] ?? 'kg'}'),
        ],
        plotId: _serverPlotId(l),
        plotKey: _serverPlotId(l) ??
            (l.plotCode.isEmpty ? '' : 'code:${l.plotCode}'),
        plotTitle: l.plotCode.isEmpty ? '' : 'Parcelle ${l.plotCode}',
      );

  static String? _serverPlotId(PlanLine l) {
    final id = '${l.raw['plotId'] ?? ''}'.trim();
    return id.isEmpty || id == 'null' ? null : id;
  }

  /// Parcelle choisie : clé interne, nom affiché, identifiant serveur
  /// (`plotId`, seulement si la parcelle existe côté API).
  String plotKey;
  String plotTitle;
  String? plotId;

  String crop;
  double areaHa;
  String sowingMonth; // AAAA-MM, vide si non indiqué
  String sowingDate; // AAAA-MM-JJ, vide si le jour n'est pas précisé

  /// « Semé le 12 mars 2026 » ou « Semé en mars 2026 ».
  String get sowingLabel => sowingDate.isNotEmpty
      ? 'Semé le ${_day(sowingDate)}'
      : sowingMonth.isEmpty
          ? 'Date de semis à préciser'
          : 'Semé en ${monthLabel(sowingMonth)}';
  int? expectedKg;
  final List<_Input> inputs;
  final Map<String, dynamic> extra;

  Map<String, dynamic> toJson() => {
        ...extra,
        if (plotId != null) 'plotId': plotId,
        'crop': crop.trim(),
        'areaHa': double.parse(areaHa.toStringAsFixed(4)),
        'sowingMonth': sowingMonth.isEmpty ? null : sowingMonth,
        'sowingDate': sowingDate.isEmpty ? null : sowingDate,
        'expectedKg': expectedKg,
        if (inputs.isNotEmpty) 'inputs': [for (final i in inputs) i.toJson()],
      };
}

/// Une parcelle où l'on peut planifier une culture.
class _PlotOpt {
  const _PlotOpt({
    required this.key,
    required this.title,
    required this.ha,
    required this.phone,
    this.serverId,
  });
  final String key, title;

  /// Surface connue en ha (0 = inconnue : pas de plafond).
  final double ha;

  /// Relevée sur ce téléphone (sinon enregistrée à la coopérative).
  final bool phone;
  final String? serverId;
}

class _Input {
  _Input(this.name, this.quantity, this.unit);
  String name;
  num quantity;
  String unit;
  Map<String, dynamic> toJson() =>
      {'name': name.trim(), 'quantity': quantity, 'unit': unit.trim()};
}

String _ha(double v) => v % 1 == 0
    ? v.toStringAsFixed(0)
    : v.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '').replaceAll('.', ',');

// ───────────────────────────── page

/// « Planifier mes cultures » : `POST /me/plans`, ou `PATCH /me/plans/:id`
/// quand j'ai déjà un plan pour la période (l'API n'en accepte qu'un).
class PlanFormView extends StatefulWidget {
  const PlanFormView({super.key, this.campaign});
  final String? campaign;

  @override
  State<PlanFormView> createState() => PlanFormViewState();
}

class PlanFormViewState extends State<PlanFormView> {
  final d = Get.find<ProducerSpace>();
  final notes = TextEditingController();
  final lines = <_Line>[];
  String? campaign;
  Plan? existing;
  String? error;
  bool _saving = false;

  /// Étape affichée : 0 période, 1 cultures, 2 vérifier.
  int step = 0;
  bool forward = true;

  /// Parcelles enregistrées côté API (si le compte peut les lire).
  List<_PlotOpt> _serverPlots = const [];
  bool _plotsFromCache = false;
  bool _plotsNeverLoaded = false;
  Worker? _plotsWatch;
  Worker? _spaceErrorWatch;
  String? _selectedSurveyPlotKey;
  bool _applyingSurveyPlot = false;

  /// Mes parcelles : d'abord celles relevées ici, puis celles de la coopérative.
  List<_PlotOpt> get _plots {
    final local = MyPlots.list();
    final localIds = <String>{
      for (final p in local) ...[
        p.localId,
        'local:${p.localId}',
        if (p.remoteId != null) p.remoteId!,
        p.code,
      ]
    };
    bool mine(String? id) =>
        id != null && id.isNotEmpty && localIds.contains(id);

    final out = <_PlotOpt>[];
    final seen = <String>{};
    void add(_PlotOpt p) {
      if (p.key.isEmpty || !seen.add(p.key)) return;
      if (p.serverId != null && p.serverId!.isNotEmpty) seen.add(p.serverId!);
      out.add(p);
    }

    for (final p in local) {
      add(_PlotOpt(
          key: p.remoteId ?? 'local:${p.localId}',
          serverId: p.remoteId,
          title: p.title,
          ha: p.areaHa,
          phone: true));
    }
    for (final p in _serverPlots) {
      if (mine(p.key) || mine(p.serverId)) continue;
      add(p);
    }
    for (final p in MyPlots.registered()) {
      if (mine(p.remoteId) || mine(p.localId)) continue;
      add(_PlotOpt(
          key: p.remoteId ?? p.localId,
          serverId: p.remoteId,
          title: p.title,
          ha: p.areaHa,
          phone: false));
    }
    for (final plan in d.plans) {
      for (final l in plan.lines) {
        final id = _Line._serverPlotId(l);
        if (id == null || seen.contains(id) || mine(id)) continue;
        final known = [
          ...MyPlots.registered(),
          ...local,
        ].firstWhereOrNull(
            (p) => p.remoteId == id || p.localId == id || p.code == l.plotCode);
        add(_PlotOpt(
            key: id,
            serverId: id,
            title: known?.title ??
                (l.plotCode.isEmpty ? 'Parcelle' : 'Parcelle ${l.plotCode}'),
            ha: known?.areaHa ?? 0,
            phone: known?.surveyedHere ?? false));
      }
    }
    return out;
  }

  /// Visible pour les tests : classement des parcelles du formulaire.
  List<({String title, double ha, bool phone})> get debugPlotChoices =>
      [for (final p in _plots) (title: p.title, ha: p.ha, phone: p.phone)];

  /// Surface déjà prise sur chaque parcelle par les autres lignes du plan.
  Map<String, double> _usedExcept(int? index) {
    final m = <String, double>{};
    for (final (i, l) in lines.indexed) {
      if (i == index || l.plotKey.isEmpty) continue;
      m[l.plotKey] = (m[l.plotKey] ?? 0) + l.areaHa;
    }
    return m;
  }

  Future<void> _loadServerPlots() async {
    try {
      if (appOffline) {
        if (!mounted) return;
        final cached = MyPlots.registered();
        setState(() {
          _plotsFromCache = cached.isNotEmpty || MyPlots.list().isNotEmpty;
          _plotsNeverLoaded = cached.isEmpty && MyPlots.list().isEmpty;
          _serverPlots = [
            for (final p in cached)
              if (MyPlots.list().every(
                  (m) => m.remoteId != p.remoteId && m.localId != p.localId))
                _PlotOpt(
                  key: p.remoteId ?? p.localId,
                  serverId: p.remoteId,
                  title: p.title,
                  ha: p.areaHa,
                  phone: false,
                ),
          ];
        });
        return;
      }
      final items = await Get.find<ProducerMeService>().myPlots();
      await Get.find<SessionService>().persistServerMyPlots(items);
      double n(dynamic v) =>
          v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
      if (!mounted) return;
      setState(() {
        _plotsFromCache = false;
        _plotsNeverLoaded = false;
        final localRemote = {
          for (final p in MyPlots.list())
            if (p.remoteId != null) p.remoteId!
        };
        _serverPlots = [
          for (final m in items)
            if ('${m['id'] ?? ''}'.isNotEmpty &&
                !localRemote.contains('${m['id']}'))
              _PlotOpt(
                key: '${m['id']}',
                serverId: '${m['id']}',
                title: '${m['landmark'] ?? ''}'.trim().isNotEmpty
                    ? '${m['landmark']}'.trim()
                    : 'Parcelle ${m['number'] ?? m['code'] ?? ''}'.trim(),
                ha: n(m['areaHa'] ?? m['declaredAreaHa']),
                phone: false,
              ),
        ];
      });
    } catch (_) {
      if (!mounted) return;
      final cached = MyPlots.registered();
      setState(() {
        _plotsFromCache = cached.isNotEmpty || MyPlots.list().isNotEmpty;
        _plotsNeverLoaded = cached.isEmpty && MyPlots.list().isEmpty;
        _serverPlots = [
          for (final p in cached)
            if (MyPlots.list().every(
                (m) => m.remoteId != p.remoteId && m.localId != p.localId))
              _PlotOpt(
                key: p.remoteId ?? p.localId,
                serverId: p.remoteId,
                title: p.title,
                ha: p.areaHa,
                phone: false,
              ),
        ];
      });
    }
  }

  Future<void> _survey() async {
    await MyPlots.survey();
    if (mounted) setState(() {});
  }

  /// Périodes où l'on peut encore planifier (pas clôturées), en cours d'abord.
  List<Campaign> get _open => [
        ...d.campaigns.where((c) => c.running),
        ...d.campaigns.where((c) => c.status == 'planifiée'),
      ];

  bool get _locked =>
      existing != null &&
      !existing!.personal &&
      existing!.status != 'brouillon';

  @override
  void initState() {
    super.initState();
    PlanFormHold.current = this;
    final open = _open;
    final wanted = widget.campaign;
    _select(wanted != null && open.any((c) => c.name == wanted)
        ? wanted
        : (open.isEmpty ? null : open.first.name));
    MyPlots.init().then((_) {
      if (mounted) setState(() {});
      _tryApplyPendingPlot();
    });
    // Une parcelle relevée pendant le plan apparaît tout de suite.
    _plotsWatch = ever(Get.find<SessionService>().plots, (_) {
      if (mounted) setState(() {});
      _tryApplyPendingPlot();
    });
    _spaceErrorWatch = ever(d.error, (msg) {
      if (!mounted || _saving) return;
      if (msg == null &&
          error != null &&
          (error == 'Indisponible' ||
              error!.contains('connexion') ||
              error!.contains('charger'))) {
        setState(() => error = null);
      }
    });
    final args = Get.arguments;
    if (args is Map &&
        ('${args['plotClientId'] ?? ''}'.trim().isNotEmpty ||
            '${args['plotId'] ?? ''}'.trim().isNotEmpty ||
            '${args['plotCode'] ?? ''}'.trim().isNotEmpty)) {
      PlanFormHold.pendingPlot = Map<String, dynamic>.from(args);
    }
    _loadServerPlots().then((_) => _tryApplyPendingPlot());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tryApplyPendingPlot();
    });
  }

  void _tryApplyPendingPlot() {
    final pending = PlanFormHold.pendingPlot;
    if (pending != null) applySurveyedPlot(pending);
  }

  @override
  void dispose() {
    if (identical(PlanFormHold.current, this)) PlanFormHold.current = null;
    _plotsWatch?.dispose();
    _spaceErrorWatch?.dispose();
    notes.dispose();
    super.dispose();
  }

  /// Parcelle tout juste relevée : on la choisit sans perdre les lignes.
  void applySurveyedPlot(Map plot) {
    PlanFormHold.pendingPlot = Map<String, dynamic>.from(plot);
    if (!mounted) return;
    final clientId = '${plot['plotClientId'] ?? ''}'.trim();
    final remoteId = '${plot['plotId'] ?? ''}'.trim();
    final code = '${plot['plotCode'] ?? ''}'.trim();
    final hasId = remoteId.isNotEmpty || clientId.isNotEmpty;
    final match = _plots.where((p) {
      if (remoteId.isNotEmpty &&
          (p.serverId == remoteId || p.key == remoteId)) {
        return true;
      }
      if (clientId.isNotEmpty &&
          (p.key == 'local:$clientId' ||
              p.key == clientId ||
              p.serverId == clientId)) {
        return true;
      }
      if (!hasId && code.isNotEmpty && p.title.contains(code)) return true;
      return false;
    }).firstOrNull;
    if (match == null) {
      setState(() {});
      return;
    }
    if (_applyingSurveyPlot) return;
    _applyingSurveyPlot = true;
    PlanFormHold.pendingPlot = null;
    _selectedSurveyPlotKey = match.key;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _applyingSurveyPlot = false;
        return;
      }
      try {
        await _editLine(null, match.key);
      } finally {
        _applyingSurveyPlot = false;
      }
    });
  }

  /// Visible pour les tests : nombre de cultures déjà saisies.
  int get debugLineCount => lines.length;

  /// Visible pour les tests : ajoute une culture sans ouvrir la feuille.
  void debugAddLine({
    required String crop,
    required double areaHa,
    String plotKey = '',
    String plotTitle = '',
  }) {
    setState(() {
      lines.add(_Line(
        crop: crop,
        areaHa: areaHa,
        plotKey: plotKey,
        plotTitle: plotTitle,
      ));
    });
  }

  /// Visible pour les tests : parcelle choisie après le relevé.
  String? get debugSelectedPlotKey => _selectedSurveyPlotKey;

  /// Visible pour les tests : aller à une étape du formulaire.
  void debugGo(int to) => _go(to);

  /// Visible pour les tests : enregistrer le plan comme le ferait le glisser.
  Future<void> debugSave() => _save();

  /// Change de période : reprend le plan existant s'il y en a un.
  void _select(String? name, {bool force = false}) {
    if (!force && name != null && name == campaign && lines.isNotEmpty) return;
    campaign = name;
    final c = d.campaigns.firstWhereOrNull((x) => x.name == name);
    existing = c == null ? null : d.plans.firstWhereOrNull((p) => p.isFor(c));
    lines
      ..clear()
      ..addAll(
          [for (final l in existing?.lines ?? const []) _Line.fromPlan(l)]);
    notes.text = existing?.notes ?? '';
    error = null;
    if (mounted) setState(() {});
  }

  Future<void> _editLine([int? index, String? plotKey]) async {
    final res = await Get.bottomSheet<_Line?>(
      _LineSheet(
        line: index == null ? null : lines[index],
        initialPlotKey: index == null ? plotKey : null,
        plots: _plots,
        used: _usedExcept(index),
        onSurvey: () {
          Get.back<void>();
          _survey();
        },
      ),
      isScrollControlled: true,
      barrierColor: const Color(0x8C0A140F),
    );
    if (res == null) return;
    if (res.crop.trim().isEmpty) return;
    setState(() {
      if (index == null) {
        lines.add(res);
      } else {
        lines[index] = res;
      }
      error = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    if (campaign == null) {
      setState(() => error = 'Choisissez d\'abord une période.');
      return;
    }
    if (lines.isEmpty) {
      setState(() => error = 'Ajoutez au moins une culture.');
      return;
    }
    if (lines.length > 30) {
      setState(() => error = '30 cultures au plus par plan.');
      return;
    }
    final sel = d.campaigns.firstWhereOrNull((c) => c.name == campaign);
    setState(() => _saving = true);
    try {
      await d.savePlanLocal(
        existing: existing,
        campaign: campaign!,
        campaignId: sel?.id,
        lines: [for (final l in lines) l.toJson()],
        notes: notes.text.trim(),
      );
      closeThenToast(appOffline ? 'offline.kept'.tr : 'Plan enregistré',
          icon: Symbols.check_circle_rounded, result: true);
    } on ApiException catch (e) {
      if (e.code == 'PLAN_EXISTS') {
        // L'API renvoie l'id du plan existant : on le recharge pour le compléter.
        final mine = [...lines];
        await d.load();
        if (!mounted) return;
        _select(campaign, force: true);
        final known = {for (final l in lines) '${l.crop}|${l.plotKey}'};
        lines.addAll(
            mine.where((l) => !known.contains('${l.crop}|${l.plotKey}')));
        setState(() {
          _saving = false;
          error =
              'Vous aviez déjà un plan pour cette période : il est chargé avec vos ajouts. Vérifiez puis glissez à nouveau.';
        });
        return;
      }
      final det = e.details is Map ? e.details as Map : const {};
      setState(() {
        _saving = false;
        error = switch (e.code) {
          'PLOT_AREA_EXCEEDED' =>
            'Trop de surface sur une parcelle : il reste ${_ha(((det['freeAreaHa'] as num?) ?? 0).toDouble())} ha libres sur ${_ha(((det['plotAreaHa'] as num?) ?? 0).toDouble())} ha. Corrigez à l\'étape 2.',
          'CAMPAIGN_CLOSED' =>
            'Cette période est clôturée : plus de nouveau plan.',
          'PLAN_NOT_DRAFT' =>
            'Ce plan a déjà été validé par la coopérative : il n\'est plus modifiable.',
          _ => e.userMessage,
        };
      });
    } catch (_) {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _createCampaign() async {
    final before = {for (final c in d.campaigns) c.id};
    await showNewCampaignSheet(startNow: true);
    if (!mounted) return;
    final open = _open;
    final created = open.firstWhereOrNull((c) => !before.contains(c.id));
    if (created != null) {
      lines.clear();
      campaign = null;
      _select(created.name);
    } else if (campaign == null && open.isNotEmpty) {
      _select(open.first.name);
    }
    setState(() {});
  }

  void _go(int to) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      forward = to > step;
      step = to;
      error = null;
    });
  }

  void _back() => step == 0 ? Get.back<void>() : _go(step - 1);

  static const _titles = [
    'Pour quelle période ?',
    'Qu\'allez-vous semer ?',
    'Vérifiez votre plan',
  ];

  @override
  Widget build(BuildContext context) {
    final open = _open;
    final selected = open.firstWhereOrNull((c) => c.name == campaign);
    final subs = [
      'Choisissez la période où vous allez cultiver.',
      'Une culture, une parcelle, une surface, une date de semis. La récolte se propose toute seule.',
      'Si tout est bon, glissez en bas pour enregistrer.',
    ];
    // Bouton du bas : ce qu'il fait, et pourquoi il est bloqué.
    final (String cta, String? blocked) = switch (step) {
      0 => (
          'Glissez pour continuer',
          open.isEmpty
              ? 'Créez d\'abord une période'
              : selected == null
                  ? 'Choisissez une période'
                  : _locked
                      ? 'Ce plan est déjà validé : choisissez une autre période'
                      : null
        ),
      1 => (
          'Glissez pour continuer',
          _plots.isEmpty
              ? 'Relevez d\'abord une parcelle'
              : lines.isEmpty
                  ? 'Ajoutez au moins une culture'
                  : lines.any((l) => l.plotKey.isEmpty)
                      ? 'Choisissez la parcelle de chaque culture'
                      : null
        ),
      _ => (
          existing == null
              ? 'Glissez pour enregistrer mon plan'
              : 'Glissez pour mettre à jour mon plan',
          null
        ),
    };
    return PopScope(
      canPop: step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: StatusBarStyle(
        dark: true,
        child: Scaffold(
          backgroundColor: AppColors.cream,
          body: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: Column(children: [
              DarkHeader(
                padding: const EdgeInsets.fromLTRB(16, 6, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Pressable(
                        onTap: _back,
                        child: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppColors.white(.12),
                            shape: BoxShape.circle,
                          ),
                          child: Sym(
                              step == 0
                                  ? Symbols.close_rounded
                                  : Symbols.arrow_back_rounded,
                              size: 22,
                              color: Colors.white),
                        ),
                      ),
                      const Spacer(),
                      Text('Étape ${step + 1} sur 3',
                          style: mono(12,
                              weight: FontWeight.w700,
                              color: AppColors.white(.7))),
                    ]),
                    if (_plotsFromCache || _plotsNeverLoaded) ...[
                      const SizedBox(height: 10),
                      Text(
                          _plotsNeverLoaded
                              ? 'offline.neverLoaded'.tr
                              : 'offline.cacheHint'.tr,
                          style: jakarta(13, color: AppColors.white(.8))),
                    ],
                    const SizedBox(height: 14),
                    AnimatedSwitcher(
                      duration: Motion.fast,
                      child: Column(
                        key: ValueKey(step),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_titles[step],
                              style: display(28, color: Colors.white)),
                          const SizedBox(height: 4),
                          Text(subs[step],
                              style: jakarta(14,
                                  weight: FontWeight.w500,
                                  color: AppColors.white(.75),
                                  height: 1.35)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    _Progress(
                      step: step,
                      onTap: (i) {
                        if (i < step) _go(i);
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: Motion.medium,
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) {
                    final incoming = child.key == ValueKey('body-$step');
                    final dx = (incoming == forward) ? .12 : -.12;
                    return FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween(begin: Offset(dx, 0), end: Offset.zero)
                            .animate(anim),
                        child: child,
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey('body-$step'),
                    child: switch (step) {
                      0 => _seasonStep(open, selected),
                      1 => _cropsStep(),
                      _ => _reviewStep(selected),
                    },
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(
                    16, 10, 16, 12 + MediaQuery.paddingOf(context).bottom),
                decoration: const BoxDecoration(
                  color: AppColors.cream,
                  border: Border(top: BorderSide(color: AppColors.divider)),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  if (error != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.redSoft,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(error!,
                          style: jakarta(13.5,
                              weight: FontWeight.w700,
                              color: AppColors.redInk)),
                    ),
                    const SizedBox(height: 10),
                  ],
                  SwipeCta.dark(
                    key: ValueKey('cta-$step'),
                    label: cta,
                    busyLabel: step == 2 ? 'Enregistrement…' : null,
                    icon: step == 2
                        ? Symbols.check_rounded
                        : Symbols.arrow_forward_rounded,
                    onConfirm: blocked != null || _saving
                        ? null
                        : step == 2
                            ? _save
                            : () async => _go(step + 1),
                  ),
                  if (blocked != null) ...[
                    const SizedBox(height: 8),
                    Text(blocked,
                        textAlign: TextAlign.center,
                        style: jakarta(13,
                            weight: FontWeight.w600, color: AppColors.muted)),
                  ],
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ── Étape 1 : la période
  Widget _seasonStep(List<Campaign> open, Campaign? selected) {
    final w = MediaQuery.sizeOf(context).width;
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.only(top: 18, bottom: 20),
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: _Explain(
            icon: Symbols.lightbulb_rounded,
            title: 'Planifier mes cultures',
            text:
                'Choisissez d\'abord la période de culture, puis indiquez quoi semer, sur quelle parcelle, et quand.',
          ),
        ),
        const SizedBox(height: 18),
        if (open.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SpaceEmpty(
                  icon: Symbols.event_busy_rounded,
                  title: 'Aucune période ouverte',
                  text:
                      'Créez la vôtre en 30 secondes : un nom et deux dates. Vous reviendrez ici ensuite.',
                ),
                const SizedBox(height: 12),
                _BigButton(
                  icon: Symbols.add_rounded,
                  label: 'Créer une période',
                  onTap: _createCampaign,
                ),
              ],
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Row(children: [
              Expanded(
                child: Text(
                    open.length == 1
                        ? 'Votre période'
                        : 'Vos ${open.length} périodes',
                    style: jakarta(16, weight: FontWeight.w800)),
              ),
              if (open.length > 1) ...[
                const Sym(Symbols.swipe_left_rounded,
                    size: 16, color: AppColors.muted),
                const SizedBox(width: 4),
                Text('Faites glisser',
                    style: jakarta(12, color: AppColors.muted)),
              ],
            ]),
          ),
          // Carrousel pleine largeur d'écran : rien ne déborde d'une carte.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, c) in open.indexed) ...[
                    if (i > 0) const SizedBox(width: 12),
                    SizedBox(
                      width: open.length == 1 ? w - 32 : w * .76,
                      child: _SeasonCard(
                        c: c,
                        on: c.name == campaign,
                        plan: d.plans.firstWhereOrNull((p) => p.isFor(c)),
                        onTap: () => _select(c.name),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (selected != null) ...[
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _Outcome(
                warn: _locked,
                text: _locked
                    ? 'Votre plan pour cette période a déjà été validé par la coopérative : il ne peut plus être changé.'
                    : existing != null
                        ? 'Vous avez déjà un plan ici. Il est repris à l\'étape suivante : vous pourrez le compléter.'
                        : selected.personal
                            ? 'C\'est votre période : votre plan sera validé tout de suite.'
                            : 'Période de la coopérative : elle relira votre plan avant de le valider.',
              ),
            ),
          ],
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _BigButton(
              icon: Symbols.add_rounded,
              label: 'Créer une nouvelle période',
              light: true,
              onTap: _createCampaign,
            ),
          ),
        ],
      ],
    );
  }

  // ── Étape 2 : les cultures
  Widget _cropsStep() {
    final total = lines.fold<double>(0, (t, l) => t + l.areaHa);
    final plots = _plots;
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
      children: [
        _PlotsBanner(plots: plots, onSurvey: _survey),
        const SizedBox(height: 14),
        if (plots.isEmpty)
          const SizedBox.shrink()
        else if (lines.isEmpty) ...[
          const _Explain(
            icon: Symbols.potted_plant_rounded,
            title: 'Pour chaque culture, on vous demande :',
            text:
                '1. Laquelle (oignon, tomate…)\n2. Sur quelle parcelle, et quelle surface\n3. Le mois où vous semez (facultatif)',
          ),
          const SizedBox(height: 14),
          const _Example(),
        ] else ...[
          Row(children: [
            Expanded(
              child: Text(
                  '${lines.length} culture${lines.length > 1 ? 's' : ''}, ${_ha(total)} ha',
                  style: jakarta(16, weight: FontWeight.w800)),
            ),
            Text('Touchez pour corriger',
                style: jakarta(12, color: AppColors.muted)),
          ]),
          const SizedBox(height: 10),
          for (final (i, l) in lines.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            FadeSlideIn(
              key: ObjectKey(l),
              child: _LineRow(
                line: l,
                locked: _locked,
                onTap: () => _editLine(i),
                onRemove: () => setState(() => lines.removeAt(i)),
              ),
            ),
          ],
        ],
        if (!_locked && plots.isNotEmpty && lines.length < 30) ...[
          const SizedBox(height: 14),
          _BigButton(
            icon: Symbols.add_rounded,
            label: lines.isEmpty
                ? 'Ajouter ma première culture'
                : 'Ajouter une autre culture',
            onTap: () => _editLine(),
          ),
        ],
      ],
    );
  }

  // ── Étape 3 : vérifier et enregistrer
  Widget _reviewStep(Campaign? selected) {
    final total = lines.fold<double>(0, (t, l) => t + l.areaHa);
    return ListView(
      physics: const BouncingScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
      children: [
        _Summary(
          campaign: selected?.name ?? campaign ?? '',
          count: lines.length,
          ha: total,
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: Text('Mes cultures',
                      style: jakarta(16, weight: FontWeight.w800)),
                ),
                if (!_locked) PillLink(label: 'Modifier', onTap: () => _go(1)),
              ]),
              const SizedBox(height: 6),
              for (final (i, l) in lines.indexed) ...[
                if (i > 0) const Divider(color: AppColors.divider, height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(children: [
                    const Sym(Symbols.potted_plant_rounded,
                        size: 20, color: AppColors.forest),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_cap(l.crop),
                              style: jakarta(14.5, weight: FontWeight.w700)),
                          Text(_cap(l.plotTitle),
                              style: jakarta(12, color: AppColors.muted)),
                        ],
                      ),
                    ),
                    Text(
                        [
                          '${_ha(l.areaHa)} ha',
                          if (l.sowingDate.isNotEmpty)
                            _day(l.sowingDate)
                          else if (l.sowingMonth.isNotEmpty)
                            _month(l.sowingMonth),
                          if (l.expectedKg != null)
                            '${fcfa(l.expectedKg!, unit: false)} kg prévus',
                        ].join(', '),
                        style: jakarta(13, color: AppColors.inkSoft)),
                  ]),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Un mot pour la coopérative ?',
                  style: jakarta(16, weight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text('Facultatif, Un besoin de semences, d\'engrais, d\'eau…',
                  style: jakarta(12.5, color: AppColors.muted)),
              TextField(
                controller: notes,
                enabled: !_locked,
                minLines: 2,
                maxLines: 4,
                maxLength: 2000,
                textCapitalization: TextCapitalization.sentences,
                style:
                    jakarta(15, weight: FontWeight.w600, color: AppColors.ink),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  counterText: '',
                  hintText: 'Écrivez ici',
                  hintStyle: jakarta(14.5, color: AppColors.faint),
                ),
              ),
            ],
          ),
        ),
        if (selected != null) ...[
          const SizedBox(height: 14),
          _Outcome(
            text: selected.personal
                ? 'Après l\'enregistrement, votre plan est validé tout de suite.'
                : 'Après l\'enregistrement, la coopérative relit votre plan puis le valide.',
          ),
        ],
      ],
    );
  }
}

// ───────────────────────────── blocs

const _monthsShort = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', //
  'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
];

/// Première lettre en majuscule (« mars 2026 » → « Mars 2026 »).
String _cap(String s) {
  final t = s.trimLeft();
  return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
}

/// Mois de semis lisible, avec majuscule.
String _month(String ym) => _cap(monthLabel(ym));

String _day(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${d.day} ${_monthsShort[d.month - 1]} ${d.year}';
}

/// Barre d'avancement : 3 segments avec leur nom (Saison, Cultures, Vérifier).
class _Progress extends StatelessWidget {
  const _Progress({required this.step, required this.onTap});
  final int step;
  final ValueChanged<int> onTap;

  static const _labels = ['Saison', 'Cultures', 'Vérifier'];

  @override
  Widget build(BuildContext context) => Row(children: [
        for (final (i, label) in _labels.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: GestureDetector(
              onTap: () => onTap(i),
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: Motion.medium,
                    height: 5,
                    decoration: BoxDecoration(
                      color: i <= step ? AppColors.lime : AppColors.white(.18),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(children: [
                    if (i < step) ...[
                      const Sym(Symbols.check_rounded,
                          size: 14, color: AppColors.lime),
                      const SizedBox(width: 3),
                    ],
                    Text(label,
                        style: jakarta(12,
                            weight:
                                i == step ? FontWeight.w800 : FontWeight.w600,
                            color: i == step
                                ? Colors.white
                                : AppColors.white(i < step ? .8 : .45))),
                  ]),
                ],
              ),
            ),
          ),
        ],
      ]);
}

/// Encadré d'explication (ampoule) en tête d'étape.
class _Explain extends StatelessWidget {
  const _Explain({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title, text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.lime,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconTile(icon,
              size: 40,
              radius: 13,
              bg: AppColors.forest,
              fg: AppColors.lime,
              iconSize: 21,
              fill: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: jakarta(14.5,
                        weight: FontWeight.w800, color: AppColors.forest)),
                const SizedBox(height: 3),
                Text(text,
                    style: jakarta(13,
                        color: AppColors.forest.withValues(alpha: .85),
                        height: 1.45)),
              ],
            ),
          ),
        ]),
      );
}

/// Ce qui se passera pour le plan (validé, relu, bloqué).
class _Outcome extends StatelessWidget {
  const _Outcome({required this.text, this.warn = false});
  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: warn ? AppColors.amberIconBg : Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Sym(warn ? Symbols.lock_rounded : Symbols.info_rounded,
              size: 19, color: warn ? AppColors.amberInk : AppColors.forest),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: jakarta(13.5,
                    weight: FontWeight.w600,
                    color: warn ? AppColors.amberInk : AppColors.inkSoft,
                    height: 1.4)),
          ),
        ]),
      );
}

/// Une période à choisir, en carte (verte quand elle est choisie).
class _SeasonCard extends StatelessWidget {
  const _SeasonCard(
      {required this.c,
      required this.on,
      required this.plan,
      required this.onTap});
  final Campaign c;
  final bool on;
  final Plan? plan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = on ? Colors.white : AppColors.ink;
    final soft = on ? AppColors.white(.7) : AppColors.muted;
    return Pressable(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: Motion.medium,
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: on ? AppColors.forest : Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
              color: on ? AppColors.forest : AppColors.divider, width: 1.4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              _Tag(
                  c.running ? 'En cours' : 'À venir',
                  c.running ? AppColors.lime : AppColors.sand,
                  AppColors.forest),
              const SizedBox(width: 6),
              _Tag(
                  c.personal ? 'Ma période' : 'Coopérative',
                  on ? AppColors.white(.14) : AppColors.sage,
                  on ? Colors.white : AppColors.forest),
              const Spacer(),
              AnimatedContainer(
                duration: Motion.fast,
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: on ? AppColors.lime : Colors.transparent,
                  shape: BoxShape.circle,
                  border: on
                      ? null
                      : Border.all(color: AppColors.divider, width: 2),
                ),
                child: on
                    ? const Sym(Symbols.check_rounded,
                        size: 18, color: AppColors.forest)
                    : null,
              ),
            ]),
            const SizedBox(height: 16),
            Text(_cap(c.name),
                style: jakarta(19,
                    weight: FontWeight.w800,
                    color: fg,
                    tracking: -.02,
                    height: 1.2)),
            const SizedBox(height: 8),
            Row(children: [
              Sym(Symbols.calendar_month_rounded, size: 16, color: soft),
              const SizedBox(width: 6),
              Expanded(
                child: Text('Du ${_day(c.startDate)} au ${_day(c.endDate)}',
                    style: jakarta(12.5, weight: FontWeight.w600, color: soft)),
              ),
            ]),
            const Spacer(),
            const SizedBox(height: 12),
            Row(children: [
              Sym(
                  plan == null
                      ? Symbols.edit_note_rounded
                      : Symbols.task_alt_rounded,
                  size: 16,
                  color: on ? AppColors.lime : AppColors.forest),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                    plan == null
                        ? 'Pas encore de plan'
                        : 'Plan déjà fait : ${plan!.lines.length} culture${plan!.lines.length > 1 ? 's' : ''}',
                    style: jakarta(12.5,
                        weight: FontWeight.w700,
                        color: on ? AppColors.lime : AppColors.forest)),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.bg, this.fg);
  final String text;
  final Color bg, fg;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Text(text,
            style: jakarta(11.5, weight: FontWeight.w700, color: fg)),
      );
}

/// En tête de l'étape 2 : mes parcelles, ou comment en enregistrer une.
class _PlotsBanner extends StatelessWidget {
  const _PlotsBanner({required this.plots, required this.onSurvey});
  final List<_PlotOpt> plots;
  final VoidCallback onSurvey;

  @override
  Widget build(BuildContext context) {
    if (plots.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.amberIconBg,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Sym(Symbols.pentagon_rounded,
                  size: 22, color: AppColors.amberInk),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Il vous faut d\'abord une parcelle',
                        style: jakarta(15,
                            weight: FontWeight.w800,
                            color: AppColors.amberInk)),
                    const SizedBox(height: 3),
                    Text(
                        'Chaque culture se fait sur une de vos parcelles. Faites le tour de votre champ avec le téléphone : sa surface est calculée toute seule.',
                        style: jakarta(13,
                            color: AppColors.amberInk, height: 1.4)),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 14),
            _BigButton(
              icon: Symbols.my_location_rounded,
              label: 'Relever ma parcelle',
              onTap: onSurvey,
            ),
          ],
        ),
      );
    }
    final ha = plots.fold<double>(0, (t, p) => t + p.ha);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(children: [
        const IconTile(Symbols.pentagon_rounded,
            size: 38, radius: 12, bg: AppColors.sage, iconSize: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  '${plots.length} parcelle${plots.length > 1 ? 's' : ''} enregistrée${plots.length > 1 ? 's' : ''}',
                  style: jakarta(14, weight: FontWeight.w800)),
              Text(
                  ha > 0
                      ? 'Surface connue : ${_ha(ha)} ha'
                      : 'Vos cultures se placent dessus',
                  style: jakarta(12, color: AppColors.muted)),
            ],
          ),
        ),
        PillLink(label: 'Relever', onTap: onSurvey),
      ]),
    );
  }
}

/// Exemple affiché tant qu'aucune culture n'est ajoutée.
class _Example extends StatelessWidget {
  const _Example();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('EXEMPLE',
                style: mono(10.5,
                    weight: FontWeight.w700, color: AppColors.muted)),
            const SizedBox(height: 8),
            Opacity(
              opacity: .6,
              child: Row(children: [
                const IconTile(Symbols.potted_plant_rounded,
                    size: 40, radius: 13, bg: AppColors.sage, iconSize: 21),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Oignon',
                          style: jakarta(15, weight: FontWeight.w800)),
                      Text('½ hectare, Semé en novembre',
                          style: jakarta(12.5, color: AppColors.muted)),
                    ],
                  ),
                ),
              ]),
            ),
          ],
        ),
      );
}

class _LineRow extends StatelessWidget {
  const _LineRow(
      {required this.line,
      required this.locked,
      required this.onTap,
      required this.onRemove});
  final _Line line;
  final bool locked;
  final VoidCallback onTap, onRemove;

  @override
  Widget build(BuildContext context) {
    final l = line;
    return Pressable(
      onTap: locked ? () {} : onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        decoration: BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(children: [
          const IconTile(Symbols.potted_plant_rounded,
              size: 42,
              radius: 14,
              bg: AppColors.lime,
              fg: AppColors.forest,
              iconSize: 22,
              fill: true),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_cap(l.crop),
                    style: jakarta(15.5, weight: FontWeight.w800)),
                Text(
                    [
                      if (l.plotTitle.isNotEmpty) _cap(l.plotTitle),
                      '${_ha(l.areaHa)} ha',
                      l.sowingLabel,
                    ].join(uiSep),
                    style: jakarta(12.5, color: AppColors.inkSoft)),
                if (l.plotKey.isEmpty)
                  Text('Parcelle à choisir : touchez pour corriger',
                      style: jakarta(12,
                          weight: FontWeight.w700, color: AppColors.amberInk)),
                if (l.expectedKg != null || l.inputs.isNotEmpty)
                  Text(
                      [
                        if (l.expectedKg != null)
                          'Récolte visée : ${fcfa(l.expectedKg!, unit: false)} kg',
                        if (l.inputs.isNotEmpty)
                          'Intrants : ${l.inputs.length}',
                      ].join(uiSep),
                      style: jakarta(12, color: AppColors.muted)),
              ],
            ),
          ),
          if (!locked)
            IconButton(
              onPressed: onRemove,
              tooltip: 'Retirer',
              icon: const Sym(Symbols.delete_rounded,
                  size: 20, color: AppColors.faint),
            ),
        ]),
      ),
    );
  }
}

/// Gros bouton secondaire vert foncé (ajouter une culture, créer…).
class _BigButton extends StatelessWidget {
  const _BigButton(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.light = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Variante blanche bordée (action secondaire).
  final bool light;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          height: 54,
          decoration: BoxDecoration(
            color: light ? Colors.white : AppColors.forest,
            borderRadius: BorderRadius.circular(18),
            border:
                light ? Border.all(color: AppColors.forest, width: 1.5) : null,
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Sym(icon,
                size: 22, color: light ? AppColors.forest : AppColors.lime),
            const SizedBox(width: 8),
            Text(label,
                style: jakarta(15,
                    weight: FontWeight.w800,
                    color: light ? AppColors.forest : Colors.white)),
          ]),
        ),
      );
}

/// Récapitulatif avant d'enregistrer.
class _Summary extends StatelessWidget {
  const _Summary(
      {required this.campaign, required this.count, required this.ha});
  final String campaign;
  final int count;
  final double ha;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.forest,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('VOTRE PLAN',
                style: mono(10.5,
                    weight: FontWeight.w700, color: AppColors.white(.6))),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('$count', style: display(34, color: AppColors.lime)),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text('Culture${count > 1 ? 's' : ''}',
                    style: jakarta(14,
                        weight: FontWeight.w700, color: Colors.white)),
              ),
              const SizedBox(width: 18),
              Text(_ha(ha), style: display(34, color: AppColors.lime)),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text('Hectare${ha > 1 ? 's' : ''}',
                    style: jakarta(14,
                        weight: FontWeight.w700, color: Colors.white)),
              ),
            ]),
            const SizedBox(height: 4),
            Text('Pour « ${_cap(campaign)} »',
                style: jakarta(13, color: AppColors.white(.7))),
          ],
        ),
      );
}

// ───────────────────────────── feuille « culture »

/// Petite question numérotée dans la feuille d'une culture.
class _Question extends StatelessWidget {
  const _Question(this.n, this.title, {this.help, this.optional = false});
  final int n;
  final String title;
  final String? help;
  final bool optional;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                    color: AppColors.forest, shape: BoxShape.circle),
                child: Text('$n',
                    style: jakarta(12.5,
                        weight: FontWeight.w800, color: AppColors.lime)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child:
                    Text(title, style: jakarta(16.5, weight: FontWeight.w800)),
              ),
              if (optional)
                Text('Facultatif',
                    style: jakarta(12,
                        weight: FontWeight.w700, color: AppColors.muted)),
            ]),
            if (help != null) ...[
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 34),
                child: Text(help!,
                    style: jakarta(12.5, color: AppColors.muted, height: 1.4)),
              ),
            ],
          ],
        ),
      );
}

/// Une parcelle à choisir dans la feuille d'une culture.
class _PlotChoice extends StatelessWidget {
  const _PlotChoice(
      {required this.plot,
      required this.free,
      required this.on,
      required this.onTap});
  final _PlotOpt plot;
  final double? free;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final full = free != null && free! <= 0;
    return Pressable(
      onTap: full ? () {} : onTap,
      child: AnimatedOpacity(
        duration: Motion.fast,
        opacity: full ? .5 : 1,
        child: AnimatedContainer(
          duration: Motion.fast,
          padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
          decoration: BoxDecoration(
            color: on ? AppColors.forest : Colors.white,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(children: [
            Sym(
                on
                    ? Symbols.radio_button_checked_rounded
                    : Symbols.radio_button_unchecked_rounded,
                size: 22,
                fill: on,
                color: on ? AppColors.lime : AppColors.faint),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_cap(plot.title),
                      style: jakarta(14.5,
                          weight: FontWeight.w800,
                          color: on ? Colors.white : AppColors.ink)),
                  Text(
                      [
                        if (plot.ha > 0) '${_ha(plot.ha)} ha',
                        plot.phone
                            ? 'Relevée sur ce téléphone'
                            : 'Enregistrée à la coopérative',
                      ].join(uiSep),
                      style: jakarta(12,
                          color: on ? AppColors.white(.7) : AppColors.muted)),
                ],
              ),
            ),
            if (free != null)
              Text(full ? 'Déjà prise' : 'Libre ${_ha(free!)} ha',
                  style: jakarta(12,
                      weight: FontWeight.w800,
                      color: on
                          ? AppColors.lime
                          : full
                              ? AppColors.redInk
                              : AppColors.forest)),
          ]),
        ),
      ),
    );
  }
}

class _LineSheet extends StatefulWidget {
  const _LineSheet(
      {this.line,
      this.initialPlotKey,
      required this.plots,
      required this.used,
      required this.onSurvey});
  final _Line? line;
  final String? initialPlotKey;
  final List<_PlotOpt> plots;

  /// Surface déjà prise sur chaque parcelle par les autres cultures du plan.
  final Map<String, double> used;
  final VoidCallback onSurvey;

  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  late String crop = widget.line?.crop ?? '';
  late final other =
      TextEditingController(text: commonCrops.contains(crop) ? '' : crop);
  late final area = TextEditingController(
      text: widget.line == null ? '' : _ha(widget.line!.areaHa));
  late String plotKey = widget.line?.plotKey.isNotEmpty == true
      ? widget.line!.plotKey
      : ((widget.initialPlotKey ?? '').isNotEmpty
          ? widget.initialPlotKey!
          : (widget.plots.length == 1 ? widget.plots.first.key : ''));

  /// Toute la surface libre de la parcelle (sinon « une partie »).
  late bool whole = widget.line == null ||
      (_free != null && (widget.line!.areaHa - _free!).abs() < .0001);
  late final kg =
      TextEditingController(text: widget.line?.expectedKg?.toString() ?? '');
  late String month = widget.line?.sowingMonth ?? '';
  late String day = widget.line?.sowingDate ?? '';

  /// Jour précis dans le mois choisi (calendrier limité à ce mois).
  Future<void> _pickDay() async {
    if (month.isEmpty) return;
    final y = int.parse(month.substring(0, 4)),
        m = int.parse(month.substring(5, 7));
    final first = DateTime(y, m, 1), last = DateTime(y, m + 1, 0);
    final cur = DateTime.tryParse(day);
    final picked = await showDatePicker(
      context: context,
      initialDate: cur != null && !cur.isBefore(first) && !cur.isAfter(last)
          ? cur
          : first,
      firstDate: first,
      lastDate: last,
      helpText: 'Jour de semis',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
                primary: AppColors.forest,
                onPrimary: Colors.white,
              ),
        ),
        child: child!,
      ),
    );
    if (picked != null) setState(() => day = isoDay(picked));
  }

  late final inputs = [
    for (final i in widget.line?.inputs ?? const <_Input>[])
      _Input(i.name, i.quantity, i.unit)
  ];
  late bool showInputs = inputs.isNotEmpty;
  String? error;

  _PlotOpt? get _plot => widget.plots.firstWhereOrNull((p) => p.key == plotKey);

  /// Surface encore libre sur une parcelle (null si sa surface est inconnue).
  double? _freeOf(_PlotOpt p) =>
      p.ha <= 0 ? null : math.max(0, p.ha - (widget.used[p.key] ?? 0));
  double? get _free => _plot == null ? null : _freeOf(_plot!);

  double? get _area => whole && _free != null
      ? _free
      : double.tryParse(area.text.trim().replaceAll(',', '.'));

  /// 12 mois à partir du mois dernier (AAAA-MM).
  List<String> get _months {
    final now = DateTime.now();
    return [
      for (var i = -1; i < 11; i++)
        isoDay(DateTime(now.year, now.month + i, 1)).substring(0, 7)
    ];
  }

  @override
  void dispose() {
    other.dispose();
    area.dispose();
    kg.dispose();
    super.dispose();
  }

  void _ok() {
    final name = (commonCrops.contains(crop) ? crop : other.text).trim();
    final ha = _area;
    final target = kg.text.trim().isEmpty ? null : int.tryParse(kg.text.trim());
    String? e;
    if (name.isEmpty) {
      e = 'Question 1 : choisissez la culture, ou écrivez-la avec « Autre ».';
    } else if (name.length > 120) {
      e = 'Nom de culture trop long.';
    } else if (_plot == null) {
      e = 'Question 2 : choisissez la parcelle.';
    } else if (_free != null && _free! <= 0) {
      e = 'Cette parcelle est déjà entièrement prise par vos autres cultures. Choisissez-en une autre.';
    } else if (ha == null || ha <= 0) {
      e = 'Question 3 : indiquez la surface (ex. 0,5 ha).';
    } else if (_free != null && ha > _free! + .0001) {
      e = 'Il ne reste que ${_ha(_free!)} ha libres sur cette parcelle.';
    } else if (ha > 10000) {
      e = 'Surface trop grande (10 000 ha au plus).';
    } else if (month.isEmpty) {
      e = 'Question 4 : indiquez le mois de semis.';
    } else if (kg.text.trim().isNotEmpty && target == null) {
      e = 'Récolte visée : un nombre de kilos, sans virgule.';
    } else if (inputs
        .any((i) => i.name.trim().isEmpty || i.unit.trim().isEmpty)) {
      e = 'Chaque intrant a besoin d\'un nom et d\'une unité (ou retirez-le).';
    }
    if (e != null) {
      setState(() => error = e);
      return;
    }
    Get.back(
        result: _Line(
      crop: name,
      areaHa: ha!,
      sowingMonth: month,
      sowingDate: month.isEmpty || !day.startsWith(month) ? '' : day,
      expectedKg: target,
      inputs: inputs,
      extra: widget.line?.extra ?? const {},
      plotKey: _plot!.key,
      plotTitle: _plot!.title,
      plotId: _plot!.serverId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final custom = crop.isNotEmpty && !commonCrops.contains(crop);
    final ha = _area;
    final side = ha == null || ha <= 0 ? null : (math.sqrt(ha * 10000)).round();
    final plot = _plot;
    final free = _free;
    return SpaceSheet(children: [
      Text(widget.line == null ? 'Ajouter une culture' : 'Corriger la culture',
          style: display(24)),
      const SizedBox(height: 4),
      Text(
          'Renseignez la culture, la parcelle, la surface et la date de semis. La durée et la date de récolte se calculent à partir de la culture.',
          style: jakarta(13, color: AppColors.muted, height: 1.35)),
      const _Question(1, 'Quelle culture ?'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final c in commonCrops)
          FormChoice(
            label: c,
            on: c == crop,
            onTap: () => setState(() {
              crop = c;
              error = null;
            }),
          ),
        FormChoice(
          label: 'Autre…',
          icon: Symbols.edit_rounded,
          on: custom,
          onTap: () => setState(() {
            crop = other.text.trim().isEmpty ? ' ' : other.text;
            error = null;
          }),
        ),
      ]),
      if (custom) ...[
        const SizedBox(height: 10),
        FormInputBox(
          controller: other,
          label: 'Nom de la culture',
          hint: 'Ex. Fraise',
          caps: TextCapitalization.sentences,
          autofocus: true,
          onChanged: (v) => crop = v.trim().isEmpty ? ' ' : v,
        ),
      ],
      const _Question(2, 'Sur quelle parcelle ?',
          help: 'La culture se fait sur une de vos parcelles enregistrées.'),
      if (widget.plots.isEmpty)
        _BigButton(
          icon: Symbols.my_location_rounded,
          label: 'Relever ma parcelle',
          onTap: widget.onSurvey,
        )
      else ...[
        for (final p in widget.plots)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _PlotChoice(
              plot: p,
              free: _freeOf(p),
              on: p.key == plotKey,
              onTap: () => setState(() {
                plotKey = p.key;
                whole = _freeOf(p) != null;
                error = null;
              }),
            ),
          ),
        GestureDetector(
          onTap: widget.onSurvey,
          child: Padding(
            padding: const EdgeInsets.only(top: 2, left: 2),
            child: Text('+ Relever une autre parcelle',
                style: jakarta(13.5,
                    weight: FontWeight.w800, color: AppColors.forest)),
          ),
        ),
      ],
      if (plot != null) ...[
        _Question(3, 'Quelle surface de cette parcelle ?',
            help: free == null
                ? 'La surface de cette parcelle n\'est pas connue : indiquez la vôtre en hectares (1 ha = 100 m × 100 m).'
                : 'Libre sur « ${_cap(plot.title)} » : ${_ha(free)} ha.'),
        if (free != null)
          Row(children: [
            Expanded(
              child: FormChoice(
                label: 'Toute (${_ha(free)} ha)',
                on: whole,
                expand: true,
                onTap: () => setState(() {
                  whole = true;
                  error = null;
                }),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FormChoice(
                label: 'Une partie',
                icon: Symbols.edit_rounded,
                on: !whole,
                expand: true,
                onTap: () => setState(() => whole = false),
              ),
            ),
          ]),
        if (free == null || !whole) ...[
          const SizedBox(height: 10),
          FormInputBox(
            controller: area,
            label:
                free == null ? 'Surface' : 'Surface (${_ha(free)} ha au plus)',
            hint: '0,5',
            unit: 'ha',
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            error: free != null && ha != null && ha > free + .0001,
            onChanged: (_) => setState(() => error = null),
          ),
        ],
        if (side != null) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Text('Environ un carré de $side m de côté',
                style: jakarta(12.5,
                    weight: FontWeight.w700, color: AppColors.forest)),
          ),
        ],
      ],
      const _Question(4, 'Quand allez-vous semer ?',
          help:
              'Touchez le mois, puis le jour si vous le connaissez. La date de récolte se propose ensuite.'),
      SizedBox(
        height: 46,
        child: ListView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          physics: const BouncingScrollPhysics(),
          children: [
            for (final m in _months)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FormChoice(
                  label: _month(m),
                  on: month == m,
                  onTap: () => setState(() {
                    month = month == m ? '' : m;
                    if (!day.startsWith(month) || month.isEmpty) day = '';
                  }),
                ),
              ),
          ],
        ),
      ),
      if (month.isNotEmpty) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: FormChoice(
              label: day.isEmpty ? 'Préciser le jour' : 'Le ${_day(day)}',
              icon: Symbols.calendar_month_rounded,
              on: day.isNotEmpty,
              expand: true,
              onTap: _pickDay,
            ),
          ),
          if (day.isNotEmpty) ...[
            const SizedBox(width: 8),
            FormChoice(
              label: 'Juste le mois',
              on: false,
              onTap: () => setState(() => day = ''),
            ),
          ],
        ]),
      ],
      if (crop.trim().isNotEmpty && month.isNotEmpty) ...[
        const SizedBox(height: 12),
        Builder(builder: (_) {
          final name = (commonCrops.contains(crop) ? crop : other.text).trim();
          final sowing = DateTime.tryParse(day) ??
              DateTime.tryParse('$month-01') ??
              DateTime.now();
          final months = harvestMonthsForCrop(name);
          final harvest = estimateHarvestDate(sowing, name);
          if (months == null || harvest == null) {
            return Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.sage,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text('prod.harvest.unknownDuration'.tr,
                  style: jakarta(13, color: AppColors.inkSoft, height: 1.35)),
            );
          }
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.sage,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Durée de production : $months mois',
                    style: jakarta(13, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                    day.isEmpty
                        ? 'Récolte proposée vers le ${harvest.day}/${harvest.month}/${harvest.year} (à partir du mois de semis).'
                        : 'Récolte proposée le ${harvest.day}/${harvest.month}/${harvest.year}.',
                    style: jakarta(13, color: AppColors.inkSoft, height: 1.35)),
              ],
            ),
          );
        }),
      ],
      const _Question(5, 'Combien pensez-vous récolter ?',
          optional: true, help: 'Une estimation en kilos suffit.'),
      FormInputBox(
        controller: kg,
        label: 'Récolte visée',
        hint: '0',
        unit: 'kg',
        keyboard: TextInputType.number,
        formatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(9),
        ],
      ),
      const SizedBox(height: 14),
      if (!showInputs)
        GestureDetector(
          onTap: () => setState(() {
            showInputs = true;
            if (inputs.isEmpty) inputs.add(_Input('', 0, 'kg'));
          }),
          child: Row(children: [
            const Sym(Symbols.add_circle_rounded,
                size: 20, color: AppColors.forest),
            const SizedBox(width: 6),
            Text('Ajouter les engrais ou semences prévus',
                style: jakarta(14,
                    weight: FontWeight.w800, color: AppColors.forest)),
          ]),
        )
      else ...[
        const _Question(6, 'Engrais, semences, produits ?',
            optional: true,
            help: 'Le nom, la quantité et l\'unité (kg, sac, litre…).'),
        for (final (i, inp) in inputs.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _InputRow(
              key: ObjectKey(inp),
              input: inp,
              onRemove: () => setState(() {
                inputs.removeAt(i);
                if (inputs.isEmpty) showInputs = false;
              }),
            ),
          ),
        if (inputs.length < 20)
          GestureDetector(
            onTap: () => setState(() => inputs.add(_Input('', 0, 'kg'))),
            child: Text('+ Un autre',
                style: jakarta(14,
                    weight: FontWeight.w800, color: AppColors.forest)),
          ),
      ],
      if (error != null) ...[
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.redSoft,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(error!,
              style: jakarta(14,
                  weight: FontWeight.w700, color: AppColors.redInk)),
        ),
      ],
      const SizedBox(height: 22),
      SwipeCta.dark(
        label: widget.line == null
            ? 'Glissez pour ajouter au plan'
            : 'Glissez pour enregistrer',
        icon: Symbols.check_rounded,
        onConfirm: () async => _ok(),
      ),
    ]);
  }
}

class _InputRow extends StatefulWidget {
  const _InputRow({super.key, required this.input, required this.onRemove});
  final _Input input;
  final VoidCallback onRemove;

  @override
  State<_InputRow> createState() => _InputRowState();
}

class _InputRowState extends State<_InputRow> {
  late final name = TextEditingController(text: widget.input.name);
  late final qty = TextEditingController(
      text: widget.input.quantity == 0 ? '' : '${widget.input.quantity}');
  late final unit = TextEditingController(text: widget.input.unit);

  @override
  void dispose() {
    name.dispose();
    qty.dispose();
    unit.dispose();
    super.dispose();
  }

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: jakarta(13, color: AppColors.faint),
        border: InputBorder.none,
        isDense: true,
      );

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(children: [
          Expanded(
            flex: 5,
            child: TextField(
              controller: name,
              onChanged: (v) => widget.input.name = v,
              style: jakarta(14, weight: FontWeight.w700),
              decoration: _dec('Urée, NPK…'),
            ),
          ),
          Expanded(
            flex: 3,
            child: TextField(
              controller: qty,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              onChanged: (v) => widget.input.quantity =
                  num.tryParse(v.replaceAll(',', '.')) ?? 0,
              style: mono(14, weight: FontWeight.w700),
              decoration: _dec('Qté'),
            ),
          ),
          Expanded(
            flex: 2,
            child: TextField(
              controller: unit,
              onChanged: (v) => widget.input.unit = v,
              style: jakarta(13, weight: FontWeight.w700),
              decoration: _dec('kg'),
            ),
          ),
          IconButton(
            onPressed: widget.onRemove,
            icon: const Sym(Symbols.close_rounded,
                size: 18, color: AppColors.faint),
          ),
        ]),
      );
}
