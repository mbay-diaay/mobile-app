import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../services/account_service.dart';
import '../../services/api_client.dart';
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
                padding: const EdgeInsets.all(16),
                children: [
                  if (error != null)
                    Text(error!, style: jakarta(13, color: AppColors.coral)),
                  Text('Identité', style: jakarta(16, weight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  TextField(
                      controller: first, decoration: _dec('Prénom')),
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
                  const SizedBox(height: 20),
                  Text('Préférences',
                      style: jakarta(16, weight: FontWeight.w800)),
                  Text('${prefs ?? '—'}', style: mono(11)),
                  const SizedBox(height: 12),
                  Text('Branding public',
                      style: jakarta(16, weight: FontWeight.w800)),
                  Text('${branding ?? '—'}', style: mono(11)),
                  const SizedBox(height: 12),
                  Text('Réglages publics',
                      style: jakarta(16, weight: FontWeight.w800)),
                  Text('${settings ?? '—'}', style: mono(11)),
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
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none),
    );
