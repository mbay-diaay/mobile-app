part of 'tech_field_pages.dart';

// ───────────────────────────── Prix du marché
// GET /commercial/prices/latest · GET /commercial/prices · POST · POST :id/cancel

const _priceUnits = {
  'kg': 'kg',
  'sac': 'sac',
  'caisse': 'caisse',
  'unite': 'unité'
};
const _commonProducts = [
  'Oignon',
  'Pomme de terre',
  'Tomate',
  'Chou',
  'Carotte',
  'Piment',
  'Aubergine',
  'Navet',
];

class TechPricesPage extends StatefulWidget {
  const TechPricesPage({super.key});

  @override
  State<TechPricesPage> createState() => _TechPricesPageState();
}

class _TechPricesPageState extends State<TechPricesPage> {
  List<Map<String, dynamic>> _latest = [];
  List<Map<String, dynamic>> _history = [];
  int _historyTotal = 0;
  String? _error;
  bool _loading = true;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final r = await Future.wait([
        _tech.latestPrices(),
        _tech.pricesPage(),
      ]);
      final page = r[1] as Map<String, dynamic>;
      _latest = r[0] as List<Map<String, dynamic>>;
      _history = [
        for (final e in (page['items'] as List? ?? const []))
          Map<String, dynamic>.from(e as Map)
      ];
      _historyTotal = _n(page['total']).toInt();
    } on ApiException catch (e) {
      _error = e.userMessage;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int get _thisMonth {
    final m = DateTime.now().toIso8601String().substring(0, 7);
    return _history
        .where((p) =>
            _s(p['observedAt']).startsWith(m) && p['cancelledAt'] == null)
        .length;
  }

  Future<void> _new() async {
    final product = TextEditingController();
    final market = TextEditingController();
    final price = TextEditingController();
    final note = TextEditingController();
    var unit = 'kg';
    var observedAt = _today();
    final markets = {
      for (final p in [..._latest, ..._history]) _s(p['market'])
    }..removeWhere((m) => m.isEmpty);
    final saved = await _sheet<bool>(
      title: 'Relever un prix',
      sub: 'Le prix vu aujourd\'hui sur le marché, pour la coopérative.',
      builder: (context, setState) {
        final ok = product.text.trim().isNotEmpty &&
            market.text.trim().isNotEmpty &&
            (int.tryParse(price.text) ?? 0) > 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Choices(
              label: 'Produit',
              options: _commonProducts,
              value: product.text,
              onChanged: (v) => setState(() => product.text = v),
            ),
            _Field(
              label: 'Autre produit',
              controller: product,
              hint: 'Saisir un produit',
              onChanged: (_) => setState(() {}),
            ),
            if (markets.isNotEmpty)
              _Choices(
                label: 'Marchés déjà suivis',
                options: markets.take(8).toList(),
                value: market.text,
                onChanged: (v) => setState(() => market.text = v),
              ),
            _Field(
              label: 'Marché',
              controller: market,
              hint: 'Ex. Thiaroye',
              onChanged: (_) => setState(() {}),
            ),
            _Choices(
              label: 'Unité',
              options: _priceUnits.values.toList(),
              value: _priceUnits[unit],
              onChanged: (v) => setState(() => unit =
                  _priceUnits.entries.firstWhere((e) => e.value == v).key),
            ),
            _Field(
              label: 'Prix',
              controller: price,
              hint: '0',
              keyboard: TextInputType.number,
              suffix: 'FCFA / ${_priceUnits[unit]}',
              big: true,
              onChanged: (_) => setState(() {}),
            ),
            _DateButton(
              label: 'Date du relevé',
              value: observedAt,
              onChanged: (v) => setState(() => observedAt = v),
            ),
            _Field(
              label: 'Note (facultatif)',
              controller: note,
              hint: 'Qualité, quantité sur le marché…',
              maxLines: 2,
            ),
            const SizedBox(height: 6),
            SwipeCta.dark(
              label: 'Glissez pour enregistrer',
              busyLabel: 'Enregistrement…',
              onConfirm: ok
                  ? () async {
                      try {
                        await _tech.createPrice({
                          if (_myScoopId().isNotEmpty) 'scoopId': _myScoopId(),
                          'product': product.text.trim(),
                          'market': market.text.trim(),
                          'unit': unit,
                          'priceFcfa': int.parse(price.text),
                          'observedAt': observedAt,
                          if (note.text.trim().isNotEmpty)
                            'note': note.text.trim(),
                        });
                        Get.back(result: true);
                      } on ApiException catch (e) {
                        _toastError(e);
                      }
                    }
                  : null,
            ),
          ],
        );
      },
    );
    _disposeLater([product, market, price, note]);
    if (saved == true) {
      _toastOk('Prix enregistré');
      await _load();
    }
  }

  Future<void> _cancel(Map<String, dynamic> p) async {
    final reason = await _askReason(
        title: 'Annuler ce relevé ?', confirm: 'Glissez pour annuler');
    if (reason == null) return;
    try {
      await _tech.cancelPrice(_s(p['id']), reason: reason);
      _toastOk('Relevé annulé');
      await _load();
    } on ApiException catch (e) {
      _toastError(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = {for (final p in _latest) _s(p['product'])}.length;
    return _ToolPage(
      title: 'Prix du marché',
      sub: 'Les derniers prix relevés et leur tendance.',
      onRefresh: _load,
      stats: [
        _HeadStat(_loading ? null : products, 'produits suivis', accent: true),
        _HeadStat(_loading ? null : _thisMonth, 'relevés ce mois'),
        _HeadStat(_loading ? null : _historyTotal, 'relevés au total'),
      ],
      children: [
        FadeSlideIn(
          offset: Offset.zero,
          child: SwipeCta.dark(
            label: 'Glissez pour relever un prix',
            icon: Symbols.sell_rounded,
            onConfirm: _new,
          ),
        ),
        const SizedBox(height: 18),
        _Tabs(
          labels: const ['Derniers prix', 'Historique'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        const SizedBox(height: 14),
        if (_loading)
          const _Loading()
        else if (_error != null)
          _Message(
            icon: Symbols.cloud_off_rounded,
            title: 'Impossible de charger les prix',
            sub: _error,
            error: true,
            actionLabel: 'Réessayer',
            onAction: _load,
          )
        else if (_tab == 0)
          ..._latestList()
        else
          ..._historyList(),
      ],
    );
  }

  List<Widget> _latestList() {
    if (_latest.isEmpty) {
      return const [
        _Message(
          icon: Symbols.storefront_rounded,
          title: 'Aucun prix relevé',
          sub: 'Relevez le premier prix sur votre marché.',
        ),
      ];
    }
    return [
      for (final (i, p) in _latest.indexed)
        FadeSlideIn(
          offset: Offset.zero,
          delay: Motion.stagger(i.clamp(0, 8), base: 60, step: 40),
          child: _Card(
            child: Row(children: [
              const IconTile(Symbols.storefront_rounded,
                  size: 48, radius: 16, bg: AppColors.sage, iconSize: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_s(p['product']),
                        style: jakarta(16,
                            weight: FontWeight.w800, color: AppColors.ink)),
                    const SizedBox(height: 2),
                    Text(
                        '${_s(p['market'])} · ${_date(p['observedAt'])} · ${_n(p['recordCount']).toInt()} relevé(s)',
                        style: jakarta(13, color: AppColors.muted)),
                  ],
                ),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(_int(_n(p['priceFcfa'])),
                    style: display(24, color: AppColors.ink, height: 1)),
                Text('FCFA / ${_priceUnits[_s(p['unit'])] ?? _s(p['unit'])}',
                    style: jakarta(11.5,
                        weight: FontWeight.w700, color: AppColors.muted)),
                const SizedBox(height: 4),
                _Trend(now: _n(p['priceFcfa']), before: p['previousPriceFcfa']),
              ]),
            ]),
          ),
        ),
    ];
  }

  List<Widget> _historyList() {
    if (_history.isEmpty) {
      return const [
        _Message(icon: Symbols.history_rounded, title: 'Aucun relevé'),
      ];
    }
    return [
      for (final (i, p) in _history.indexed)
        FadeSlideIn(
          offset: Offset.zero,
          delay: Motion.stagger(i.clamp(0, 8), base: 60, step: 40),
          child: _Card(
            onTap: p['cancelledAt'] == null ? () => _cancel(p) : null,
            child: _Row(
              icon: p['cancelledAt'] == null
                  ? Symbols.receipt_long_rounded
                  : Symbols.block_rounded,
              iconBg:
                  p['cancelledAt'] == null ? AppColors.sage : AppColors.redSoft,
              iconFg: p['cancelledAt'] == null
                  ? AppColors.forest
                  : AppColors.redInk,
              title:
                  '${_s(p['product'])} · ${_fcfa(_n(p['priceFcfa']))} / ${_priceUnits[_s(p['unit'])] ?? _s(p['unit'])}',
              sub: p['cancelledAt'] == null
                  ? '${_s(p['market'])} · ${_date(p['observedAt'])} · touchez pour annuler'
                  : 'Annulé : ${_s(p['cancelReason'])}',
            ),
          ),
        ),
    ];
  }
}

/// Flèche de tendance par rapport au relevé précédent.
class _Trend extends StatelessWidget {
  const _Trend({required this.now, required this.before});
  final num now;
  final dynamic before;

  @override
  Widget build(BuildContext context) {
    if (before == null) return const SizedBox.shrink();
    final b = _n(before);
    if (b == 0 || b == now) {
      return const _Pill('stable',
          bg: AppColors.sand,
          fg: AppColors.inkSoft,
          icon: Symbols.trending_flat_rounded);
    }
    final pct = ((now - b) / b * 100).round();
    final up = now > b;
    return _Pill('${up ? '+' : ''}$pct %',
        bg: up ? AppColors.sage : AppColors.redSoft,
        fg: up ? AppColors.forest : AppColors.redInk,
        icon: up ? Symbols.trending_up_rounded : Symbols.trending_down_rounded);
  }
}
