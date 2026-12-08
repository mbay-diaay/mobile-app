import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../services/session_service.dart';

/// Masque ou remplace un enfant si le droit `/me.permissions` est absent.
class PermissionGate extends StatelessWidget {
  const PermissionGate({
    super.key,
    required this.permission,
    required this.child,
    this.fallback,
    this.hideIfDenied = false,
  });

  final String permission;
  final Widget child;
  final Widget? fallback;
  final bool hideIfDenied;

  @override
  Widget build(BuildContext context) {
    final session = Get.find<SessionService>();
    return Obx(() {
      // Seed / sans matrice : on laisse passer pour ne pas casser la démo.
      final perms = session.permissions;
      final ok = perms.isEmpty || session.can(permission);
      if (ok) return child;
      if (hideIfDenied) return const SizedBox.shrink();
      return fallback ??
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Droit requis : $permission',
              style: jakarta(12, color: AppColors.muted),
            ),
          );
    });
  }
}
