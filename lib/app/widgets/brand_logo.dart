import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';

/// Placeholder logo (en attendant transmission du logo officiel).
///
/// Conserve les mêmes tailles / variantes que l’ancien `BrandLogo` (splash,
/// choix de rôle) pour ne pas casser le layout.
enum BrandLogoVariant { color, inverse }

class BrandLogo extends StatelessWidget {
  const BrandLogo({
    super.key,
    this.variant = BrandLogoVariant.inverse,
    this.size = 48,
    this.wordmark = true,
    this.signature = false,
    this.asTile = false,
  });

  /// Pastille citron avec un placeholder (splash / tuiles).
  const BrandLogo.tile({
    super.key,
    this.size = 56,
  })  : variant = BrandLogoVariant.color,
        wordmark = false,
        signature = false,
        asTile = true;

  final BrandLogoVariant variant;
  final double size;
  final bool wordmark;
  final bool signature;
  final bool asTile;

  Color get _first => variant == BrandLogoVariant.inverse
      ? Colors.white
      : const Color(0xFF2E7D32);
  Color get _second => variant == BrandLogoVariant.inverse
      ? AppColors.lime
      : const Color(0xFF5D4037);
  Color get _sig => variant == BrandLogoVariant.inverse
      ? AppColors.white(.75)
      : const Color(0xFF2E7D32);

  @override
  Widget build(BuildContext context) {
    if (asTile) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.lime,
          borderRadius: BorderRadius.circular(size * 0.28),
          boxShadow: [
            BoxShadow(
              color: AppColors.lime.withValues(alpha: .35),
              blurRadius: size * 0.4,
              spreadRadius: 2,
            ),
          ],
        ),
        child: _PlaceholderMark(
          size: size * 0.72,
          fill: AppColors.forest.withValues(alpha: .12),
          border: AppColors.forest.withValues(alpha: .35),
          labelColor: AppColors.forest,
        ),
      );
    }

    final symbol = _PlaceholderMark(
      size: size,
      fill: variant == BrandLogoVariant.inverse
          ? AppColors.white(.12)
          : AppColors.sage,
      border: variant == BrandLogoVariant.inverse
          ? AppColors.white(.35)
          : AppColors.forest.withValues(alpha: .25),
      labelColor: variant == BrandLogoVariant.inverse
          ? AppColors.white(.85)
          : AppColors.forest,
    );

    if (!wordmark) return symbol;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        symbol,
        SizedBox(width: size * 0.22),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Mbay',
              style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontWeight: FontWeight.w800,
                fontSize: size * 0.46,
                height: 0.95,
                letterSpacing: -0.01 * size * 0.46,
                color: _first,
              ),
            ),
            Text(
              'Diaay',
              style: TextStyle(
                fontFamily: 'PlusJakartaSans',
                fontWeight: FontWeight.w800,
                fontSize: size * 0.46,
                height: 0.95,
                letterSpacing: -0.01 * size * 0.46,
                color: _second,
              ),
            ),
            if (signature) ...[
              SizedBox(height: size * 0.08),
              Text(
                'Cultivons · Gérez · Valorisons',
                style: jakarta(
                  (size * 0.15).clamp(9, 14),
                  color: _sig,
                  weight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Rectangle placeholder clairement labellisé (pas un faux logo).
class _PlaceholderMark extends StatelessWidget {
  const _PlaceholderMark({
    required this.size,
    required this.fill,
    required this.border,
    required this.labelColor,
  });

  final double size;
  final Color fill;
  final Color border;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Logo placeholder — en attente de transmission',
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(size * 0.18),
          border: Border.all(color: border, width: 1.5),
        ),
        child: Text(
          'Logo',
          style: TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontWeight: FontWeight.w700,
            fontSize: (size * 0.22).clamp(9, 16),
            letterSpacing: 0.02 * size * 0.22,
            color: labelColor,
          ),
        ),
      ),
    );
  }
}
