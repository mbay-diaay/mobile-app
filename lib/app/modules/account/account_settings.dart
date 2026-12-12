import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../services/account_service.dart';
import '../../services/api_client.dart';
import '../../services/api_config.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';

AccountService get _acc => Get.isRegistered<AccountService>()
    ? Get.find<AccountService>()
    : Get.put(AccountService(), permanent: true);

/// `PATCH /me` + préférences + aperçu branding / settings publics.
class AccountSettingsPage extends StatefulWidget {
  const AccountSettingsPage({super.key});

  @override
  State<AccountSettingsPage> createState() => _AccountSettingsPageState();
}

class _AccountSettingsPageState extends State<AccountSettingsPage> {
  final first = TextEditingController();
  final last = TextEditingController();
  final phone = TextEditingController();
  final sex = ''.obs;
  String? error;
  Map<String, dynamic>? prefs;
  Map<String, dynamic>? branding;
  Map<String, dynamic>? settings;
  bool loading = true;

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
      final me = await _acc.me();
      first.text = '${me['firstName'] ?? ''}';
      last.text = '${me['lastName'] ?? ''}';
      phone.text = '${me['phone'] ?? ''}';
      sex.value = '${me['sex'] ?? ''}';
      try {
        prefs = await _acc.preferences();
      } catch (_) {}
      try {
        branding = await _acc.branding();
      } catch (_) {}
      try {
        settings = await _acc.publicSettings();
      } catch (_) {}
    } on ApiException catch (e) {
      error = e.userMessage;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _save() async {
    try {
      await _acc.patchMe({
        if (first.text.trim().isNotEmpty) 'firstName': first.text.trim(),
        if (last.text.trim().isNotEmpty) 'lastName': last.text.trim(),
        if (phone.text.trim().isNotEmpty) 'phone': phone.text.trim(),
        if (sex.value == 'F' || sex.value == 'H') 'sex': sex.value,
      });
      if (prefs != null) {
        await _acc.putPreferences({
          ...prefs!,
          'locale': prefs!['locale'] ?? 'fr',
        });
      } else {
        await _acc.putPreferences({'locale': 'fr'});
      }
      showToast('Profil enregistré', icon: Symbols.check_circle_rounded);
      await _load();
    } on ApiException catch (e) {
      showToast(e.userMessage, icon: Symbols.error_rounded);
    }
  }

  @override
  void dispose() {
    first.dispose();
    last.dispose();
    phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        appBar: AppBar(
          title: Text('Mon compte', style: display(20)),
          backgroundColor: AppColors.cream,
          foregroundColor: AppColors.ink,
          elevation: 0,
        ),
        body: loading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.forest))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  if (error != null) ...[
                    Text(error!, style: jakarta(13, color: AppColors.coral)),
                    const SizedBox(height: 12),
                  ],
                  Text('Identité', style: jakarta(16, weight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  TextField(controller: first, decoration: _dec('Prénom')),
                  const SizedBox(height: 8),
                  TextField(controller: last, decoration: _dec('Nom')),
                  const SizedBox(height: 8),
                  TextField(controller: phone, decoration: _dec('Téléphone')),
                  const SizedBox(height: 8),
                  Obx(() => Row(children: [
                        for (final v in ['F', 'H'])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(v == 'F' ? 'Femme' : 'Homme'),
                              selected: sex.value == v,
                              onSelected: (_) => sex.value = v,
                            ),
                          ),
                      ])),
                  const SizedBox(height: 12),
                  SwipeCta(
                    label: 'Glissez pour enregistrer',
                    icon: Symbols.person_rounded,
                    onConfirm: _save,
                  ),
                  const SizedBox(height: 24),
                  _PreferencesSection(
                    prefs: prefs,
                    onLocaleChanged: (code) {
                      setState(() {
                        prefs = {...?prefs, 'locale': code};
                      });
                    },
                  ),
                  const SizedBox(height: 20),
                  _BrandingSection(branding: branding),
                  const SizedBox(height: 20),
                  _PublicSettingsSection(settings: settings),
                ],
              ),
      ),
    );
  }
}

InputDecoration _dec(String label) => InputDecoration(
      labelText: label,
      filled: true,
      fillColor: AppColors.sage,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    );

/// Carte section avec titre + contenu.
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: jakarta(16, weight: FontWeight.w800)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.sage),
          ),
          child: child,
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label,
                style: jakarta(12,
                    color: AppColors.muted, weight: FontWeight.w600)),
          ),
          Expanded(
            child: Text(value,
                style:
                    jakarta(13, weight: FontWeight.w600, color: AppColors.ink)),
          ),
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Icon(Symbols.info_rounded, size: 18, color: AppColors.muted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text,
              style: jakarta(13, color: AppColors.muted, height: 1.35)),
        ),
      ],
    );
  }
}

class _PreferencesSection extends StatelessWidget {
  const _PreferencesSection({
    required this.prefs,
    required this.onLocaleChanged,
  });

  final Map<String, dynamic>? prefs;
  final ValueChanged<String> onLocaleChanged;

  static const _localeLabels = {
    'fr': 'Français',
    'en': 'English',
    'wo': 'Wolof',
  };

  @override
  Widget build(BuildContext context) {
    final map = prefs ?? const <String, dynamic>{};
    final knownKeys = {
      'locale',
      'notifications',
      'notifySales',
      'notifyAlerts'
    };
    final hasUseful = map.entries.any((e) {
      if (e.value == null) return false;
      if (e.value is Map && (e.value as Map).isEmpty) return false;
      if (e.value is String && (e.value as String).trim().isEmpty) return false;
      return true;
    });

    if (!hasUseful) {
      return const _SectionCard(
        title: 'Préférences',
        child: _EmptyHint('Aucune préférence'),
      );
    }

    final locale = '${map['locale'] ?? 'fr'}';
    final notifications =
        map['notifications'] ?? map['notifySales'] ?? map['notifyAlerts'];

    return _SectionCard(
      title: 'Préférences',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Langue',
              style:
                  jakarta(12, color: AppColors.muted, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in _localeLabels.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: locale == entry.key,
                  onSelected: (_) => onLocaleChanged(entry.key),
                ),
            ],
          ),
          if (notifications is bool) ...[
            const SizedBox(height: 12),
            _InfoRow(
              label: 'Notifications',
              value: notifications ? 'Activées' : 'Désactivées',
            ),
          ],
          // Autres clés non structurées : libellé clair, jamais le Map brut.
          for (final e in map.entries)
            if (!knownKeys.contains(e.key) &&
                e.value != null &&
                '${e.value}'.trim().isNotEmpty)
              _InfoRow(
                label: _humanKey(e.key),
                value: _humanValue(e.value),
              ),
        ],
      ),
    );
  }
}

class _BrandingSection extends StatelessWidget {
  const _BrandingSection({required this.branding});

  final Map<String, dynamic>? branding;

  @override
  Widget build(BuildContext context) {
    final map = branding;
    if (map == null || map.isEmpty) {
      return const _SectionCard(
        title: 'Branding public',
        child: _EmptyHint('Aucun branding configuré'),
      );
    }

    final logoUrl = _asUrl(map['logoUrl']);
    final logoInverseUrl = _asUrl(map['logoInverseUrl']);
    final custom = map['custom'];
    final customMap = custom is Map ? Map<String, dynamic>.from(custom) : null;
    final updatedAt = map['updatedAt'];
    final updatedBy = map['updatedBy'];

    return _SectionCard(
      title: 'Branding public',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (logoUrl != null) ...[
            Text('Logo',
                style: jakarta(12,
                    color: AppColors.muted, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                color: AppColors.sage,
                padding: const EdgeInsets.all(12),
                child: Image.network(
                  logoUrl,
                  height: 56,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Row(
                    children: [
                      const Icon(Symbols.broken_image_rounded,
                          color: AppColors.muted, size: 22),
                      const SizedBox(width: 8),
                      Text('Logo indisponible',
                          style: jakarta(13, color: AppColors.muted)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ] else
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: _EmptyHint('Aucun logo'),
            ),
          if (logoInverseUrl != null) ...[
            Text('Logo inversé',
                style: jakarta(12,
                    color: AppColors.muted, weight: FontWeight.w600)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                color: AppColors.forest,
                padding: const EdgeInsets.all(12),
                child: Image.network(
                  logoInverseUrl,
                  height: 48,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => Text(
                      'Logo inversé indisponible',
                      style: jakarta(13, color: AppColors.white(.7))),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (customMap != null) ...[
            _InfoRow(
              label: 'Couleur perso.',
              value: (customMap['color'] == true) ? 'Oui' : 'Non',
            ),
            _InfoRow(
              label: 'Inverse',
              value: (customMap['inverse'] == true) ? 'Oui' : 'Non',
            ),
          ],
          _InfoRow(
            label: 'Mis à jour',
            value: updatedAt == null || '$updatedAt'.trim().isEmpty
                ? 'Jamais'
                : '$updatedAt',
          ),
          if (updatedBy != null && '$updatedBy'.trim().isNotEmpty)
            _InfoRow(label: 'Par', value: '$updatedBy'),
        ],
      ),
    );
  }
}

class _PublicSettingsSection extends StatelessWidget {
  const _PublicSettingsSection({required this.settings});

  final Map<String, dynamic>? settings;

  @override
  Widget build(BuildContext context) {
    final map = settings;
    if (map == null || map.isEmpty) {
      return const _SectionCard(
        title: 'Réglages publics',
        child: _EmptyHint('Aucun réglage public'),
      );
    }

    final siteGate = map['siteGate'];
    final portalLabel = siteGate == null || '$siteGate'.trim().isEmpty
        ? 'Portail : non configuré'
        : 'Portail : ${_humanValue(siteGate)}';

    final other = map.entries
        .where((e) => e.key != 'siteGate')
        .where((e) => e.value != null && '${e.value}'.trim().isNotEmpty)
        .toList();

    return _SectionCard(
      title: 'Réglages publics',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(portalLabel,
              style:
                  jakarta(13, weight: FontWeight.w600, color: AppColors.ink)),
          for (final e in other)
            _InfoRow(label: _humanKey(e.key), value: _humanValue(e.value)),
        ],
      ),
    );
  }
}

String? _asUrl(dynamic v) {
  if (v == null) return null;
  final s = '$v'.trim();
  if (s.isEmpty || s == 'null') return null;
  if (s.startsWith('/')) return ApiConfig.absolute(s);
  if (!s.startsWith('http://') && !s.startsWith('https://')) return null;
  return s;
}

String _humanKey(String key) {
  switch (key) {
    case 'locale':
      return 'Langue';
    case 'notifications':
      return 'Notifications';
    case 'notifySales':
      return 'Notif. ventes';
    case 'notifyAlerts':
      return 'Notif. alertes';
    case 'siteGate':
      return 'Portail';
    case 'logoUrl':
      return 'Logo';
    case 'logoInverseUrl':
      return 'Logo inversé';
    case 'updatedAt':
      return 'Mis à jour';
    case 'updatedBy':
      return 'Par';
    default:
      if (key.isEmpty) return key;
      return key[0].toUpperCase() + key.substring(1);
  }
}

String _humanValue(dynamic value) {
  if (value == null) return '—';
  if (value is bool) return value ? 'Oui' : 'Non';
  if (value is Map) {
    if (value.isEmpty) return '—';
    // Jamais afficher le Map.toString() brut.
    final parts = <String>[];
    value.forEach((k, v) {
      if (v == null) return;
      parts.add('${_humanKey('$k')} : ${_humanValue(v)}');
    });
    return parts.isEmpty ? '—' : parts.join(' · ');
  }
  if (value is List) {
    if (value.isEmpty) return '—';
    return value.map(_humanValue).join(', ');
  }
  final s = '$value'.trim();
  return s.isEmpty ? '—' : s;
}
