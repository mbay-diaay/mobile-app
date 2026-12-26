import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mbay_diaay/app/i18n/app_translations.dart';
import 'package:mbay_diaay/app/i18n/domain_labels.dart';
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
    expect('shell.campaigns'.tr, 'Meññeef');
    expect('shell.profile'.tr, 'Jumtukaay');
    expect('prod.logoutAnyway'.tr, isNot(equals('Continuer')));
    expect(
        'prod.logoutAnyway'.tr, isNot(equals('Se déconnecter sans envoyer')));
    expect('profile.edit'.tr, 'Soppi samay xibaar');
    expect('profile.fiche'.tr, 'Sama fiche beykat');
    expect('profile.helpContact'.tr, 'Ndimbal ak contact');
    expect('profile.legal'.tr, 'Yu yoon');
    expect('profile.refresh'.tr, 'Yeesal samay données');
    expect('prod.profile.logout'.tr, 'Génn');
    expect('role.producer'.tr, 'Beykat');
    expect('prod.home.tileSale'.tr, isNot(equals('Déclarer une vente')));
    // Capture Accueil producteur (stats / date / footer / catégories).
    expect('prod.home.charges'.tr, isNot(contains('charges')));
    expect('prod.home.salesPending'.tr, isNot(contains('validé')));
    expect('prod.home.fromServer'.trParams({'time': '10:47'}),
        isNot(contains('Depuis le serveur')));
    expect('date.sunday'.tr, 'dibéer');
    expect('date.december'.tr, 'desàmbar');
    expect('cat.labor'.tr, 'Liggéey');
    expect('crop.tomato'.tr, 'Tamaate');
    expect('crop.onion'.tr, 'Sobu');
    expect('prod.money.expenses'.tr, 'Njëg');
    expect('sale.validated'.tr, isNot(equals('validée')));
    // Pas de middle-dot dans les libellés WO critiques.
    expect('prod.home.fromServer'.trParams({'time': '10:47'}),
        isNot(contains('·')));
    expect('producers.count'.trParams({'count': '1', 'scoop': 'X'}),
        isNot(contains('·')));
  });

  test('domain_labels mappe catégories et cultures', () {
    Get.testMode = true;
    Get.reset();
    final t = AppTranslations();
    Get.addTranslations(t.keys);
    Get.locale = const Locale('wo', 'SN');
    expect(expenseCategoryLabel("main-d'œuvre"), 'Liggéey');
    expect(expenseCategoryLabel('intrants'), 'Njëmbët');
    expect(cropLabel('Tomate'), 'Tamaate');
    expect(cropLabel('Oignon'), 'Sobu');
    expect(displayFreeLabel('Transport marché (seed)'), 'Transport marché');
    expect(uiJoin(['A', 'B']), 'A, B');
    expect(uiJoin(['A', 'B']), isNot(contains('·')));
  });
}
