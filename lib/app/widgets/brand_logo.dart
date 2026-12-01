import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';

/// Logo officiel Mbay Diaay (charte V2 web) — symbole SVG + logotype optionnel.
///
/// Variantes alignées sur le front Angular (`ui-brand-logo`) :
/// - [BrandLogoVariant.color] : fonds crème / blanc
/// - [BrandLogoVariant.inverse] : fond forêt uniquement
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

  /// Pastille citron avec le symbole couleur (splash / tuiles).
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

  static const _colorAsset = 'assets/brand/mbay-diaay_symbole_couleur.svg';
  static const _inverseAsset = 'assets/brand/mbay-diaay_symbole_inverse.svg';

  String get _asset =>
      variant == BrandLogoVariant.inverse ? _inverseAsset : _colorAsset;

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
        padding: EdgeInsets.all(size * 0.14),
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
        child: SvgPicture.asset(
          _colorAsset,
          fit: BoxFit.contain,
          semanticsLabel: 'Mbay Diaay',
        ),
      );
    }

    final symbol = SvgPicture.asset(
      _asset,
      height: size,
      fit: BoxFit.contain,
      semanticsLabel: wordmark ? null : 'Mbay Diaay',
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
