import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../services/api_config.dart';

/// Logo d'une coopérative, sinon ses initiales (premier et dernier mot), comme
/// sur le web.
class TenantAvatar extends StatelessWidget {
  const TenantAvatar(
      {super.key, required this.name, this.logoUrl, this.size = 44});

  final String name;
  final String? logoUrl;
  final double size;

  String get _initials {
    final words =
        name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    final last = words.length > 1 ? words.last[0] : '';
    return '${words.first[0]}$last'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final initials = Container(
      color: AppColors.lime,
      alignment: Alignment.center,
      child: Text(_initials,
          style: jakarta(size * .36,
              weight: FontWeight.w800, color: AppColors.forest)),
    );
    final url = logoUrl;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .32),
      child: SizedBox.square(
        dimension: size,
        child: url == null || url.isEmpty
            ? initials
            // Hors ligne ou adresse expirée : les initiales.
            : ColoredBox(
                color: Colors.white,
                child: Image.network(ApiConfig.absolute(url),
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => initials),
              ),
      ),
    );
  }
}
