import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../data/local/sealed_prefs.dart';
import '../../data/local/app_database.dart';
import '../../i18n/domain_labels.dart';
import '../../services/api_client.dart';
import '../../services/network_service.dart';
import '../../services/offline.dart';
import '../../services/outbox_service.dart';
import '../../services/producer_api_body.dart';
import '../../services/producer_me_service.dart';
import '../../services/session_service.dart';

export '../../i18n/domain_labels.dart';

/// Données de l'espace producteur, toutes lues sur l'API `/me/*`.
///
/// Le serveur déduit la fiche et la coopérative du compte : aucune route
/// n'accepte d'identifiant. Un compte pas encore relié à une fiche reçoit
/// `404 NOT_LINKED` partout ([notLinked]).

/// Formate un montant : 1250000 → « 1 250 000 F ».
String fcfa(num v, {bool unit = true}) {
  final neg = v < 0;
  final s = v.abs().round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
    b.write(s[i]);
  }
  return '${neg ? '−' : ''}$b${unit ? ' F' : ''}';
}

/// Montant court pour les compteurs : 850, 125 k, 1,25 M.
String fcfaShort(num v) {
  final a = v.abs();
  final sign = v < 0 ? '−' : '';
  if (a < 1000) return '$sign${a.round()}';
  if (a < 1000000) {
    final k = a / 1000;
    return '$sign${k >= 100 ? k.round() : k.toStringAsFixed(k % 1 == 0 ? 0 : 1).replaceAll('.', ',')} k';
  }
  final m = a / 1000000;
  return '$sign${m.toStringAsFixed(m >= 10 ? 1 : 2).replaceAll('.', ',')} M';
}

/// Compat : mois longs FR (formulaires qui tronquent encore). Préférer
/// [localizedMonthName] / [localizedMonthShort] pour l'affichage.
List<String> get monthsLong => [
      for (var i = 1; i <= 12; i++) localizedMonthName(i),
    ];

List<String> get weekDays => [
      'date.monShort'.tr,
      'date.tueShort'.tr,
      'date.wedShort'.tr,
      'date.thuShort'.tr,
      'date.friShort'.tr,
      'date.satShort'.tr,
      'date.sunShort'.tr,
    ];

/// « 2026-12-08 » → libellé localisé (Aujourd'hui / Hier / 8 déc.).
String dayLabel(String iso) => localizedDayLabel(iso);

/// « 2026-03 » → « mars 2026 » localisé.
String monthLabel(String? ym) => localizedMonthLabel(ym);

String isoDay(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

int _int(dynamic v) => v is num ? v.round() : int.tryParse('${v ?? ''}') ?? 0;
double _dbl(dynamic v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
String _str(dynamic v) => v == null ? '' : '$v'.trim();

/// Catégories exactes de l'API (`EXPENSE_CATEGORIES`).
const expenseCategories = [
  'intrants',
  "main-d'œuvre",
  'transport',
  'irrigation',
  'location de matériel',
  'foncier',
  'amortissement',
  'frais financiers',
  'autre',
];

/// Circuits de vente proposés ; l'API accepte aussi une saisie libre.
const saleChannels = ['local', 'bana-bana', 'coopérative', 'export', 'autre'];

// expenseCategoryLabel / saleChannelLabel / ficheFieldLabel / cropLabel :
// voir `domain_labels.dart` (exportés ci-dessus).

class Expense {
  Expense.fromJson(Map<String, dynamic> j)
      : id = _str(j['id']),
        crop = _str(j['crop']),
        campaign = _str(j['campaign']),
        category = _str(j['category']),
        label = _str(j['label']),
        amount = _int(j['amountFcfa']),
        date = _str(j['expenseDate']),
        mine = j['enteredByProducer'] == true,
        plotCode = _str(j['plotCode']);

  final String id, crop, campaign, category, label, date, plotCode;
  final int amount;

  /// Saisie par le producteur lui-même : lui seul peut l'annuler.
  final bool mine;
}

enum SaleState { pending, validated, refused }

class Sale {
  Sale.fromJson(Map<String, dynamic> j)
      : id = _str(j['id']),
        crop = _str(j['crop']),
        campaign = _str(j['campaign']),
        quantityKg = _dbl(j['quantityKg']),
        pricePerKg = _int(j['pricePerKgFcfa']),
        total = _int(j['totalFcfa']) > 0
            ? _int(j['totalFcfa'])
            : (_dbl(j['quantityKg']) * _int(j['pricePerKgFcfa'])).round(),
        paid = _int(j['paidFcfa']),
        payment = _str(j['paymentStatus']),
        buyer = _str(j['buyer']),
        channel = _str(j['channel']),
        date = _str(j['saleDate']),
        refusalReason = _str(j['refusalReason']),
        mine = j['enteredByProducer'] == true,
        state = switch (_str(j['validationStatus'])) {
          'à valider' => SaleState.pending,
          'refusée' => SaleState.refused,
          _ => SaleState.validated,
        };

  final String id, crop, campaign, payment, buyer, channel, date;
  final String refusalReason;
  final double quantityKg;
  final int pricePerKg, total, paid;
  final bool mine;
  final SaleState state;

  int get unpaid => (total - paid).clamp(0, total);
}

class Credit {
  Credit.fromJson(Map<String, dynamic> j)
      : id = _str(j['id']),
        purpose = _str(j['purpose'] ?? j['label'] ?? j['product']),
        amount = _int(j['amountFcfa'] ?? j['amount']),
        ratePct = _dbl(j['ratePct'] ?? j['interestRate'] ?? j['taux']),
        rateProvided = j['rateProvided'] == true ||
            j.containsKey('ratePct') ||
            j.containsKey('interestRate') ||
            j.containsKey('taux'),
        interestFcfa = j.containsKey('interestFcfa')
            ? _int(j['interestFcfa'])
            : (j.containsKey('interestsFcfa')
                ? _int(j['interestsFcfa'])
                : (j.containsKey('interest') ? _int(j['interest']) : null)),
        dueProvided = j['dueProvided'] == true || j.containsKey('totalDueFcfa'),
        totalDue = _int(j['totalDueFcfa'] ?? j['amountFcfa'] ?? j['amount']),
        repaid = _int(j['repaidFcfa'] ?? j['repaid']),
        grantedAt = _str(j['grantedAt']),
        nextDueAt = _str(j['nextDueAt']),
        status = _str(j['status']),
        schedule = [
          for (final e in (j['schedule'] as List? ?? const []))
            if (e is Map)
              (
                _str(e['dueDate'] ?? e['date']),
                _int(e['amountFcfa'] ?? e['amount'])
              ),
        ];

  final String id, purpose, grantedAt, nextDueAt, status;
  final int amount, totalDue, repaid;
  final double ratePct;
  final bool rateProvided, dueProvided;
  final int? interestFcfa;
  final List<(String, int)> schedule;

  int get remaining => (totalDue - repaid).clamp(0, totalDue);
  double get progress => totalDue <= 0 ? 1 : (repaid / totalDue).clamp(0, 1);

  /// Vrai quand le montant est calculé à partir du seul taux.
  bool get interestsEstimated =>
      interestFcfa == null &&
      !(dueProvided && totalDue >= amount) &&
      rateProvided;

  /// Intérêts fournis par l'API, sinon déduits de total dû moins capital.
  int? get interests {
    if (interestFcfa != null) return interestFcfa;
    if (dueProvided && totalDue >= amount) return totalDue - amount;
    if (rateProvided) return (amount * ratePct / 100).round();
    return null;
  }
}

class PlanLine {
  PlanLine.fromJson(Map<String, dynamic> j)
      : raw = j,
        crop = _str(j['crop']),
        areaHa = _dbl(j['areaHa']),
        sowingMonth = _str(j['sowingMonth']),
        sowingDate = _str(j['sowingDate']),
        expectedKg = _dbl(j['expectedKg']),
        plotCode = _str(j['plotCode']);

  final String crop, sowingMonth, plotCode;

  /// Jour de semis (AAAA-MM-JJ), vide si seul le mois est connu.
  final String sowingDate;
  final double areaHa, expectedKg;

  /// Ligne brute de l'API (garde `plotId`, `inputs`… pour la renvoyer telle quelle).
  final Map<String, dynamic> raw;
}

class Plan {
  Plan.fromJson(Map<String, dynamic> j)
      : id = _str(j['id']),
        campaign = _str(j['campaign']),
        campaignId = _str(j['campaignId']),
        status = _str(j['status']),
        notes = _str(j['notes']),
        personal = _str(j['campaignScope']) == 'personnelle',
        needsPeriod = j['needsPeriod'] == true,
        lines = [
          for (final e in (j['lines'] as List? ?? const []))
            if (e is Map) PlanLine.fromJson(Map<String, dynamic>.from(e)),
        ];

  final String id, campaign, status, notes;

  /// Campagne par identifiant (résiste aux renommages), vide sur les anciens plans.
  final String campaignId;
  final bool personal;

  /// Période refusée : le plan reste local jusqu'à un rattachement.
  final bool needsPeriod;
  final List<PlanLine> lines;

  /// Ce plan appartient-il à cette campagne ? (id d'abord, sinon le nom)
  /// Un id local encore en mémoire est rapproché de l'id serveur connu.
  bool isFor(Campaign c) {
    if (campaignId.isNotEmpty) {
      if (campaignId == c.id) return true;
      if (Get.isRegistered<SessionService>()) {
        final mapped = Get.find<SessionService>().remoteIdOf(campaignId);
        if (mapped != null && mapped == c.id) return true;
        final campaignMapped = Get.find<SessionService>().remoteIdOf(c.id);
        if (campaignMapped != null && campaignMapped == campaignId) {
          return true;
        }
      }
      return false;
    }
    return campaign == c.name;
  }

  double get areaHa => lines.fold(0, (s, l) => s + l.areaHa);
}

String normalizeCampaignStatus(String raw) {
  final s = raw.trim().toLowerCase();
  if (s == 'en cours' || s == 'en_cours' || s == 'active' || s == 'running') {
    return 'en cours';
  }
  if (s == 'clôturée' ||
      s == 'cloturee' ||
      s == 'closed' ||
      s == 'terminée' ||
      s == 'terminee') {
    return 'clôturée';
  }
  if (s == 'planifiée' || s == 'planifiee' || s == 'planned' || s == 'draft') {
    return 'planifiée';
  }
  return raw.trim();
}

bool campaignIsPersonal(Map<String, dynamic> j) {
  final kind = _str(j['kind']).toLowerCase();
  if (kind == 'personnelle' || kind == 'personal') return true;
  if (_str(j['campaignScope']).toLowerCase() == 'personnelle') return true;
  if (_str(j['producerId']).isNotEmpty) return true;
  return false;
}

class Campaign {
  Campaign.fromJson(Map<String, dynamic> j)
      : id = _str(j['id']),
        name = _str(j['name']),
        startDate = _str(j['startDate']),
        endDate = _str(j['endDate']),
        status = normalizeCampaignStatus(_str(j['status'])),
        personal = campaignIsPersonal(j);

  final String id, name, startDate, endDate, status;
  final bool personal;

  bool get running => status == 'en cours';
}

/// Charge refusée au retour du réseau : montant, culture, raison, saisie à renvoyer.
class ExpenseRefusalNotice {
  const ExpenseRefusalNotice({
    required this.amount,
    required this.crop,
    required this.reason,
    required this.body,
  });

  factory ExpenseRefusalNotice.fromJson(Map<String, dynamic> j) =>
      ExpenseRefusalNotice(
        amount: _int(j['amount']),
        crop: _str(j['crop']),
        reason: _str(j['reason']),
        body: j['body'] is Map
            ? Map<String, dynamic>.from(j['body'] as Map)
            : <String, dynamic>{},
      );

  final int amount;
  final String crop;
  final String reason;
  final Map<String, dynamic> body;

  Map<String, dynamic> toJson() => {
        'amount': amount,
        'crop': crop,
        'reason': reason,
        'body': body,
      };
}

/// Vente refusée à l'envoi : quantité, culture, raison, saisie à corriger.
class SaleRefusalNotice {
  const SaleRefusalNotice({
    required this.amount,
    required this.crop,
    required this.reason,
    required this.body,
  });

  factory SaleRefusalNotice.fromJson(Map<String, dynamic> j) =>
      SaleRefusalNotice(
        amount: _int(j['amount']),
        crop: _str(j['crop']),
        reason: _str(j['reason']),
        body: j['body'] is Map
            ? Map<String, dynamic>.from(j['body'] as Map)
            : <String, dynamic>{},
      );

  final int amount;
  final String crop;
  final String reason;
  final Map<String, dynamic> body;

  Map<String, dynamic> toJson() => {
        'amount': amount,
        'crop': crop,
        'reason': reason,
        'body': body,
      };
}

/// Contrôleur de l'espace producteur (partagé par les onglets et les formulaires).
class ProducerSpace extends GetxController {
  ProducerMeService get _api => Get.find<ProducerMeService>();

  final loading = false.obs;
  final notLinked = false.obs;

  /// État du dernier dossier d'adhésion quand le compte n'est pas relié à une
  /// fiche : null = inconnu, '' = aucun dossier, sinon `brouillon`, `soumis`…
  final dossierStatus = RxnString();
  final error = RxnString();

  final producerName = ''.obs;

  /// Fiche producteur liée (`/me/summary`), vide tant qu'elle n'est pas connue.
  final producerId = ''.obs;

  /// Ma fiche (`GET /me/producer`) et ses champs obligatoires manquants
  /// (`cni`, `phone`, `age`, `village`, `orgId`, `firstName`, `lastName`).
  final fiche = <String, dynamic>{}.obs;
  final ficheMissing = <String>[].obs;

  /// Mes parcelles côté serveur (résumé).
  final plotsCount = 0.obs;
  final plotsAreaHa = 0.0.obs;
  final expensesTotal = 0.obs;
  final salesTotal = 0.obs;
  final salesPaid = 0.obs;
  final salesPending = 0.obs;
  final salesRefused = 0.obs;
  final creditsBalance = 0.obs;

  final expenses = <Expense>[].obs;
  final sales = <Sale>[].obs;
  final credits = <Credit>[].obs;
  final plans = <Plan>[].obs;
  final campaigns = <Campaign>[].obs;

  final loadedOnce = false.obs;

  /// Une lecture serveur ou un snapshot local a déjà fourni les listes,
  /// même si elles sont vides. Une liste vide n’est alors pas « jamais lue ».
  bool get hasReadableData => lastLoad.value != null || fromCache.value;

  /// Empêche une seconde création de campagne tant que la première n’est pas finie.
  var _campaignWrite = false;

  /// Dernier refus métier d'une charge, pour l'afficher au producteur.
  final lastExpenseRefusal = RxnString();

  /// Détail du dernier refus (montant, culture, raison, saisie).
  final lastExpenseRefusalNotice = Rxn<ExpenseRefusalNotice>();

  /// Détail du dernier refus de vente.
  final lastSaleRefusalNotice = Rxn<SaleRefusalNotice>();

  /// Plan gardé après refus de période : proposer rattachement ou nouveau nom.
  final planNeedsPeriodNotice = RxnString();

  /// Plans encore sans période, y compris après un redémarrage.
  List<Plan> get heldPlans => [
        for (final p in plans)
          if (p.needsPeriod) p
      ];

  /// Recalcule le bandeau à partir des plans `needsPeriod`.
  void syncHeldPlanNotice() {
    final held = heldPlans;
    planNeedsPeriodNotice.value = held.isEmpty ? null : held.first.id;
  }

  void clearExpenseRefusal() {
    lastExpenseRefusal.value = null;
    lastExpenseRefusalNotice.value = null;
  }

  void clearSaleRefusal() {
    lastSaleRefusalNotice.value = null;
  }

  /// Heure du dernier chargement réussi depuis l'API.
  final lastLoad = Rxn<DateTime>();

  /// True si les données affichées viennent du cache local (hors ligne).
  final fromCache = false.obs;

  /// Vide l'affichage avant d'ouvrir un autre compte producteur.
  void resetAccountView() {
    producerName.value = '';
    producerId.value = '';
    fiche.clear();
    ficheMissing.clear();
    expenses.clear();
    sales.clear();
    credits.clear();
    plans.clear();
    campaigns.clear();
    expensesTotal.value = 0;
    salesTotal.value = 0;
    salesPaid.value = 0;
    salesPending.value = 0;
    salesRefused.value = 0;
    creditsBalance.value = 0;
    plotsCount.value = 0;
    plotsAreaHa.value = 0;
    dossierStatus.value = null;
    notLinked.value = false;
    error.value = null;
    fromCache.value = false;
    lastLoad.value = null;
    loadedOnce.value = false;
    lastExpenseRefusal.value = null;
    lastExpenseRefusalNotice.value = null;
    planNeedsPeriodNotice.value = null;
  }

  static const _kSnapBase = 'producer_space_snapshot_v1';

  String get _kSnap {
    if (!Get.isRegistered<SessionService>()) return _kSnapBase;
    return Get.find<SessionService>().producerScopedKey(_kSnapBase);
  }

  @override
  void onReady() {
    super.onReady();
    load();
  }

  /// Bénéfice encaissé : ventes validées encaissées − charges.
  int get cashBalance => salesPaid.value - expensesTotal.value;

  /// Cultures connues (plans, charges, ventes), pour les sélecteurs.
  List<String> get knownCrops {
    final set = <String>{};
    for (final p in plans) {
      for (final l in p.lines) {
        if (l.crop.isNotEmpty) set.add(l.crop);
      }
    }
    for (final e in expenses) {
      if (e.crop.isNotEmpty) set.add(e.crop);
    }
    for (final s in sales) {
      if (s.crop.isNotEmpty) set.add(s.crop);
    }
    return set.toList()..sort();
  }

  /// Campagne en cours (officielle d'abord), sinon la plus récente.
  Campaign? get currentCampaign {
    final running = campaigns.where((c) => c.running).toList()
      ..sort((a, b) => (a.personal ? 1 : 0) - (b.personal ? 1 : 0));
    if (running.isNotEmpty) return running.first;
    return campaigns.isEmpty ? null : campaigns.first;
  }

  Future<void> load() async {
    if (loading.value) return;
    loading.value = true;
    error.value = null;
    final offline = Get.isRegistered<NetworkService>() &&
        !Get.find<NetworkService>().online.value;
    if (offline) {
      final ok = await _restoreSnapshot();
      fromCache.value = ok;
      if (!ok) {
        error.value = 'prod.home.offlineEmpty'.tr;
      } else {
        await _dropSentLocalMoney();
        _recomputeMoneyFromLocal();
        _dedupeCampaigns();
        syncHeldPlanNotice();
      }
      await prefetchMyPlots();
      loading.value = false;
      loadedOnce.value = true;
      return;
    }
    try {
      if (expenses.isEmpty && sales.isEmpty && campaigns.isEmpty) {
        await _restoreSnapshot();
      }
      final pendingLocal = await _pendingLocalIds();
      final keepExp = [
        for (final e in expenses)
          if (e.id.startsWith('local:') || pendingLocal.contains(e.id)) e
      ];
      final keepSales = [
        for (final s in sales)
          if (s.id.startsWith('local:') || pendingLocal.contains(s.id)) s
      ];
      final keepPlans = [
        for (final p in plans)
          if (p.needsPeriod ||
              pendingLocal.contains(p.id) ||
              pendingLocal.contains('me-plan:${p.id}'))
            p
      ];
      final keepCamps = [
        for (final c in campaigns)
          if (c.id.startsWith('local:') ||
              pendingLocal.contains(c.id) ||
              pendingLocal.contains('me-campaign-status:${c.id}'))
            c
      ];
      final s = await _api.summary();
      notLinked.value = false;
      _applySummary(s);
      final expensesRaw = await _api.expenses();
      final salesRaw = await _api.sales();
      final creditsRaw = await _api.credits();
      final plansRaw = await _api.plans();
      final campaignsRaw = await _api.campaigns();
      expenses.assignAll(expensesRaw.map(Expense.fromJson));
      sales.assignAll(salesRaw.map(Sale.fromJson));
      credits.assignAll(creditsRaw.map(Credit.fromJson));
      plans.assignAll(plansRaw.map(Plan.fromJson));
      campaigns.assignAll(campaignsRaw.map(Campaign.fromJson));
      expenses.removeWhere((e) => keepExp.any((k) => k.id == e.id));
      sales.removeWhere((s) => keepSales.any((k) => k.id == s.id));
      // Un plan local encore en file ne doit pas doubler celui déjà reçu,
      // ni perdre ses cultures si la coopérative a déjà un plan.
      final keepPlansUnique = <Plan>[];
      for (final p in keepPlans) {
        final i = plans.indexWhere((s) => _samePlanPeriod(p, s));
        if (i < 0) {
          keepPlansUnique.add(p);
          continue;
        }
        plans[i] = _planWithMergedLines(plans[i], p);
      }
      campaigns.removeWhere((c) => keepCamps.any((k) =>
          k.id == c.id ||
          (Get.isRegistered<SessionService>() &&
              Get.find<SessionService>().remoteIdOf(k.id) == c.id)));
      expenses.insertAll(0, keepExp);
      sales.insertAll(0, keepSales);
      plans.insertAll(0, keepPlansUnique);
      campaigns.insertAll(0, keepCamps);
      await _dropSentLocalMoney();
      _dedupeCampaigns();
      _dedupePlans();
      _recomputeMoneyFromLocal();
      syncHeldPlanNotice();
      await loadFiche();
      await prefetchMyPlots();
      lastLoad.value = DateTime.now();
      fromCache.value = false;
      if (Get.isRegistered<SessionService>()) {
        unawaited(Get.find<SessionService>().markOnlineSuccess());
      }
      await _persistSnapshotNow();
    } on ApiException catch (e) {
      if (e.code == 'NOT_LINKED' || e.status == 404) {
        notLinked.value = true;
        await _loadDossierStatus();
      } else if (e.code == 'NETWORK') {
        final ok = await _restoreSnapshot();
        fromCache.value = ok;
        error.value = ok ? null : 'prod.home.offlineEmpty'.tr;
      } else if (e.isRetryable) {
        final ok = await _restoreSnapshot();
        fromCache.value = ok;
        error.value =
            e.userMessage.trim().isEmpty ? 'Indisponible' : e.userMessage;
      } else {
        error.value = e.userMessage;
      }
      if (!kReleaseMode) debugPrint('[API] ${e.debugLine}');
      await prefetchMyPlots();
    } catch (e) {
      final ok = await _restoreSnapshot();
      fromCache.value = ok;
      error.value = ok ? null : 'Impossible de charger vos données.';
      debugPrint('[ERROR][ProducerSpace.load] $e');
      await prefetchMyPlots();
    } finally {
      loading.value = false;
      loadedOnce.value = true;
    }
  }

  Future<bool> _restoreSnapshot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = await prefs.getSealed(_kSnap);
      if (raw == null) return false;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final summary = m['summary'];
      if (summary is! Map) return false;
      notLinked.value = m['notLinked'] == true;
      dossierStatus.value = m['dossierStatus']?.toString();
      _applySummary(Map<String, dynamic>.from(summary));
      expenses.assignAll([
        for (final j in (m['expenses'] as List? ?? const []))
          if (j is Map) Expense.fromJson(Map<String, dynamic>.from(j))
      ]);
      sales.assignAll([
        for (final j in (m['sales'] as List? ?? const []))
          if (j is Map) Sale.fromJson(Map<String, dynamic>.from(j))
      ]);
      credits.assignAll([
        for (final j in (m['credits'] as List? ?? const []))
          if (j is Map) Credit.fromJson(Map<String, dynamic>.from(j))
      ]);
      plans.assignAll([
        for (final j in (m['plans'] as List? ?? const []))
          if (j is Map) Plan.fromJson(Map<String, dynamic>.from(j))
      ]);
      campaigns.assignAll([
        for (final j in (m['campaigns'] as List? ?? const []))
          if (j is Map) Campaign.fromJson(Map<String, dynamic>.from(j))
      ]);
      final f = m['fiche'];
      if (f is Map) {
        fiche.assignAll(Map<String, dynamic>.from(f));
      }
      ficheMissing.assignAll(
          [for (final x in (m['ficheMissing'] as List? ?? const [])) '$x']);
      lastLoad.value = DateTime.tryParse('${m['at'] ?? ''}');
      await _dropSentLocalMoney();
      _recomputeMoneyFromLocal();
      _dedupeCampaigns();
      _dedupePlans();
      final refusal = m['lastExpenseRefusal'];
      if (refusal is Map) {
        lastExpenseRefusalNotice.value =
            ExpenseRefusalNotice.fromJson(Map<String, dynamic>.from(refusal));
        lastExpenseRefusal.value = lastExpenseRefusalNotice.value?.reason;
      } else {
        clearExpenseRefusal();
      }
      final saleRefusal = m['lastSaleRefusal'];
      if (saleRefusal is Map) {
        lastSaleRefusalNotice.value =
            SaleRefusalNotice.fromJson(Map<String, dynamic>.from(saleRefusal));
      } else {
        clearSaleRefusal();
      }
      syncHeldPlanNotice();
      await _persistSnapshotNow();
      debugPrint(
          '[ProducerSpace] snapshot OK nExp=${expenses.length} nSales=${sales.length}');
      return true;
    } catch (e) {
      debugPrint('[ERROR][ProducerSpace._restoreSnapshot] $e');
      return false;
    }
  }

  /// Charge `GET /me/plots` dès la connexion, même si l'onglet Parcelles
  /// n'a pas encore été ouvert. Hors ligne ou en panne : relit le cache.
  Future<void> prefetchMyPlots() async {
    if (!Get.isRegistered<SessionService>()) return;
    final session = Get.find<SessionService>();
    if (appOffline) {
      await session.hydrateLocalPlots();
      return;
    }
    try {
      final items = await _api.myPlots();
      await session.persistServerMyPlots(items);
    } on ApiException catch (e) {
      debugPrint('[ProducerSpace] parcelles non préchargées : ${e.code}');
      await session.hydrateLocalPlots();
    } catch (e) {
      debugPrint('[ERROR][ProducerSpace.prefetchMyPlots] $e');
      await session.hydrateLocalPlots();
    }
  }

  /// Ma fiche et ce qui lui manque (alerte « fiche incomplète » de l'accueil).
  Future<void> loadFiche() async {
    if (appOffline) {
      await _restoreSnapshot();
      return;
    }
    try {
      final pending = await _pendingLocalIds();
      final keepLocal = pending.contains('me-producer') ||
          pending.any((id) => id.startsWith('me-producer'));
      final local = Map<String, dynamic>.from(fiche);
      final f = await _api.myProducer();
      if (keepLocal && local.isNotEmpty) {
        fiche.assignAll({...f, ...local});
      } else {
        fiche.assignAll(f);
      }
      ficheMissing.assignAll(
          [for (final m in (f['missing'] as List? ?? const [])) '$m']);
      if (keepLocal) {
        ficheMissing.removeWhere(fiche.containsKey);
      }
      await _persistSnapshotNow();
    } catch (e) {
      debugPrint('[ProducerSpace] fiche indisponible : $e');
      await _restoreSnapshot();
    }
  }

  /// Sans fiche liée, l'accueil dit où en est le dossier d'adhésion.
  Future<void> _loadDossierStatus() async {
    if (appOffline) {
      final ok = await _restoreSnapshot();
      if (!ok) dossierStatus.value = null;
      return;
    }
    try {
      final list = await _api.dossiers();
      list.sort((a, b) =>
          '${b['updatedAt'] ?? ''}'.compareTo('${a['updatedAt'] ?? ''}'));
      dossierStatus.value =
          list.isEmpty ? '' : '${list.first['status'] ?? 'brouillon'}';
      await _persistSnapshotNow();
    } catch (e) {
      debugPrint('[ProducerSpace] dossiers indisponibles : $e');
      final ok = await _restoreSnapshot();
      if (!ok) dossierStatus.value = null;
    }
  }

  Future<Set<String>> _pendingLocalIds() async {
    if (!Get.isRegistered<AppDatabase>()) return {};
    try {
      final rows = await Get.find<AppDatabase>().unfinishedOutbox();
      final account = Get.isRegistered<SessionService>()
          ? Get.find<SessionService>().producerAccountId
          : '';
      final mine = <OutboxEntry>[];
      for (final e in rows) {
        if (await Get.find<AppDatabase>().outboxVisibleTo(
          entry: e,
          producerSession: true,
          accountId: account,
        )) {
          mine.add(e);
        }
      }
      return {
        for (final e in mine) e.clientMutationId,
        for (final e in mine)
          if (e.clientMutationId.startsWith('me-plan:'))
            e.clientMutationId.substring('me-plan:'.length),
      };
    } catch (_) {
      return {};
    }
  }

  /// Après un envoi, l’id local devient l’id serveur pour ne pas garder
  /// la saisie et sa copie déjà reçue.
  Future<void> absorbReconciledIds() async {
    await _dropSentLocalMoney();
    _recomputeMoneyFromLocal();
    _dedupeCampaigns();
    _dedupePlans();
    await _persistSnapshotNow();
  }

  Future<void> _dropSentLocalMoney() async {
    final pending = await _pendingLocalIds();
    final session =
        Get.isRegistered<SessionService>() ? Get.find<SessionService>() : null;
    expenses.assignAll(_dedupeExpenses(expenses, pending, session));
    sales.assignAll(_dedupeSales(sales, pending, session));
    if (session != null) {
      campaigns.assignAll([
        for (final c in campaigns)
          if (c.id.startsWith('local:') && session.remoteIdOf(c.id) != null)
            Campaign.fromJson({
              'id': session.remoteIdOf(c.id),
              'name': c.name,
              'startDate': c.startDate,
              'endDate': c.endDate,
              'status': c.status,
              'kind': c.personal ? 'personnelle' : '',
            })
          else
            c
      ]);
      plans.assignAll([
        for (final p in plans) _remapPlanIds(p, session),
      ]);
    }
    _dedupePlans();
  }

  Plan _remapPlanIds(Plan p, SessionService session) {
    final id = p.id.startsWith('local:') ? session.remoteIdOf(p.id) : null;
    final campaignId = p.campaignId.startsWith('local:')
        ? session.remoteIdOf(p.campaignId)
        : null;
    if (id == null && campaignId == null) return p;
    return Plan.fromJson({
      'id': id ?? p.id,
      'campaign': p.campaign,
      'campaignId': campaignId ?? p.campaignId,
      'status': p.status,
      'notes': p.notes,
      'campaignScope': p.personal ? 'personnelle' : '',
      'needsPeriod': p.needsPeriod,
      'lines': [for (final l in p.lines) l.raw],
    });
  }

  bool _samePlanPeriod(Plan a, Plan b) {
    if (a.id == b.id) return true;
    if (Get.isRegistered<SessionService>()) {
      final session = Get.find<SessionService>();
      final aRemote = session.remoteIdOf(a.id);
      final bRemote = session.remoteIdOf(b.id);
      if (aRemote != null && aRemote == b.id) return true;
      if (bRemote != null && bRemote == a.id) return true;
    }
    if (a.campaignId.isNotEmpty && b.campaignId.isNotEmpty) {
      if (a.campaignId == b.campaignId) return true;
      if (Get.isRegistered<SessionService>()) {
        final session = Get.find<SessionService>();
        if (session.remoteIdOf(a.campaignId) == b.campaignId) return true;
        if (session.remoteIdOf(b.campaignId) == a.campaignId) return true;
      }
    }
    return a.campaign.trim().isNotEmpty &&
        a.campaign.trim().toLowerCase() == b.campaign.trim().toLowerCase();
  }

  Plan _planWithMergedLines(Plan base, Plan extra) {
    final keys = {
      for (final l in base.lines)
        '${l.crop}|${l.plotCode}|${l.raw['plotId'] ?? ''}'
    };
    final lines = [
      for (final l in base.lines) l.raw,
      for (final l in extra.lines)
        if (keys.add('${l.crop}|${l.plotCode}|${l.raw['plotId'] ?? ''}')) l.raw,
    ];
    return Plan.fromJson({
      'id': base.id.startsWith('local:') ? extra.id : base.id,
      'campaign': base.campaign.isNotEmpty ? base.campaign : extra.campaign,
      'campaignId':
          base.campaignId.isNotEmpty ? base.campaignId : extra.campaignId,
      'status': base.status,
      'notes': base.notes.isNotEmpty ? base.notes : extra.notes,
      'campaignScope': base.personal || extra.personal ? 'personnelle' : '',
      'needsPeriod': base.needsPeriod && extra.needsPeriod,
      'lines': lines,
    });
  }

  void _dedupePlans() {
    final kept = <Plan>[];
    final ordered = [...plans]..sort((a, b) {
        final aLocal = a.id.startsWith('local:') ? 1 : 0;
        final bLocal = b.id.startsWith('local:') ? 1 : 0;
        return aLocal.compareTo(bLocal);
      });
    for (final p in ordered) {
      final i = kept.indexWhere((k) => _samePlanPeriod(k, p));
      if (i >= 0) {
        final localish =
            p.id.startsWith('local:') || kept[i].id.startsWith('local:');
        if (localish) {
          kept[i] = _planWithMergedLines(kept[i], p);
        }
        continue;
      }
      kept.add(p);
    }
    if (kept.length != plans.length) {
      plans.assignAll(kept);
    }
  }

  List<Expense> _dedupeExpenses(
      List<Expense> rows, Set<String> pending, SessionService? session) {
    final remapped = [
      for (final e in rows)
        if (e.id.startsWith('local:') && session?.remoteIdOf(e.id) != null)
          _expenseWithId(e, session!.remoteIdOf(e.id)!)
        else
          e
    ];
    final seen = <String>{};
    final kept = <Expense>[];
    for (final e in remapped) {
      if (!seen.add(e.id)) continue;
      kept.add(e);
    }
    final serverPrints = {
      for (final e in kept)
        if (!e.id.startsWith('local:')) _expensePrint(e)
    };
    return [
      for (final e in kept)
        if (!(e.id.startsWith('local:') &&
            !pending.contains(e.id) &&
            serverPrints.contains(_expensePrint(e))))
          e
    ];
  }

  List<Sale> _dedupeSales(
      List<Sale> rows, Set<String> pending, SessionService? session) {
    final remapped = [
      for (final s in rows)
        if (s.id.startsWith('local:') && session?.remoteIdOf(s.id) != null)
          _saleWithId(s, session!.remoteIdOf(s.id)!)
        else
          s
    ];
    final seen = <String>{};
    final kept = <Sale>[];
    for (final s in remapped) {
      if (!seen.add(s.id)) continue;
      kept.add(s);
    }
    final serverPrints = {
      for (final s in kept)
        if (!s.id.startsWith('local:')) _salePrint(s)
    };
    return [
      for (final s in kept)
        if (!(s.id.startsWith('local:') &&
            !pending.contains(s.id) &&
            serverPrints.contains(_salePrint(s))))
          s
    ];
  }

  String _expensePrint(Expense e) =>
      '${e.label}|${e.amount}|${e.date}|${e.crop}|${e.category}';

  String _salePrint(Sale s) =>
      '${s.crop}|${s.quantityKg}|${s.pricePerKg}|${s.date}|${s.buyer}';

  Expense _expenseWithId(Expense e, String id) => Expense.fromJson({
        'id': id,
        'crop': e.crop,
        'campaign': e.campaign,
        'category': e.category,
        'label': e.label,
        'amountFcfa': e.amount,
        'expenseDate': e.date,
        'enteredByProducer': e.mine,
        'plotCode': e.plotCode,
      });

  Sale _saleWithId(Sale s, String id) => Sale.fromJson({
        'id': id,
        'crop': s.crop,
        'campaign': s.campaign,
        'quantityKg': s.quantityKg,
        'pricePerKgFcfa': s.pricePerKg,
        'totalFcfa': s.total,
        'paidFcfa': s.paid,
        'paymentStatus': s.payment,
        'buyer': s.buyer,
        'channel': s.channel,
        'saleDate': s.date,
        'refusalReason': s.refusalReason,
        'enteredByProducer': s.mine,
        'validationStatus': switch (s.state) {
          SaleState.pending => 'à valider',
          SaleState.refused => 'refusée',
          SaleState.validated => 'validée',
        },
      });

  /// Totaux et compteurs dérivés des listes locales, y compris les saisies
  /// encore en attente. Le résumé serveur peut rester en retard après relance.
  void _recomputeMoneyFromLocal() {
    expensesTotal.value = expenses.fold<int>(0, (sum, e) => sum + e.amount);
    salesTotal.value = sales
        .where((s) => s.state != SaleState.refused)
        .fold<int>(0, (sum, s) => sum + s.total);
    salesPaid.value = sales
        .where((s) => s.state == SaleState.validated)
        .fold<int>(0, (sum, s) => sum + s.paid);
    salesPending.value =
        sales.where((s) => s.state == SaleState.pending).length;
    salesRefused.value =
        sales.where((s) => s.state == SaleState.refused).length;
  }

  /// Une campagne personnelle du même nom et de la même période ne doit
  /// apparaître qu’une fois : on garde l’id serveur s’il est déjà connu.
  void _dedupeCampaigns() {
    final kept = <Campaign>[];
    final seen = <String>{};
    final ordered = [...campaigns]..sort((a, b) {
        final aLocal = a.id.startsWith('local:') ? 1 : 0;
        final bLocal = b.id.startsWith('local:') ? 1 : 0;
        return aLocal.compareTo(bLocal);
      });
    for (final c in ordered) {
      final key =
          '${c.personal}|${c.name.trim().toLowerCase()}|${_day(c.startDate)}|${_day(c.endDate)}';
      if (!seen.add(key)) continue;
      kept.add(c);
    }
    if (kept.length != campaigns.length) {
      campaigns.assignAll(kept);
    }
  }

  static String _day(String raw) =>
      raw.length >= 10 ? raw.substring(0, 10) : raw;

  bool campaignNameTaken(String name, {String? exceptId}) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return false;
    return campaigns.any((c) =>
        c.personal && c.id != exceptId && c.name.trim().toLowerCase() == n);
  }

  void _applySummary(Map<String, dynamic> s) {
    final p = s['producer'];
    if (p is Map) {
      producerName.value = _str(p['producerName']);
      producerId.value = _str(p['producerId']);
    }
    expensesTotal.value = _int(s['expensesFcfa']);
    salesTotal.value = _int(s['salesFcfa']);
    salesPaid.value = _int(s['salesPaidFcfa']);
    salesPending.value = _int(s['salesPending']);
    salesRefused.value = _int(s['salesRefused']);
    creditsBalance.value = _int(s['creditsBalanceFcfa']);
    plotsCount.value = _int(s['plotsCount']);
    final ha = s['plotsAreaHa'];
    plotsAreaHa.value = ha is num ? ha.toDouble() : 0;
  }

  Future<void> _reloadSummary() async {
    try {
      _applySummary(await _api.summary());
    } catch (e) {
      debugPrint('[ERROR][ProducerSpace._reloadSummary] $e');
    }
  }

  Future<void> addExpense(Map<String, dynamic> body) async {
    final localId = 'local:${const Uuid().v4()}';
    final local = {
      'id': localId,
      ...body,
      'enteredByProducer': true,
    };
    expenses.insert(0, Expense.fromJson(local));
    _recomputeMoneyFromLocal();
    await _persistSnapshotNow();
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueGeneric(
        entity: 'me_expense',
        operation: 'create',
        payload: {
          'body': body,
          'localId': localId,
          if ('${body['plotCode'] ?? ''}'.trim().isNotEmpty)
            'plotCode': body['plotCode'],
          if ('${body['plotClientId'] ?? ''}'.trim().isNotEmpty)
            'plotClientId': body['plotClientId'],
          if ('${body['plotId'] ?? ''}'.trim().isNotEmpty)
            'plotId': body['plotId'],
        },
        clientMutationId: localId,
      );
    }
    if (appOffline) return;
    if (Get.isRegistered<OutboxService>() &&
        await Get.find<OutboxService>().mutationHeldForAccount(localId)) {
      return;
    }
    final plotId = await resolveExpensePlotId(body);
    if (expenseNeedsPlotId(body) && (plotId == null || plotId.isEmpty)) {
      return;
    }
    try {
      final created = await _sendCreate(localId,
          () => _api.createExpense(ownExpenseBody(body, plotId: plotId)));
      if (created == null) return;
      final i = expenses.indexWhere((e) => e.id == localId);
      if (i >= 0) {
        expenses[i] = Expense.fromJson({
          ...created,
          if ('${body['plotCode'] ?? ''}'.trim().isNotEmpty)
            'plotCode': body['plotCode'],
        });
      }
      if (Get.isRegistered<SessionService>()) {
        Get.find<SessionService>()
            .reconcileLocalId(localId, '${created['id'] ?? ''}');
      }
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent(localId);
      }
      await _reloadSummary();
      _recomputeMoneyFromLocal();
      await _persistSnapshotNow();
      clearExpenseRefusal();
    } on ApiException catch (e) {
      if (e.isRetryable || e.code == 'NOT_FOUND') {
        _retryOutboxSoon();
        return;
      }
      await dropRejectedExpense(localId, reason: e.userMessage);
      rethrow;
    }
  }

  /// Identifiant serveur de la parcelle liée, s'il est déjà connu.
  /// Si `plotClientId` est connu, on ne cherche qu'avec lui. Le code ne sert
  /// que lorsqu'il n'y a aucun identifiant.
  Future<String?> resolveExpensePlotId(Map body) async {
    final given = '${body['plotId'] ?? ''}'.trim();
    if (given.isNotEmpty && given != 'null' && !given.startsWith('local:')) {
      return given;
    }
    final clientId = '${body['plotClientId'] ?? ''}'.trim();
    final code = '${body['plotCode'] ?? ''}'.trim();
    final byClient = clientId.isNotEmpty;
    if (Get.isRegistered<SessionService>()) {
      final session = Get.find<SessionService>();
      for (final list in session.plots.values) {
        for (final p in list) {
          if (byClient) {
            if ((p.localId == clientId || p.clientId == clientId) &&
                (p.remoteId ?? '').isNotEmpty) {
              return p.remoteId;
            }
            continue;
          }
          if (code.isNotEmpty &&
              p.code == code &&
              (p.remoteId ?? '').isNotEmpty) {
            return p.remoteId;
          }
        }
      }
    }
    if (Get.isRegistered<AppDatabase>()) {
      final db = Get.find<AppDatabase>();
      final account = Get.isRegistered<SessionService>()
          ? Get.find<SessionService>().producerAccountId
          : '';
      if (byClient) {
        final row = await db.plotByClientId(clientId, accountId: account);
        final id = (row?.remoteId ?? '').trim();
        if (id.isNotEmpty) return id;
        return null;
      }
      if (code.isNotEmpty) {
        final row = await db.plotByCode(code, accountId: account);
        final id = (row?.remoteId ?? '').trim();
        if (id.isNotEmpty) return id;
      }
    }
    if (byClient) return null;
    return given.isEmpty || given.startsWith('local:') ? null : given;
  }

  /// Charge refusée par le serveur : plus dans les totaux, plus en file.
  Future<void> dropRejectedExpense(String localId, {String? reason}) async {
    final dropped = expenses.firstWhereOrNull((e) => e.id == localId);
    expenses.removeWhere((e) => e.id == localId);
    _recomputeMoneyFromLocal();
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().markRefused(localId, reason ?? '');
    }
    final why = (reason == null || reason.trim().isEmpty)
        ? 'prod.money.expenseRefused'.tr
        : reason;
    lastExpenseRefusal.value = why;
    lastExpenseRefusalNotice.value = ExpenseRefusalNotice(
      amount: dropped?.amount ?? 0,
      crop: dropped?.crop ?? '',
      reason: why,
      body: {
        if (dropped != null) ...{
          'crop': dropped.crop,
          'campaign': dropped.campaign,
          'category': dropped.category,
          'label': dropped.label,
          'amountFcfa': dropped.amount,
          'expenseDate': dropped.date,
          if (dropped.plotCode.isNotEmpty) 'plotCode': dropped.plotCode,
        },
      },
    );
    await _persistSnapshotNow();
  }

  Future<void> cancelExpense(Expense e, String reason) async {
    expenses.removeWhere((x) => x.id == e.id);
    _recomputeMoneyFromLocal();
    await _persistSnapshotNow();
    if (e.id.startsWith('local:')) {
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent(e.id);
      }
      return;
    }
    final mutationId = 'me-expense-cancel:${e.id}';
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueOrReplace(
        clientMutationId: mutationId,
        entity: 'me_expense',
        operation: 'cancel',
        payload: {'id': e.id, 'reason': reason},
      );
    }
    if (appOffline) return;
    if (Get.isRegistered<OutboxService>() &&
        await Get.find<OutboxService>().mutationHeldForAccount(mutationId)) {
      return;
    }
    try {
      await _api.cancelExpense(e.id, reason: reason);
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent(mutationId);
      }
      await _reloadSummary();
      _recomputeMoneyFromLocal();
    } on ApiException catch (err) {
      if (!err.isRetryable) rethrow;
    }
  }

  Future<void> addSale(Map<String, dynamic> body) async {
    final localId = 'local:${const Uuid().v4()}';
    final replaceId = '${body['replaceSaleId'] ?? ''}'.trim();
    final payload = Map<String, dynamic>.from(body)..remove('replaceSaleId');
    final qty = _dbl(payload['quantityKg']);
    final price = _int(payload['pricePerKgFcfa']);
    final local = {
      'id': localId,
      ...payload,
      'totalFcfa': (qty * price).round(),
      'enteredByProducer': true,
      'validationStatus': 'à valider',
    };
    sales.insert(0, Sale.fromJson(local));
    // Correction : l'ancienne vente refusée est remplacée tout de suite.
    if (replaceId.isNotEmpty) {
      sales.removeWhere((s) => s.id == replaceId);
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markReplaced(replaceId);
      }
      clearSaleRefusal();
    }
    _recomputeMoneyFromLocal();
    await _persistSnapshotNow();
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueGeneric(
        entity: 'me_sale',
        operation: 'create',
        payload: {'body': payload, 'localId': localId},
        clientMutationId: localId,
      );
    }
    if (appOffline) return;
    if (Get.isRegistered<OutboxService>() &&
        await Get.find<OutboxService>().mutationHeldForAccount(localId)) {
      return;
    }
    try {
      final created =
          await _sendCreate(localId, () => _api.createSale(payload));
      if (created == null) return;
      final i = sales.indexWhere((s) => s.id == localId);
      if (i >= 0) sales[i] = Sale.fromJson(created);
      if (Get.isRegistered<SessionService>()) {
        Get.find<SessionService>()
            .reconcileLocalId(localId, '${created['id'] ?? ''}');
      }
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent(localId);
      }
      await _reloadSummary();
      _recomputeMoneyFromLocal();
      clearSaleRefusal();
      await _persistSnapshotNow();
    } on ApiException catch (e) {
      if (e.isRetryable || e.code == 'NOT_FOUND') {
        _retryOutboxSoon();
        return;
      }
      await dropRejectedSale(localId, reason: e.userMessage);
      rethrow;
    }
  }

  /// Vente refusée par le serveur : reste visible comme refusée, hors recettes.
  Future<void> dropRejectedSale(String localId, {String? reason}) async {
    final dropped = sales.firstWhereOrNull((s) => s.id == localId);
    final why = (reason == null || reason.trim().isEmpty)
        ? 'prod.money.saleRefused'.tr
        : reason;
    final i = sales.indexWhere((s) => s.id == localId);
    if (i >= 0 && dropped != null) {
      sales[i] = Sale.fromJson({
        'id': dropped.id,
        'crop': dropped.crop,
        'campaign': dropped.campaign,
        'quantityKg': dropped.quantityKg,
        'pricePerKgFcfa': dropped.pricePerKg,
        'totalFcfa': dropped.total,
        'paidFcfa': dropped.paid,
        'paymentStatus': dropped.payment,
        'buyer': dropped.buyer,
        'channel': dropped.channel,
        'saleDate': dropped.date,
        'enteredByProducer': dropped.mine,
        'validationStatus': 'refusée',
        'refusalReason': why,
      });
    }
    _recomputeMoneyFromLocal();
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().markRefused(localId, why);
    }
    lastSaleRefusalNotice.value = SaleRefusalNotice(
      amount: dropped?.total ?? 0,
      crop: dropped?.crop ?? '',
      reason: why,
      body: {
        if (dropped != null) ...{
          'crop': dropped.crop,
          'campaign': dropped.campaign,
          'quantityKg': dropped.quantityKg,
          'pricePerKgFcfa': dropped.pricePerKg,
          'saleDate': dropped.date,
          'buyer': dropped.buyer,
          'channel': dropped.channel,
          'paidFcfa': dropped.paid,
          'paymentStatus': dropped.payment,
          'saleId': dropped.id,
        },
      },
    );
    await _persistSnapshotNow();
  }

  Future<void> cancelSale(Sale s, String reason) async {
    sales.removeWhere((x) => x.id == s.id);
    _recomputeMoneyFromLocal();
    await _persistSnapshotNow();
    if (s.id.startsWith('local:')) {
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent(s.id);
      }
      return;
    }
    final mutationId = 'me-sale-cancel:${s.id}';
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueOrReplace(
        clientMutationId: mutationId,
        entity: 'me_sale',
        operation: 'cancel',
        payload: {'id': s.id, 'reason': reason},
      );
    }
    if (appOffline) return;
    if (Get.isRegistered<OutboxService>() &&
        await Get.find<OutboxService>().mutationHeldForAccount(mutationId)) {
      return;
    }
    try {
      await _api.cancelSale(s.id, reason: reason);
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent(mutationId);
      }
      await _reloadSummary();
    } on ApiException catch (err) {
      if (!err.isRetryable) rethrow;
    }
  }

  /// Campagne locale puis file d’attente.
  Future<Campaign> addCampaign({
    required String name,
    required String startDate,
    required String endDate,
    bool startNow = false,
  }) async {
    if (_campaignWrite) {
      throw const ApiException(
          'CAMPAIGN_EXISTS', 'Une période porte déjà ce nom.');
    }
    if (campaignNameTaken(name)) {
      throw const ApiException(
          'CAMPAIGN_EXISTS', 'Une période porte déjà ce nom.');
    }
    _campaignWrite = true;
    try {
      return await _addCampaignUnlocked(
        name: name,
        startDate: startDate,
        endDate: endDate,
        startNow: startNow,
      );
    } finally {
      _campaignWrite = false;
    }
  }

  Future<Campaign> _addCampaignUnlocked({
    required String name,
    required String startDate,
    required String endDate,
    bool startNow = false,
  }) async {
    final localId = 'local:${const Uuid().v4()}';
    final raw = {
      'id': localId,
      'name': name,
      'startDate': startDate,
      'endDate': endDate,
      'status': startNow ? 'en cours' : 'planifiée',
      'kind': 'personnelle',
    };
    final c = Campaign.fromJson(raw);
    campaigns.insert(0, c);
    await _persistSnapshotNow();
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueGeneric(
        entity: 'me_campaign',
        operation: 'create',
        payload: {
          'localId': localId,
          'startNow': startNow,
          'body': {
            'name': name,
            'startDate': startDate,
            'endDate': endDate,
          },
        },
        clientMutationId: localId,
      );
    }
    if (appOffline) return c;
    if (Get.isRegistered<OutboxService>() &&
        await Get.find<OutboxService>().mutationHeldForAccount(localId)) {
      return c;
    }
    try {
      final created = await _sendCreate(
          localId,
          () => _api.createCampaign(
              name: name, startDate: startDate, endDate: endDate));
      if (created == null) return c;
      final id = '${created['id'] ?? ''}';
      var started = false;
      if (startNow && id.isNotEmpty) {
        try {
          await _api.patchCampaignStatus(id, 'en cours');
          started = true;
        } on ApiException catch (e) {
          started = false;
          debugPrint('[ProducerSpace] statut période : ${e.debugLine}');
        } catch (e) {
          started = false;
          debugPrint('[ProducerSpace] statut période : $e');
        }
      }
      final createdStatus = '${created['status'] ?? ''}'.trim();
      final status = started
          ? 'en cours'
          : (createdStatus.isNotEmpty ? createdStatus : 'planifiée');
      final i = campaigns.indexWhere((x) => x.id == localId);
      if (i >= 0) {
        campaigns[i] = Campaign.fromJson({
          'name': name,
          'startDate': startDate,
          'endDate': endDate,
          ...created,
          'kind': created['kind'] ?? 'personnelle',
          'status': status,
        });
      }
      if (Get.isRegistered<SessionService>() && id.isNotEmpty) {
        Get.find<SessionService>().reconcileLocalId(localId, id);
      }
      if (Get.isRegistered<OutboxService>() && id.isNotEmpty) {
        await Get.find<OutboxService>().updatePayload(localId, {
          'localId': localId,
          'id': id,
          'startNow': startNow,
          'body': {
            'name': name,
            'startDate': startDate,
            'endDate': endDate,
          },
        });
      }
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent(localId);
      }
      if (startNow && !started && id.isNotEmpty) {
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().enqueueOrReplace(
            clientMutationId: 'me-campaign-status:$id',
            entity: 'me_campaign',
            operation: 'status',
            payload: {
              'id': id,
              'name': name,
              'body': {'status': 'en cours'},
            },
          );
          Get.find<OutboxService>().scheduleRetrySoon();
        }
      }
      await _persistSnapshotNow();
      final ready = campaigns.firstWhere((x) => x.id == id || x.id == localId);
      return ready;
    } on ApiException catch (e) {
      if (e.isRetryable) {
        _retryOutboxSoon();
        return c;
      }
      if (e.code == 'CAMPAIGN_EXISTS' || e.status == 409) {
        try {
          await load();
        } catch (e) {
          debugPrint('[ERROR][ProducerSpace.addCampaign.reload] $e');
        }
        final same = campaigns.firstWhereOrNull((x) =>
            !x.id.startsWith('local:') &&
            x.personal &&
            x.name.trim().toLowerCase() == name.trim().toLowerCase() &&
            _day(x.startDate) == _day(startDate) &&
            _day(x.endDate) == _day(endDate));
        if (same != null) {
          await reconcileCampaign(localId, {
            'id': same.id,
            'name': same.name,
            'startDate': same.startDate,
            'endDate': same.endDate,
            'status': same.status,
            'kind': 'personnelle',
          });
          if (Get.isRegistered<OutboxService>()) {
            await Get.find<OutboxService>().markSent(localId);
          }
          return same;
        }
      }
      await dropRejectedCampaign(localId);
      rethrow;
    }
  }

  /// Retire une période refusée. Le plan local est gardé, sans le marquer envoyé.
  Future<void> dropRejectedCampaign(String localId) async {
    final dropped = campaigns.firstWhereOrNull((x) => x.id == localId);
    campaigns.removeWhere((x) => x.id == localId);
    final kept = <Plan>[];
    for (var i = 0; i < plans.length; i++) {
      final p = plans[i];
      final linked = p.campaignId == localId ||
          (dropped != null &&
              p.campaignId.isEmpty &&
              p.campaign == dropped.name &&
              p.id.startsWith('local:'));
      if (linked) {
        final held = Plan.fromJson({
          'id': p.id,
          'campaign': p.campaign,
          'campaignId': p.campaignId,
          'status': p.status,
          'notes': p.notes,
          'campaignScope': p.personal ? 'personnelle' : '',
          'needsPeriod': true,
          'lines': [for (final l in p.lines) l.raw],
        });
        plans[i] = held;
        kept.add(held);
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().updatePayload('me-plan:${p.id}', {
            'id': p.id,
            'needsPeriod': true,
            'body': {
              'campaign': p.campaign,
              'lines': [for (final l in p.lines) l.raw],
              'notes': p.notes,
            },
          });
        }
      }
    }
    await _persistSnapshotNow();
    if (Get.isRegistered<AppDatabase>()) {
      await Get.find<AppDatabase>().cancelPendingCampaign(localId);
    }
    syncHeldPlanNotice();
  }

  /// Rattache un plan gardé à une autre période, sans le recréer.
  Future<void> reattachPlan(Plan plan, Campaign period) async {
    try {
      await savePlanLocal(
        existing: plan,
        campaign: period.name,
        campaignId: period.id,
        lines: [for (final l in plan.lines) l.raw],
        notes: plan.notes,
      );
      syncHeldPlanNotice();
    } catch (e) {
      final i = plans.indexWhere((p) => p.id == plan.id);
      if (i >= 0) {
        plans[i] = Plan.fromJson({
          'id': plan.id,
          'campaign': plan.campaign,
          'campaignId': plan.campaignId,
          'status': plan.status,
          'notes': plan.notes,
          'campaignScope': plan.personal ? 'personnelle' : '',
          'needsPeriod': true,
          'lines': [for (final l in plan.lines) l.raw],
        });
      }
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().updatePayload('me-plan:${plan.id}', {
          'id': plan.id,
          'needsPeriod': true,
          'body': {
            'campaign': plan.campaign,
            'lines': [for (final l in plan.lines) l.raw],
            'notes': plan.notes,
          },
        });
      }
      syncHeldPlanNotice();
      await _persistSnapshotNow();
      rethrow;
    }
  }

  Future<void> savePlanLocal({
    Plan? existing,
    required String campaign,
    String? campaignId,
    required List<Map<String, dynamic>> lines,
    required String notes,
  }) async {
    final localId = existing?.id.startsWith('local:') == true
        ? existing!.id
        : (existing?.id.isNotEmpty == true
            ? existing!.id
            : 'local:${const Uuid().v4()}');
    final periodGone = campaignId != null &&
        campaignId.startsWith('local:') &&
        campaigns.every((c) => c.id != campaignId);
    final stillHeld = (existing?.needsPeriod ?? false) &&
        (campaignId == null ||
            campaignId.isEmpty ||
            campaigns.every((c) => c.id != campaignId));
    final raw = {
      'id': localId,
      'campaign': campaign,
      'campaignId': campaignId ?? '',
      'status': 'brouillon',
      'notes': notes,
      'campaignScope': 'personnelle',
      'needsPeriod': periodGone || stillHeld,
      'lines': lines,
    };
    final plan = Plan.fromJson(raw);
    final i = plans.indexWhere((p) => p.id == localId);
    if (i >= 0) {
      plans[i] = plan;
    } else {
      plans.insert(0, plan);
    }
    await _persistSnapshotNow();
    final isCreate = existing == null || existing.id.startsWith('local:');
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueOrReplace(
        clientMutationId: 'me-plan:$localId',
        entity: 'me_plan',
        operation: isCreate ? 'create' : 'update',
        payload: {
          'id': localId,
          if (raw['needsPeriod'] == true) 'needsPeriod': true,
          'body': {
            if (campaignId != null &&
                campaignId.isNotEmpty &&
                raw['needsPeriod'] != true)
              'campaignId': campaignId,
            'campaign': campaign,
            'lines': lines,
            'notes': notes,
          },
        },
      );
    }
    if (appOffline) return;
    if (raw['needsPeriod'] == true) return;
    if (Get.isRegistered<OutboxService>() &&
        await Get.find<OutboxService>()
            .mutationHeldForAccount('me-plan:$localId')) {
      return;
    }
    try {
      if (isCreate) {
        final created = await _sendCreate(
            'me-plan:$localId',
            () => _api.createPlan({
                  if (campaignId != null && campaignId.isNotEmpty)
                    'campaignId': campaignId,
                  'campaign': campaign,
                  'lines': lines,
                  'notes': notes,
                }));
        if (created == null) return;
        final remoteId = '${created['id'] ?? ''}';
        if (remoteId.isNotEmpty) {
          final i = plans.indexWhere((p) => p.id == localId);
          if (i >= 0) {
            plans[i] = Plan.fromJson({...raw, 'id': remoteId, ...created});
          }
          if (Get.isRegistered<SessionService>()) {
            Get.find<SessionService>().reconcileLocalId(localId, remoteId);
          }
          if (Get.isRegistered<OutboxService>()) {
            await Get.find<OutboxService>().updatePayload('me-plan:$localId', {
              'id': localId,
              'remoteId': remoteId,
              'body': {
                if (campaignId != null && campaignId.isNotEmpty)
                  'campaignId': campaignId,
                'campaign': campaign,
                'lines': lines,
                'notes': notes,
              },
            });
          }
        }
      } else {
        await _api.patchPlan(existing.id, {'lines': lines, 'notes': notes});
      }
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent('me-plan:$localId');
      }
      await _persistSnapshotNow();
      await load();
    } on ApiException catch (e) {
      if (e.code == 'PLAN_EXISTS') rethrow;
      if (!e.isRetryable) rethrow;
      await _reconcileLostPlan(localId, campaign, campaignId);
      _retryOutboxSoon();
    }
  }

  Future<void> _reconcileLostPlan(
      String localId, String campaign, String? campaignId) async {
    try {
      final remote = await _api.plans();
      List<String>? before;
      if (Get.isRegistered<OutboxService>()) {
        before =
            await Get.find<OutboxService>().knownBeforeIds('me-plan:$localId');
      }
      // Même règle que les ventes : seulement un plan absent avant l'envoi.
      if (before == null) return;
      final claimed = Get.isRegistered<SessionService>()
          ? Get.find<SessionService>().remoteIdsMappedExcept(localId)
          : <String>{};
      final matches = [
        for (final row in remote)
          if (!before.contains('${row['id'] ?? ''}') &&
              !claimed.contains('${row['id'] ?? ''}') &&
              ((campaignId != null &&
                      campaignId.isNotEmpty &&
                      '${row['campaignId'] ?? ''}' == campaignId) ||
                  '${row['campaign'] ?? ''}'.trim().toLowerCase() ==
                      campaign.trim().toLowerCase()))
            row
      ];
      if (matches.length != 1) return;
      final remoteId = '${matches.first['id'] ?? ''}';
      if (remoteId.isEmpty) return;
      final i = plans.indexWhere((p) => p.id == localId);
      final localPlan = i >= 0 ? plans[i] : null;
      final remotePlan = Plan.fromJson({
        ...matches.first,
        'id': remoteId,
        'campaign': campaign,
        if (campaignId != null) 'campaignId': campaignId,
      });
      if (localPlan != null) {
        final localCrops = {for (final l in localPlan.lines) l.crop};
        final remoteCrops = {for (final l in remotePlan.lines) l.crop};
        if (!localCrops.every(remoteCrops.contains)) {
          // Plan déjà présent avec d'autres cultures : ne pas écraser.
          return;
        }
        plans[i] = _planWithMergedLines(remotePlan, localPlan);
      }
      if (Get.isRegistered<SessionService>()) {
        Get.find<SessionService>().reconcileLocalId(localId, remoteId);
      }
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent('me-plan:$localId');
      }
      _dedupePlans();
      await _persistSnapshotNow();
    } catch (e) {
      debugPrint('[ERROR][ProducerSpace.reconcileLostPlan] $e');
    }
  }

  /// Supprime une période planifiée. Hors ligne, elle disparaît tout de suite
  /// et l'envoi part au retour du réseau.
  Future<void> deleteCampaign(Campaign c) async {
    campaigns.removeWhere((x) => x.id == c.id);
    await _persistSnapshotNow();
    if (!Get.isRegistered<OutboxService>()) return;
    final outbox = Get.find<OutboxService>();
    if (c.id.startsWith('local:')) {
      await outbox.markSent(c.id);
      return;
    }
    final mutationId = 'me-campaign-del:${c.id}';
    await outbox.enqueueOrReplace(
      clientMutationId: mutationId,
      entity: 'me_campaign',
      operation: 'delete',
      payload: {'id': c.id},
    );
    if (appOffline) {
      _retryOutboxSoon();
      return;
    }
    if (await outbox.mutationHeldForAccount(mutationId)) return;
    try {
      await _api.deleteCampaign(c.id);
      await outbox.markSent(mutationId);
    } on ApiException catch (e) {
      if (!e.isRetryable) {
        campaigns.add(c);
        await _persistSnapshotNow();
        rethrow;
      }
      _retryOutboxSoon();
    }
  }

  /// Persiste une campagne (y compris encore `local:`) dans le snapshot.
  Future<void> persistCampaigns() => _persistSnapshotNow();

  /// Remplace l’id local par l’id serveur après un 409 déjà reçu.
  Future<void> reconcileCampaign(
      String localId, Map<String, dynamic> remote) async {
    final id = '${remote['id'] ?? ''}';
    if (id.isEmpty) return;
    final i = campaigns.indexWhere((c) => c.id == localId);
    final json = {
      if (i >= 0) ...{
        'name': campaigns[i].name,
        'startDate': campaigns[i].startDate,
        'endDate': campaigns[i].endDate,
        'status': campaigns[i].status,
        'kind': campaigns[i].personal ? 'personnelle' : '',
      },
      ...remote,
      'id': id,
    };
    if (i >= 0) {
      campaigns[i] = Campaign.fromJson(json);
    }
    campaigns.removeWhere((c) =>
        c.id != id &&
        c.personal &&
        c.name.trim().toLowerCase() ==
            '${json['name'] ?? ''}'.trim().toLowerCase() &&
        _day(c.startDate) == _day('${json['startDate'] ?? ''}') &&
        _day(c.endDate) == _day('${json['endDate'] ?? ''}'));
    if (Get.isRegistered<SessionService>()) {
      Get.find<SessionService>().reconcileLocalId(localId, id);
    }
    await _persistSnapshotNow();
  }

  /// Met à jour la création encore en file. Création déjà partie (envoyée,
  /// ou réponse perdue) : la modification part à part, une fois l'id connu.
  Future<void> updateLocalCampaignOutbox(Campaign c,
      {bool statusChanged = false}) async {
    if (!Get.isRegistered<OutboxService>()) return;
    final outbox = Get.find<OutboxService>();
    final body = {
      'name': c.name,
      'startDate': c.startDate,
      'endDate': c.endDate,
    };
    final edited = await outbox.editQueuedCreate(c.id, {
      'localId': c.id,
      'startNow': c.status == 'en cours',
      'body': body,
    });
    if (edited) return;
    if (statusChanged) {
      await outbox.enqueueOrReplace(
        clientMutationId: 'me-campaign-status:${c.id}',
        entity: 'me_campaign',
        operation: 'status',
        payload: {
          'id': c.id,
          'name': c.name,
          'body': {'status': c.status},
        },
      );
    } else {
      await outbox.enqueueOrReplace(
        clientMutationId: 'me-campaign-update:${c.id}',
        entity: 'me_campaign',
        operation: 'update',
        payload: {'id': c.id, 'body': body},
      );
    }
    outbox.scheduleRetrySoon();
  }

  /// Renvoie `true` si le statut est gardé en file (hors ligne ou échec réseau).
  Future<bool> setCampaignStatus(Campaign c, String status) async {
    final i = campaigns.indexWhere((x) => x.id == c.id);
    if (i >= 0) {
      campaigns[i] = Campaign.fromJson({
        'id': c.id,
        'name': c.name,
        'startDate': c.startDate,
        'endDate': c.endDate,
        'status': status,
        'kind': c.personal ? 'personnelle' : '',
      });
    }
    await _persistSnapshotNow();
    if (c.id.startsWith('local:')) {
      await updateLocalCampaignOutbox(campaigns[i >= 0 ? i : 0],
          statusChanged: true);
      return appOffline;
    }
    final mutationId = 'me-campaign-status:${c.id}';
    if (Get.isRegistered<OutboxService>()) {
      await Get.find<OutboxService>().enqueueOrReplace(
        clientMutationId: mutationId,
        entity: 'me_campaign',
        operation: 'status',
        payload: {
          'id': c.id,
          'name': c.name,
          'body': {'status': status},
        },
      );
    }
    if (appOffline) {
      _retryOutboxSoon();
      return true;
    }
    if (Get.isRegistered<OutboxService>() &&
        await Get.find<OutboxService>().mutationHeldForAccount(mutationId)) {
      return true;
    }
    try {
      await _api.patchCampaignStatus(c.id, status);
      if (Get.isRegistered<OutboxService>()) {
        await Get.find<OutboxService>().markSent(mutationId);
      }
      return false;
    } on ApiException catch (e) {
      if (!e.isRetryable) rethrow;
      _retryOutboxSoon();
      return true;
    }
  }

  void _retryOutboxSoon() {
    if (!Get.isRegistered<OutboxService>()) return;
    Get.find<OutboxService>().scheduleRetrySoon();
  }

  /// Création directe sous le verrou de l'entrée (jamais en même temps que la
  /// file), après lecture de la liste serveur. `null` : rien n'est parti, la
  /// file reprendra.
  Future<Map<String, dynamic>?> _sendCreate(
      String mutationId, Future<Map<String, dynamic>> Function() post) async {
    if (!Get.isRegistered<OutboxService>()) return post();
    return Get.find<OutboxService>().sendCreateDirect(mutationId, post);
  }

  Future<void> patchFicheLocal(Map<String, dynamic> body) async {
    final before = Map<String, dynamic>.from(fiche);
    final missingBefore = ficheMissing.toList();
    fiche.addAll(body);
    ficheMissing.removeWhere(body.containsKey);
    await _persistSnapshotNow();
    final queued = Get.isRegistered<OutboxService>();
    if (queued) {
      await Get.find<OutboxService>().enqueueOrReplace(
        clientMutationId: 'me-producer',
        entity: 'me_producer',
        operation: 'update',
        payload: {'body': body},
      );
    }
    if (appOffline) return;
    if (queued &&
        await Get.find<OutboxService>().mutationHeldForAccount('me-producer')) {
      return;
    }
    try {
      // Après un envoi de la file en cours, avec toutes les saisies en attente.
      if (queued) {
        await Get.find<OutboxService>().sendOpen('me-producer', (open) async {
          await _api.patchMyProducer(open['body'] is Map
              ? Map<String, dynamic>.from(open['body'] as Map)
              : body);
        });
      } else {
        await _api.patchMyProducer(body);
      }
    } on ApiException catch (e) {
      // Refusée : la fiche reprend son état d'avant cette saisie.
      if (OutboxService.isRefusal(e)) {
        fiche.assignAll(before);
        ficheMissing.assignAll(missingBefore);
        await _persistSnapshotNow();
      }
      rethrow;
    }
    await loadFiche();
  }

  Future<void> _persistSnapshotNow() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      Map<String, dynamic> summary = {
        'producer': {
          'producerName': producerName.value,
          'producerId': producerId.value,
        },
        'expensesFcfa': expensesTotal.value,
        'salesFcfa': salesTotal.value,
        'salesPaidFcfa': salesPaid.value,
        'salesPending': salesPending.value,
        'salesRefused': salesRefused.value,
        'creditsBalanceFcfa': creditsBalance.value,
        'plotsCount': plotsCount.value,
        'plotsAreaHa': plotsAreaHa.value,
      };
      final existing = await prefs.getSealed(_kSnap);
      if (existing != null) {
        try {
          final m = jsonDecode(existing) as Map<String, dynamic>;
          if (m['summary'] is Map) {
            summary = {
              ...Map<String, dynamic>.from(m['summary'] as Map),
              ...summary,
            };
          }
        } catch (_) {
          // Snapshot précédent illisible : on garde le résumé courant.
        }
      }
      await prefs.setSealed(
          _kSnap,
          jsonEncode({
            'at': DateTime.now().toIso8601String(),
            'summary': summary,
            'expenses': [
              for (final e in expenses)
                {
                  'id': e.id,
                  'crop': e.crop,
                  'campaign': e.campaign,
                  'category': e.category,
                  'label': e.label,
                  'amountFcfa': e.amount,
                  'expenseDate': e.date,
                  'enteredByProducer': e.mine,
                  'plotCode': e.plotCode,
                },
            ],
            'sales': [
              for (final s in sales)
                {
                  'id': s.id,
                  'crop': s.crop,
                  'campaign': s.campaign,
                  'quantityKg': s.quantityKg,
                  'pricePerKgFcfa': s.pricePerKg,
                  'totalFcfa': s.total,
                  'paidFcfa': s.paid,
                  'paymentStatus': s.payment,
                  'buyer': s.buyer,
                  'channel': s.channel,
                  'saleDate': s.date,
                  'refusalReason': s.refusalReason,
                  'enteredByProducer': s.mine,
                  'validationStatus': switch (s.state) {
                    SaleState.pending => 'à valider',
                    SaleState.refused => 'refusée',
                    _ => 'validée',
                  },
                },
            ],
            'credits': [
              for (final c in credits)
                {
                  'id': c.id,
                  'purpose': c.purpose,
                  'amountFcfa': c.amount,
                  'ratePct': c.ratePct,
                  'rateProvided': c.rateProvided,
                  'totalDueFcfa': c.totalDue,
                  'dueProvided': c.dueProvided,
                  if (c.interestFcfa != null) 'interestFcfa': c.interestFcfa,
                  'repaidFcfa': c.repaid,
                  'grantedAt': c.grantedAt,
                  'nextDueAt': c.nextDueAt,
                  'status': c.status,
                  'schedule': [
                    for (final s in c.schedule)
                      {'dueDate': s.$1, 'amountFcfa': s.$2},
                  ],
                },
            ],
            'plans': [
              for (final p in plans)
                {
                  'id': p.id,
                  'campaign': p.campaign,
                  'campaignId': p.campaignId,
                  'status': p.status,
                  'notes': p.notes,
                  'campaignScope': p.personal ? 'personnelle' : '',
                  if (p.needsPeriod) 'needsPeriod': true,
                  'lines': [for (final l in p.lines) l.raw],
                },
            ],
            'campaigns': [
              for (final c in campaigns)
                {
                  'id': c.id,
                  'name': c.name,
                  'startDate': c.startDate,
                  'endDate': c.endDate,
                  'status': c.status,
                  'kind': c.personal ? 'personnelle' : '',
                },
            ],
            'fiche': Map<String, dynamic>.from(fiche),
            'ficheMissing': List<String>.from(ficheMissing),
            'notLinked': notLinked.value,
            'dossierStatus': dossierStatus.value,
            if (lastExpenseRefusalNotice.value != null)
              'lastExpenseRefusal': lastExpenseRefusalNotice.value!.toJson(),
            if (lastSaleRefusalNotice.value != null)
              'lastSaleRefusal': lastSaleRefusalNotice.value!.toJson(),
          }));
    } catch (e) {
      debugPrint('[ERROR][ProducerSpace._persistSnapshotNow] $e');
    }
  }
}
