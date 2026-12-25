import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../data/crop_catalog.dart';
import '../../services/offline.dart';
import '../../services/producer_me_service.dart';
import '../producer_space/space_data.dart';
import '../../widgets/animations.dart';
import '../../widgets/choice_sheet.dart';

export '../../data/crop_cycle.dart'
    show harvestMonthsForCrop, estimateHarvestDate, addCalendarMonths;

/// Décoration de champ producteur — pas de label flottant moche sur fond rempli.
InputDecoration producerFieldDecoration(
  String hint, {
  String? helperText,
  Widget? suffixIcon,
}) =>
    InputDecoration(
      hintText: hint,
      helperText: helperText,
      filled: true,
      fillColor: AppColors.sage,
      floatingLabelBehavior: FloatingLabelBehavior.never,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.forest, width: 1.5),
      ),
      suffixIcon: suffixIcon,
    );

String formatProducerDate(DateTime d) {
  const months = [
    'janv.',
    'févr.',
    'mars',
    'avr.',
    'mai',
    'juin',
    'juil.',
    'août',
    'sept.',
    'oct.',
    'nov.',
    'déc.',
  ];
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String isoMonth(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

/// Extrait les noms de cultures depuis les plans `/me/plans`.
List<String> cropsFromPlans(List<Map<String, dynamic>> plans) {
  final seen = <String>{};
  final out = <String>[];
  void add(String raw) {
    final crop = raw.trim();
    if (crop.isEmpty) return;
    final key = crop.toLowerCase();
    if (!seen.add(key)) return;
    out.add(crop);
  }

  for (final p in plans) {
    final lines = p['lines'];
    if (lines is List && lines.isNotEmpty) {
      for (final line in lines) {
        if (line is! Map) continue;
        add('${line['crop'] ?? line['culture'] ?? line['name'] ?? ''}');
      }
    } else {
      add('${p['crop'] ?? p['culture'] ?? p['name'] ?? ''}');
    }
  }
  out.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return out;
}

Future<List<String>> _localCropOptions() async {
  final space = Get.isRegistered<ProducerSpace>()
      ? Get.find<ProducerSpace>()
      : Get.put(ProducerSpace());
  if (!space.loadedOnce.value) await space.load();
  return cropsFromPlans([
    for (final p in space.plans)
      {
        'lines': [for (final l in p.lines) l.raw],
      },
  ]);
}

Future<List<String>> loadProducerCropOptions() async {
  if (appOffline) {
    final local = await _localCropOptions();
    if (local.isNotEmpty) return local;
    return [for (final c in CropCatalog.all) c.name];
  }
  try {
    final svc = Get.isRegistered<ProducerMeService>()
        ? Get.find<ProducerMeService>()
        : Get.put(ProducerMeService(), permanent: true);
    final plans = await svc.plans().timeout(const Duration(seconds: 10));
    final fromPlans = cropsFromPlans(plans);
    if (fromPlans.isNotEmpty) return fromPlans;
  } catch (_) {
    final local = await _localCropOptions();
    if (local.isNotEmpty) return local;
  }
  return [for (final c in CropCatalog.all) c.name];
}

const _otherCropId = '__other__';

/// Sélecteur culture : plans enregistrés + « Autre / ajouter ».
class ProducerCropPicker extends StatefulWidget {
  const ProducerCropPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'Culture',
    this.options,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String label;
  final List<String>? options;

  @override
  State<ProducerCropPicker> createState() => _ProducerCropPickerState();
}

class _ProducerCropPickerState extends State<ProducerCropPicker> {
  List<String> _options = const [];
  bool _loading = true;
  bool _customMode = false;
  late final TextEditingController _custom;

  @override
  void initState() {
    super.initState();
    _custom = TextEditingController(
      text: widget.value.isEmpty ? '' : widget.value,
    );
    _boot();
  }

  @override
  void didUpdateWidget(covariant ProducerCropPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value &&
        widget.value != _custom.text &&
        !_customMode) {
      _custom.text = widget.value;
    }
  }

  Future<void> _boot() async {
    final opts = widget.options ?? await loadProducerCropOptions();
    if (!mounted) return;
    final current = widget.value.trim();
    final known = current.isNotEmpty &&
        opts.any((o) => o.toLowerCase() == current.toLowerCase());
    setState(() {
      _options = opts;
      _loading = false;
      _customMode = current.isNotEmpty && !known;
      if (_customMode) _custom.text = current;
    });
  }

  Future<void> _openSheet() async {
    final items = <ChoiceItem>[
      for (final o in _options) ChoiceItem(id: o, label: o),
      const ChoiceItem(
        id: _otherCropId,
        label: 'Autre / ajouter',
        subtitle: 'Saisir une culture librement',
      ),
    ];
    final picked = await showChoiceSheet(
      title: widget.label,
      selectedId: _customMode
          ? _otherCropId
          : (widget.value.isEmpty ? null : widget.value),
      items: items,
      emptyHint: 'Aucune culture enregistrée pour l’instant.',
    );
    if (picked == null || !mounted) return;
    if (picked == _otherCropId) {
      setState(() => _customMode = true);
      widget.onChanged(_custom.text.trim());
      return;
    }
    setState(() {
      _customMode = false;
      _custom.text = picked;
    });
    widget.onChanged(picked);
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.value.trim();
    final display = selected.isEmpty ? null : '${widget.label} · $selected';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (display != null) ...[
          Text(display,
              style: jakarta(12,
                  weight: FontWeight.w700, color: AppColors.forest)),
          const SizedBox(height: 6),
        ],
        if (_customMode) ...[
          TextField(
            controller: _custom,
            textCapitalization: TextCapitalization.sentences,
            decoration: producerFieldDecoration(
              'Nom de la culture',
              suffixIcon: IconButton(
                onPressed: _loading ? null : _openSheet,
                icon: const Icon(Symbols.arrow_drop_down_rounded),
              ),
            ),
            onChanged: widget.onChanged,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _loading ? null : _openSheet,
              child: Text('Choisir dans la liste',
                  style: jakarta(12,
                      weight: FontWeight.w700, color: AppColors.forest)),
            ),
          ),
        ] else
          Pressable(
            onTap: _loading ? () {} : _openSheet,
            child: InputDecorator(
              isEmpty: selected.isEmpty,
              decoration: producerFieldDecoration(
                widget.label,
                suffixIcon: _loading
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.forest,
                          ),
                        ),
                      )
                    : const Icon(Symbols.arrow_drop_down_rounded),
              ),
              child: Text(
                selected.isEmpty ? widget.label : selected,
                style: jakarta(
                  15,
                  weight: selected.isEmpty ? FontWeight.w500 : FontWeight.w700,
                  color: selected.isEmpty ? AppColors.muted : AppColors.ink,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Wrapper timeout utilitaire pour les écrans `/me/*`.
Future<T?> withProducerTimeout<T>(
  Future<T> future, {
  Duration timeout = const Duration(seconds: 12),
}) async {
  try {
    return await future.timeout(timeout);
  } catch (_) {
    return null;
  }
}
