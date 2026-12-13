import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/i18n/messages_fr.dart';
import 'package:mbay_diaay/app/i18n/messages_wo.dart';

void main() {
  test('messagesWo couvre toutes les clés FR', () {
    final missing = messagesFr.keys.where((k) => !messagesWo.containsKey(k));
    expect(missing, isEmpty,
        reason: 'Clés FR absentes de WO (fallback inclus) : $missing');
  });

  test('brouillons + relues couvrent FR sans trou silencieux', () {
    final explicit = {...reviewedWo, ...brouillonsWo};
    final missing = messagesFr.keys.where((k) => !explicit.containsKey(k));
    expect(missing, isEmpty,
        reason: 'Clés FR sans entrée WO explicite : $missing');
  });

  test('bascule FR → WO via Get.translations', () {
    Get.testMode = true;
    Get.reset();
    final t = AppTranslations();
    Get.addTranslations(t.keys);
    Get.locale = const Locale('fr', 'SN');
    expect('shell.home'.tr, 'Accueil');
    expect('home.hello'.tr, 'Bonjour');

    Get.locale = const Locale('wo', 'SN');
    expect('shell.home'.tr, 'Kër');
    expect('home.hello'.tr, 'Nanga def');
    expect('producers.title'.tr, 'Ay beykat');
    expect('todo.title'.tr, 'Lu des');
    expect('locale.pickTitle'.tr, 'Tànnal sa làkk');
    expect('auth.prod.phoneOnly'.tr, contains('telefon'));
    // Shell + profil producteur (capture bug langue=WO restée FR).
    expect('shell.finance'.tr, 'Xalis');
    expect('shell.plots'.tr, 'Ay tool');
    expect('shell.campaigns'.tr, 'Campagne yi');
    expect('shell.profile'.tr, 'Profil');
    expect('profile.edit'.tr, 'Soppi samay xibaar');
    expect('profile.fiche'.tr, 'Sama fiche beykat');
    expect('profile.helpContact'.tr, 'Ndimbal ak contact');
    expect('profile.legal'.tr, 'Yu yoon');
    expect('profile.refresh'.tr, 'Yeesal samay données');
    expect('prod.profile.logout'.tr, 'Génn');
    expect('role.producer'.tr, 'Beykat');
    expect('prod.home.tileSale'.tr, isNot(equals('Déclarer une vente')));
  });
}
