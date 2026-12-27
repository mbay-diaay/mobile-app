import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../services/api_config.dart';

/// Bandeau web et APK de test : sans `API_URL`, l'app ne vise pas la production.
class ApiMissingBanner extends StatelessWidget {
  const ApiMissingBanner({super.key});

  @override
  Widget build(BuildContext context) {
    if (!ApiConfig.apiMissing) return const SizedBox.shrink();
    return Material(
      color: AppColors.amberSoft,
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Text(
            'web.apiMissing'.tr,
            style: jakarta(13,
                weight: FontWeight.w700,
                color: AppColors.amberInk,
                height: 1.35),
          ),
        ),
      ),
    );
  }
}
