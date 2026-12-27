import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../services/account_service.dart';
import '../../services/api_client.dart';
import '../../services/offline.dart';
import '../../services/outbox_service.dart';
import '../../services/partial_patch.dart';
import '../../services/session_service.dart';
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
  String _first0 = '';
  String _last0 = '';
  String _phone0 = '';
  String _sex0 = '';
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
      _first0 = first.text;
      _last0 = last.text;
      _phone0 = phone.text;
      _sex0 = sex.value;
      try {
        prefs = await _acc.preferences();
      } catch (e) {
        debugPrint('[ERROR][AccountSettings.preferences] $e');
      }
      try {
        branding = await _acc.branding();
      } catch (e) {
        debugPrint('[ERROR][AccountSettings.branding] $e');
      }
      try {
        settings = await _acc.publicSettings();
      } catch (e) {
        debugPrint('[ERROR][AccountSettings.publicSettings] $e');
      }
    } on ApiException catch (e) {
      final me = Get.isRegistered<SessionService>()
          ? Get.find<SessionService>().profile.value
          : null;
      if (me != null) {
        final parts = me.name.trim().split(RegExp(r'\s+'));
        first.text = parts.isEmpty ? '' : parts.first;
        last.text = parts.length < 2 ? '' : parts.sublist(1).join(' ');
        phone.text = me.phone ?? '';
        sex.value = me.sex ?? '';
        _first0 = first.text;
        _last0 = last.text;
        _phone0 = phone.text;
        _sex0 = sex.value;
        error = null;
      } else {
        error = e.userMessage;
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _save() async {
    final body = <String, dynamic>{
      if (first.text.trim() != _first0.trim() && first.text.trim().isNotEmpty)
        'firstName': first.text.trim(),
      if (last.text.trim() != _last0.trim() && last.text.trim().isNotEmpty)
        'lastName': last.text.trim(),
      if (!isMaskedPhone(phone.text) &&
          phone.text.trim() != _phone0.trim() &&
          phone.text.trim().isNotEmpty)
        'phone': phone.text.trim(),
      if ((sex.value == 'F' || sex.value == 'H') && sex.value != _sex0)
        'sex': sex.value,
    };
    final prefBody = prefs != null
        ? {...prefs!, 'locale': prefs!['locale'] ?? 'fr'}
        : {'locale': 'fr'};
    final queued = Get.isRegistered<OutboxService>();
    try {
      if (queued) {
        final outbox = Get.find<OutboxService>();
        if (body.isNotEmpty) {
          await outbox.enqueueOrReplace(
            clientMutationId: 'profile-patch',
            entity: 'http',
            operation: 'patch',
            payload: {'method': 'PATCH', 'path': '/me', 'body': body},
          );
        }
        await outbox.enqueueOrReplace(
          clientMutationId: 'profile-prefs',
          entity: 'http',
          operation: 'put',
          payload: {
            'method': 'PUT',
            'path': '/users/me/preferences',
            'body': prefBody,
          },
        );
      }
      var kept = appOffline;
      if (!kept) {
        try {
          // Après un envoi de la file en cours, avec toutes les saisies en attente.
          if (queued) {
            final outbox = Get.find<OutboxService>();
            if (body.isNotEmpty) {
              await outbox.sendOpen('profile-patch', (open) async {
                await _acc.patchMe(open['body'] is Map
                    ? Map<String, dynamic>.from(open['body'] as Map)
                    : body);
              });
            }
            await outbox.sendOpen('profile-prefs', (open) async {
              await _acc.putPreferences(open['body'] is Map
                  ? Map<String, dynamic>.from(open['body'] as Map)
                  : prefBody);
            });
          } else {
            if (body.isNotEmpty) await _acc.patchMe(body);
            await _acc.putPreferences(prefBody);
          }
        } on ApiException catch (e) {
          if (!e.isRetryable) rethrow;
          kept = true;
        }
      }
      showToast(kept ? 'offline.kept'.tr : 'Profil enregistré',
          icon: Symbols.check_circle_rounded);
      if (!kept) await _load();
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

  Map<String, String> get _localeLabels => {
        'fr': 'locale.fr'.tr,
        'en': 'English',
        'wo': 'locale.wo'.tr,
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
          Text('profile.language'.tr,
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

    final custom = map['custom'];
    final customMap = custom is Map ? Map<String, dynamic>.from(custom) : null;
    final updatedAt = map['updatedAt'];
    final updatedBy = map['updatedBy'];

    return _SectionCard(
      title: 'Branding public',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Placeholder : logo non transmis (pas d’Image.network branding).
          Text('Logo',
              style:
                  jakarta(12, color: AppColors.muted, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          const _LogoPlaceholder(height: 56, dark: false),
          const SizedBox(height: 12),
          Text('Logo inversé',
              style:
                  jakarta(12, color: AppColors.muted, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          const _LogoPlaceholder(height: 48, dark: true),
          const SizedBox(height: 12),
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

/// Placeholder logo (hauteur stable) — en attendant transmission du logo.
class _LogoPlaceholder extends StatelessWidget {
  const _LogoPlaceholder({required this.height, required this.dark});

  final double height;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        height: height + 24,
        alignment: Alignment.center,
        color: dark ? AppColors.forest : AppColors.sage,
        padding: const EdgeInsets.all(12),
        child: Container(
          height: height,
          width: height * 1.6,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: dark
                ? AppColors.white(.12)
                : AppColors.forest.withValues(alpha: .08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: dark
                  ? AppColors.white(.35)
                  : AppColors.forest.withValues(alpha: .25),
            ),
          ),
          child: Text(
            'Logo',
            style: jakarta(
              13,
              weight: FontWeight.w700,
              color: dark ? AppColors.white(.85) : AppColors.forest,
            ),
          ),
        ),
      ),
    );
  }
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
