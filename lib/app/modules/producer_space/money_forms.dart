import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../services/api_client.dart';
import '../../services/network_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';
import 'money_tab.dart' show expenseIcon;
import 'space_data.dart';
import 'space_widgets.dart';

/// Cultures courantes des Niayes, proposées en plus de celles déjà saisies.
/// Cultures maraîchères les plus courantes (choix rapide dans les formulaires).
const commonCrops = [
  'Oignon',
  'Pomme de terre',
  'Carotte',
  'Chou',
  'Tomate',
  'Piment',
  'Aubergine',
  'Navet',
  'Poivron',
  'Laitue',
  'Patate douce',
  'Gombo',
];

ProducerSpace get _space => Get.isRegistered<ProducerSpace>()
    ? Get.find<ProducerSpace>()
    : Get.put(ProducerSpace());

// ── Charge ───────────────────────────────────────────────────────────────────

/// Noter une charge (`POST /me/expenses`) : enregistrée tout de suite.
class ExpenseFormView extends StatefulWidget {
  const ExpenseFormView({super.key});

  @override
  State<ExpenseFormView> createState() => _ExpenseFormViewState();
}

class _ExpenseFormViewState extends State<ExpenseFormView> {
  String? _category;
  String? _crop;
  String? _campaign = _space.currentCampaign?.name;
  DateTime _date = DateTime.now();
  final _amount = TextEditingController();
  final _label = TextEditingController();
  bool _busy = false;
  String? _error;
  late final Map _args = (Get.arguments as Map?) ?? const {};
  late final String _plotCode = '${_args['plotCode'] ?? ''}'.trim();
  late final String _plotId = '${_args['plotId'] ?? ''}'.trim();
  late final String _plotClientId = '${_args['plotClientId'] ?? ''}'.trim();

  @override
  void initState() {
    super.initState();
    final restore = _args['restore'];
    if (restore is Map) {
      final crop = '${restore['crop'] ?? ''}'.trim();
      if (crop.isNotEmpty) _crop = crop;
      final category = '${restore['category'] ?? ''}'.trim();
      if (category.isNotEmpty) _category = category;
      final campaign = '${restore['campaign'] ?? ''}'.trim();
      if (campaign.isNotEmpty) _campaign = campaign;
      final amount = restore['amountFcfa'];
      if (amount != null) _amount.text = '$amount';
      _label.text = '${restore['label'] ?? ''}';
      final date = DateTime.tryParse('${restore['expenseDate'] ?? ''}');
      if (date != null) _date = date;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _label.dispose();
    super.dispose();
  }

  int get _value =>
      int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), '')) ?? 0;

  String? get _problem {
    if (_category == null) return 'Choisissez le type de dépense.';
    if (_crop == null || _crop!.trim().isEmpty) return 'Choisissez la culture.';
    if (_value <= 0) return 'Indiquez le montant.';
    return null;
  }

  Future<void> _save() async {
    if (_busy || _problem != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _space.addExpense({
        'crop': _crop!.trim(),
        if (_campaign != null && _campaign!.isNotEmpty) 'campaign': _campaign,
        'category': _category,
        'label': _label.text.trim().isEmpty
            ? expenseCategoryLabel(_category!)
            : _label.text.trim(),
        'amountFcfa': _value,
        'expenseDate': isoDay(_date),
        if (_plotCode.isNotEmpty) 'plotCode': _plotCode,
        if (_plotClientId.isNotEmpty) 'plotClientId': _plotClientId,
        if (_plotId.isNotEmpty) 'plotId': _plotId,
      });
      HapticFeedback.mediumImpact();
      Get.back();
      showToast(
          Get.find<NetworkService>().online.value
              ? 'Charge enregistrée, ${fcfa(_value)}'
              : 'offline.kept'.tr,
          icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.userMessage;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SpaceFormScaffold(
        title: 'Noter une charge',
        sub: _plotCode.isEmpty
            ? 'Enregistrée tout de suite dans vos totaux.'
            : 'prod.money.expenseLinkedPlot'.trParams({'plot': _plotCode}),
        fields: [
          if (_plotCode.isNotEmpty) ...[
            FormCaption('prod.money.plot'.tr),
            Text(_plotCode, style: jakarta(15, weight: FontWeight.w800)),
            const SizedBox(height: 8),
          ],
          const FormCaption('Combien ?'),
          _AmountField(controller: _amount, onChanged: () => setState(() {})),
          const FormCaption('Pour quoi ?'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in expenseCategories)
              FormChoice(
                label: expenseCategoryLabel(c),
                icon: expenseIcon(c),
                on: _category == c,
                onTap: () => setState(() => _category = c),
              ),
          ]),
          const SizedBox(height: 12),
          FormTextBox(
            controller: _label,
            hint: 'Détail (ex. Engrais NPK, 2 sacs)',
            onChanged: () => setState(() {}),
          ),
          const FormCaption('Quelle culture ?'),
          _CropPicker(
              value: _crop, onChanged: (c) => setState(() => _crop = c)),
          const FormCaption('Quand ?'),
          FormDatePicker(
              value: _date, onChanged: (d) => setState(() => _date = d)),
          if (_space.campaigns.isNotEmpty) ...[
            const FormCaption('Période'),
            _CampaignPicker(
                value: _campaign,
                onChanged: (c) => setState(() => _campaign = c)),
          ],
        ],
        error: _error,
        problem: _problem,
        busy: _busy,
        cta: 'Glissez pour enregistrer',
        onConfirm: _save,
      );
}

// ── Vente ────────────────────────────────────────────────────────────────────

/// Déclarer une vente (`POST /me/sales`) : « à valider » par la coopérative.
class SaleFormView extends StatefulWidget {
  const SaleFormView({super.key});

  @override
  State<SaleFormView> createState() => _SaleFormViewState();
}

class _SaleFormViewState extends State<SaleFormView> {
  String? _crop;
  String? _campaign = _space.currentCampaign?.name;
  String _channel = 'local';
  DateTime _date = DateTime.now();
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _paid = TextEditingController();
  final _buyer = TextEditingController();
  bool _paidAll = true;
  bool _busy = false;
  String? _error;
  String _replaceSaleId = '';

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    final restore = args is Map ? args['restore'] : null;
    if (restore is! Map) return;
    final crop = '${restore['crop'] ?? ''}'.trim();
    if (crop.isNotEmpty) _crop = crop;
    final campaign = '${restore['campaign'] ?? ''}'.trim();
    if (campaign.isNotEmpty) _campaign = campaign;
    final qty = restore['quantityKg'];
    if (qty != null) _qty.text = '$qty';
    final price = restore['pricePerKgFcfa'];
    if (price != null) _price.text = '$price';
    final buyer = '${restore['buyer'] ?? ''}'.trim();
    if (buyer.isNotEmpty) _buyer.text = buyer;
    final channel = '${restore['channel'] ?? ''}'.trim();
    if (channel.isNotEmpty) _channel = channel;
    final date = DateTime.tryParse('${restore['saleDate'] ?? ''}');
    if (date != null) _date = date;
    _replaceSaleId = '${restore['saleId'] ?? ''}'.trim();
    // Reprendre « Pas tout » et le montant déjà reçu, sans le recalculer.
    if (restore.containsKey('paidFcfa')) {
      final paid = int.tryParse(
              '${restore['paidFcfa']}'.replaceAll(RegExp(r'\D'), '')) ??
          0;
      final kg =
          double.tryParse(_qty.text.replaceAll(' ', '').replaceAll(',', '.')) ??
              0;
      final unit = int.tryParse(_price.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
      final total = (kg * unit).round();
      if (paid < total) {
        _paidAll = false;
        _paid.text = '$paid';
      }
    }
  }

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    _paid.dispose();
    _buyer.dispose();
    super.dispose();
  }

  double get _kg =>
      double.tryParse(_qty.text.replaceAll(' ', '').replaceAll(',', '.')) ?? 0;
  int get _pricePerKg =>
      int.tryParse(_price.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
  int get _total => (_kg * _pricePerKg).round();
  int get _paidValue => _paidAll
      ? _total
      : (int.tryParse(_paid.text.replaceAll(RegExp(r'\D'), '')) ?? 0);

  String? get _problem {
    if (_crop == null || _crop!.trim().isEmpty) return 'Choisissez la culture.';
    if (_kg <= 0) return 'Indiquez la quantité vendue.';
    if (_pricePerKg <= 0) return 'Indiquez le prix au kilo.';
    if (_paidValue > _total) return 'Le montant payé dépasse le total.';
    return null;
  }

  Future<void> _save() async {
    if (_busy || _problem != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _space.addSale({
        'crop': _crop!.trim(),
        if (_campaign != null && _campaign!.isNotEmpty) 'campaign': _campaign,
        'quantityKg': _kg,
        'pricePerKgFcfa': _pricePerKg,
        'paidFcfa': _paidValue,
        if (_buyer.text.trim().isNotEmpty) 'buyer': _buyer.text.trim(),
        'channel': _channel,
        'saleDate': isoDay(_date),
        if (_replaceSaleId.isNotEmpty) 'replaceSaleId': _replaceSaleId,
      });
      HapticFeedback.mediumImpact();
      Get.back();
      final keptOnPhone = _space.sales.any(
          (s) => s.id.startsWith('local:') && s.state != SaleState.refused);
      final offline = Get.isRegistered<NetworkService>() &&
          !Get.find<NetworkService>().online.value;
      showToast(
          offline || keptOnPhone
              ? 'Gardée sur le téléphone, envoi dès que possible'
              : 'Vente envoyée à votre coopérative pour validation',
          icon: Symbols.check_circle_rounded);
    } on ApiException catch (e) {
      if (mounted) {
        // Formulaire resté ouvert : le prochain envoi remplace la vente refusée.
        final refusedId =
            '${_space.lastSaleRefusalNotice.value?.body['saleId'] ?? ''}'
                .trim();
        if (refusedId.isNotEmpty) _replaceSaleId = refusedId;
        setState(() {
          _error = e.userMessage;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SpaceFormScaffold(
        title: 'Déclarer une vente',
        sub: 'Votre coopérative la valide, puis elle compte dans vos totaux.',
        fields: [
          const FormCaption('Quelle culture ?'),
          _CropPicker(
              value: _crop, onChanged: (c) => setState(() => _crop = c)),
          const FormCaption('Quantité et prix'),
          Row(children: [
            Expanded(
              child: FormNumberBox(
                controller: _qty,
                label: 'Quantité',
                unit: 'kg',
                decimal: true,
                onChanged: () => setState(() {}),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FormNumberBox(
                controller: _price,
                label: 'Prix au kilo',
                unit: 'F',
                onChanged: () => setState(() {}),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          AnimatedContainer(
            duration: Motion.medium,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: _total > 0 ? AppColors.forest : AppColors.sand,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(children: [
              Expanded(
                child: Text('Total de la vente',
                    style: jakarta(15,
                        weight: FontWeight.w700,
                        color: _total > 0
                            ? AppColors.white(.8)
                            : AppColors.muted)),
              ),
              AnimatedSwitcher(
                duration: Motion.fast,
                child: Text(fcfa(_total),
                    key: ValueKey(_total),
                    style: display(26,
                        color: _total > 0 ? AppColors.lime : AppColors.muted)),
              ),
            ]),
          ),
          const FormCaption('Paiement'),
          Row(children: [
            Expanded(
              child: FormChoice(
                label: 'Tout payé',
                icon: Symbols.check_circle_rounded,
                on: _paidAll,
                onTap: () => setState(() => _paidAll = true),
                expand: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FormChoice(
                label: 'Pas tout',
                icon: Symbols.hourglass_top_rounded,
                on: !_paidAll,
                onTap: () => setState(() => _paidAll = false),
                expand: true,
              ),
            ),
          ]),
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.smooth,
            child: _paidAll
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: FormNumberBox(
                      controller: _paid,
                      label: 'Déjà reçu',
                      unit: 'F',
                      onChanged: () => setState(() {}),
                    ),
                  ),
          ),
          const FormCaption('Acheteur et circuit'),
          FormTextBox(
            controller: _buyer,
            hint: 'Acheteur (ex. Bana-bana Thiaroye)',
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in saleChannels)
              FormChoice(
                label: saleChannelLabel(c),
                on: _channel == c,
                onTap: () => setState(() => _channel = c),
              ),
          ]),
          const FormCaption('Date de la vente'),
          FormDatePicker(
              value: _date, onChanged: (d) => setState(() => _date = d)),
          if (_space.campaigns.isNotEmpty) ...[
            const FormCaption('Période'),
            _CampaignPicker(
                value: _campaign,
                onChanged: (c) => setState(() => _campaign = c)),
          ],
        ],
        error: _error,
        problem: _problem,
        busy: _busy,
        cta: 'Glissez pour déclarer',
        onConfirm: _save,
      );
}

// ── Briques communes ─────────────────────────────────────────────────────────

class SpaceFormScaffold extends StatelessWidget {
  const SpaceFormScaffold({
    super.key,
    required this.title,
    required this.sub,
    required this.fields,
    required this.error,
    required this.problem,
    required this.busy,
    required this.cta,
    required this.onConfirm,
  });

  final String title, sub, cta;
  final List<Widget> fields;
  final String? error, problem;
  final bool busy;
  final Future<void> Function() onConfirm;

  @override
  Widget build(BuildContext context) => StatusBarStyle(
        dark: true,
        child: Scaffold(
          backgroundColor: AppColors.cream,
          body: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: Column(children: [
              DarkHeader(
                padding: const EdgeInsets.fromLTRB(16, 6, 20, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Pressable(
                      onTap: Get.back,
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppColors.white(.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Sym(Symbols.close_rounded,
                            size: 22, color: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(title, style: display(28, color: Colors.white)),
                    const SizedBox(height: 4),
                    Text(sub,
                        style: jakarta(14,
                            weight: FontWeight.w500,
                            color: AppColors.white(.75))),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  physics: const BouncingScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                      16, 4, 16, 28 + MediaQuery.paddingOf(context).bottom),
                  children: [
                    ...fields,
                    if (error != null) ...[
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.redSoft,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(error!,
                            style: jakarta(14,
                                weight: FontWeight.w700,
                                color: AppColors.redInk)),
                      ),
                    ],
                    const SizedBox(height: 26),
                    SwipeCta.dark(
                      label: cta,
                      busyLabel: 'Envoi…',
                      onConfirm: problem == null && !busy ? onConfirm : null,
                    ),
                    if (problem != null) ...[
                      const SizedBox(height: 8),
                      Text(problem!,
                          textAlign: TextAlign.center,
                          style: jakarta(13,
                              weight: FontWeight.w600, color: AppColors.muted)),
                    ],
                  ],
                ),
              ),
            ]),
          ),
        ),
      );
}

class FormCaption extends StatelessWidget {
  const FormCaption(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Text(text,
            style: jakarta(17, weight: FontWeight.w800, color: AppColors.ink)),
      );
}

/// Montant en très grand, clavier numérique, espaces des milliers.
class _AmountField extends StatelessWidget {
  const _AmountField({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10),
                _ThousandsFormatter(),
              ],
              style: display(38, color: AppColors.ink),
              decoration: InputDecoration(
                border: InputBorder.none,
                hintText: '0',
                hintStyle: display(38, color: AppColors.faint),
              ),
              onChanged: (_) => onChanged(),
            ),
          ),
          Text('FCFA',
              style:
                  jakarta(16, weight: FontWeight.w800, color: AppColors.muted)),
        ]),
      );
}

class _ThousandsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final f = fcfa(int.parse(digits), unit: false);
    return TextEditingValue(
        text: f, selection: TextSelection.collapsed(offset: f.length));
  }
}

class FormNumberBox extends StatelessWidget {
  const FormNumberBox({
    super.key,
    required this.controller,
    required this.label,
    required this.unit,
    required this.onChanged,
    this.decimal = false,
  });

  final TextEditingController controller;
  final String label, unit;
  final VoidCallback onChanged;
  final bool decimal;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: jakarta(12.5,
                    weight: FontWeight.w700, color: AppColors.muted)),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  keyboardType:
                      TextInputType.numberWithOptions(decimal: decimal),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                        RegExp(decimal ? r'[0-9.,]' : r'[0-9]')),
                    LengthLimitingTextInputFormatter(9),
                  ],
                  style: display(24, color: AppColors.ink),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: '0',
                    hintStyle: display(24, color: AppColors.faint),
                  ),
                  onChanged: (_) => onChanged(),
                ),
              ),
              Text(unit,
                  style: jakarta(15,
                      weight: FontWeight.w800, color: AppColors.muted)),
            ]),
          ],
        ),
      );
}

/// Champ avec libellé au-dessus (même dessin que [FormNumberBox]) pour du texte,
/// une date, un téléphone…
class FormInputBox extends StatelessWidget {
  const FormInputBox({
    super.key,
    required this.controller,
    required this.label,
    this.hint = '',
    this.unit,
    this.keyboard,
    this.formatters,
    this.caps = TextCapitalization.none,
    this.onChanged,
    this.error = false,
    this.trailing,
    this.monoFont = false,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String label, hint;
  final String? unit;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final TextCapitalization caps;
  final ValueChanged<String>? onChanged;
  final bool error, monoFont, autofocus;

  /// Élément à droite (ex. icône calendrier).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final style = monoFont
        ? mono(18, weight: FontWeight.w700, color: AppColors.ink)
        : jakarta(17, weight: FontWeight.w700, color: AppColors.ink);
    return AnimatedContainer(
      duration: Motion.fast,
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 6),
      decoration: BoxDecoration(
        color: error ? AppColors.redSoft : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: error ? Border.all(color: AppColors.redInk, width: 1.5) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: jakarta(12.5,
                  weight: FontWeight.w700,
                  color: error ? AppColors.redInk : AppColors.muted)),
          Row(children: [
            Expanded(
              child: TextField(
                controller: controller,
                autofocus: autofocus,
                keyboardType: keyboard,
                inputFormatters: formatters,
                textCapitalization: caps,
                style: style,
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: hint,
                  hintStyle: style.copyWith(color: AppColors.faint),
                ),
                onChanged: onChanged,
              ),
            ),
            if (unit != null)
              Text(unit!,
                  style: jakarta(15,
                      weight: FontWeight.w800, color: AppColors.muted)),
            if (trailing != null) trailing!,
          ]),
        ],
      ),
    );
  }
}

class FormTextBox extends StatelessWidget {
  const FormTextBox(
      {super.key,
      required this.controller,
      required this.hint,
      required this.onChanged});
  final TextEditingController controller;
  final String hint;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: TextField(
          controller: controller,
          textCapitalization: TextCapitalization.sentences,
          style: jakarta(16, weight: FontWeight.w600, color: AppColors.ink),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: hint,
            hintStyle: jakarta(15, color: AppColors.faint),
          ),
          onChanged: (_) => onChanged(),
        ),
      );
}

class FormChoice extends StatelessWidget {
  const FormChoice({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
    this.icon,
    this.expand = false,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;
  final IconData? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: Motion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: on ? AppColors.forest : Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Sym(icon!,
                    size: 19, color: on ? AppColors.lime : AppColors.forest),
                const SizedBox(width: 7),
              ],
              Flexible(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: jakarta(14.5,
                        weight: FontWeight.w700,
                        color: on ? Colors.white : AppColors.ink)),
              ),
            ],
          ),
        ),
      );
}

/// Cultures : déjà saisies d'abord, puis les courantes, puis « Autre ».
class _CropPicker extends StatelessWidget {
  const _CropPicker({required this.value, required this.onChanged});
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final known = _space.knownCrops;
    final all = [
      ...known,
      for (final c in commonCrops)
        if (!known.any((k) => k.toLowerCase() == c.toLowerCase())) c,
    ];
    final custom = value != null && !all.contains(value);
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final c in all)
        FormChoice(
            label: cropLabel(c), on: value == c, onTap: () => onChanged(c)),
      FormChoice(
        label: custom ? value! : 'Autre…',
        icon: Symbols.edit_rounded,
        on: custom,
        onTap: () async {
          final r = await _askText('Quelle culture ?', 'Ex. Fraise');
          if (r != null && r.trim().isNotEmpty) onChanged(r.trim());
        },
      ),
    ]);
  }
}

Future<String?> _askText(String title, String hint) {
  final c = TextEditingController();
  return Get.bottomSheet<String>(
    SpaceSheet(children: [
      Text(title, style: display(24, color: AppColors.ink)),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          style: jakarta(17, weight: FontWeight.w700, color: AppColors.ink),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: hint,
            hintStyle: jakarta(16, color: AppColors.faint),
          ),
          onSubmitted: (v) => Get.back(result: v),
        ),
      ),
      const SizedBox(height: 14),
      Pressable(
        onTap: () => Get.back(result: c.text),
        child: Container(
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.forest,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text('Valider',
              style:
                  jakarta(16, weight: FontWeight.w800, color: AppColors.lime)),
        ),
      ),
    ]),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
  );
}

/// Date : les 21 derniers jours en pastilles défilantes.
/// Largeur selon le libellé (Aujourd'hui, Hier, Tey…) pour ne rien couper.
class FormDatePicker extends StatelessWidget {
  const FormDatePicker(
      {super.key, required this.value, required this.onChanged});
  final DateTime value;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = [
      for (var i = 0; i < 21; i++) today.subtract(Duration(days: i))
    ];
    bool same(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;
    // Hauteur de base 86, agrandie avec la police (accessibilité).
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final height = 86.0 * (scale < 1 ? 1.0 : scale);
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: days.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final d = days[i];
          final on = same(d, value);
          return Pressable(
            onTap: () {
              HapticFeedback.selectionClick();
              onChanged(d);
            },
            child: AnimatedContainer(
              duration: Motion.fast,
              constraints: const BoxConstraints(minWidth: 66),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: on ? AppColors.forest : Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                      i == 0
                          ? 'date.today'.tr
                          : (i == 1
                              ? 'date.yesterday'.tr
                              : weekDays[d.weekday - 1]),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: jakarta(12.5,
                          weight: FontWeight.w700,
                          color: on ? AppColors.lime : AppColors.muted)),
                  Text('${d.day}',
                      maxLines: 1,
                      style: display(24,
                          color: on ? Colors.white : AppColors.ink)),
                  Text(localizedMonthShort(d.month),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: jakarta(12,
                          color: on ? AppColors.white(.7) : AppColors.muted)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _CampaignPicker extends StatelessWidget {
  const _CampaignPicker({required this.value, required this.onChanged});
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 8, runSpacing: 8, children: [
        FormChoice(
            label: 'Aucune', on: value == null, onTap: () => onChanged(null)),
        for (final c in _space.campaigns)
          FormChoice(
            label: c.name,
            icon: c.personal ? Symbols.person_rounded : Symbols.groups_rounded,
            on: value == c.name,
            onTap: () => onChanged(c.name),
          ),
      ]);
}

/// 8 chiffres → JJ/MM/AAAA : les « / » s'ajoutent tout seuls.
class SlashDateFormatter extends TextInputFormatter {
  const SlashDateFormatter();

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final b = StringBuffer();
    for (var i = 0; i < digits.length && i < 8; i++) {
      if (i == 2 || i == 4) b.write('/');
      b.write(digits[i]);
    }
    final text = b.toString();
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
