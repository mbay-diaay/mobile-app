import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'confirm_sheet.dart';

/// Confirmation avant de quitter un compte (déconnexion, autre compte).
/// [unsent.mine] : saisies non envoyées du compte qui part, perdues.
/// [unsent.others] : saisies d'autres comptes, gardées sur le téléphone.
Future<bool> confirmAccountExit(({int mine, int others}) unsent) {
  final mine = unsent.mine;
  final others = unsent.others;
  final lost = mine == 0
      ? 'prod.logoutConfirmSub'.tr
      : mine == 1
          ? 'prod.logoutConfirmUnsentOne'.tr
          : 'prod.logoutConfirmUnsent'.trParams({'n': '$mine'});
  final kept = others == 0
      ? ''
      : others == 1
          ? '\n\n${'prod.logoutOthersKeptOne'.tr}'
          : '\n\n${'prod.logoutOthersKept'.trParams({'n': '$others'})}';
  return confirmSheet(
    title: 'prod.logoutConfirm'.tr,
    message: '$lost$kept',
    confirmLabel: 'prod.logoutConfirmCta'.tr,
    icon: Symbols.logout_rounded,
    destructive: true,
  );
}
