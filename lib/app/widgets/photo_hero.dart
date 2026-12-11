import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../core/app_theme.dart';
import 'animations.dart';
import 'buttons.dart';

/// Écrans d’accueil « photo plein écran » (choix du rôle, nouveau / déjà inscrit) :
/// fond photo animé, voile, pastille, grands boutons.
///
/// Photos libres de droits, usage commercial autorisé, attribution non obligatoire :
/// - hero_1 : Richard Nyoni — Unsplash — https://unsplash.com/photos/HzdCcbUDCbo
/// - hero_2 : Safari Consoler — Pexels — https://www.pexels.com/photo/15897037/
/// - hero_3 : Safari Consoler — Pexels — https://www.pexels.com/photo/18970098/
class HeroPhoto {
  const HeroPhoto(this.asset, this.focus);

  final String asset;

  /// Point de cadrage (visage ou sujet) gardé visible au recadrage.
  final Alignment focus;

  static const farmerGreens =
      HeroPhoto('assets/images/role_gate_1.jpg', Alignment(.25, -.2));
  static const farmerBasket =
      HeroPhoto('assets/images/role_gate_2.jpg', Alignment(0, -.3));
  static const farmerWalking =
      HeroPhoto('assets/images/role_gate_3.jpg', Alignment(0, -.2));

  static const all = [farmerGreens, farmerBasket, farmerWalking];

  /// Temps d’affichage d’une photo dans un diaporama.
  static const slideDuration = Duration(seconds: 6);

  /// Fondu entre deux photos (propre au diaporama).
  static const crossFade = Duration(milliseconds: 1400);
}

/// Fond photo plein écran. Avec plusieurs photos et un [index], fondu enchaîné
/// entre elles ; chaque photo zoome lentement (effet « Ken Burns »), sauf si
/// l’utilisateur a demandé moins d’animations.
class PhotoBackdrop extends StatefulWidget {
  const PhotoBackdrop({super.key, required this.photos, this.index});

  final List<HeroPhoto> photos;

  /// Photo affichée ; `null` = toujours la première.
  final RxInt? index;

  @override
  State<PhotoBackdrop> createState() => _PhotoBackdropState();
}

class _PhotoBackdropState extends State<PhotoBackdrop> {
  bool _precached = false;

  /// Décodage à la largeur réelle de l’écran (moins de mémoire sur les petits
  /// téléphones), plafonné à la largeur des fichiers.
  int _decodeWidth(BuildContext context) {
    final mq = MediaQuery.of(context);
    return (mq.size.width * mq.devicePixelRatio).round().clamp(320, 1170);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    final width = _decodeWidth(context);
    for (final p in widget.photos) {
      precacheImage(ResizeImage(AssetImage(p.asset), width: width), context);
    }
  }

  Widget _slide(int i, int width, bool still) => _KenBurnsSlide(
        key: ValueKey(i),
        photo: widget.photos[i % widget.photos.length],
        decodeWidth: width,
        zoomIn: i.isEven,
        still: still,
      );

  @override
  Widget build(BuildContext context) {
    final width = _decodeWidth(context);
    final still = MediaQuery.of(context).disableAnimations;
    final index = widget.index;
    if (index == null) return _slide(0, width, still);
    return Obx(() => AnimatedSwitcher(
          duration: HeroPhoto.crossFade,
          switchInCurve: Motion.smooth,
          switchOutCurve: Motion.smooth,
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [...previous, if (current != null) current],
          ),
          child: _slide(index.value, width, still),
        ));
  }
}

class _KenBurnsSlide extends StatefulWidget {
  const _KenBurnsSlide({
    super.key,
    required this.photo,
    required this.decodeWidth,
    required this.zoomIn,
    required this.still,
  });

  final HeroPhoto photo;
  final int decodeWidth;
  final bool zoomIn;
  final bool still;

  @override
  State<_KenBurnsSlide> createState() => _KenBurnsSlideState();
}

class _KenBurnsSlideState extends State<_KenBurnsSlide>
    with SingleTickerProviderStateMixin {
  // Couvre l’affichage + le fondu, pour que le zoom ne s’arrête jamais à l’écran.
  late final AnimationController _zoom = AnimationController(
    vsync: this,
    duration: HeroPhoto.slideDuration + HeroPhoto.crossFade,
  );

  @override
  void initState() {
    super.initState();
    if (!widget.still) _zoom.forward();
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      widget.photo.asset,
      fit: BoxFit.cover,
      alignment: widget.photo.focus,
      cacheWidth: widget.decodeWidth,
      gaplessPlayback: true,
    );
    return AnimatedBuilder(
      animation: _zoom,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_zoom.value);
        return Transform.scale(
          scale: widget.zoomIn ? 1 + .08 * t : 1.08 - .08 * t,
          alignment: widget.photo.focus,
          child: child,
        );
      },
      child: image,
    );
  }
}

/// Voile sur la photo : haut assombri (logo, boutons), bas en forêt profonde
/// pour la lisibilité du texte et des boutons.
class HeroScrim extends StatelessWidget {
  const HeroScrim({super.key});

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x8C0A2B1D),
            Color(0x000A2B1D),
            Color(0x000A2B1D),
            Color(0xD90A2B1D),
            Color(0xFA0A2B1D),
          ],
          stops: [0, .2, .4, .66, 1],
        ),
      ),
    );
  }
}

/// Points de position d’un diaporama (le point actif s’allonge en citron).
class PhotoDots extends StatelessWidget {
  const PhotoDots({super.key, required this.count, required this.index});

  final int count;
  final RxInt index;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Obx(() {
        final active = index.value;
        return Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: Motion.medium,
              curve: Motion.smooth,
              margin: const EdgeInsets.only(left: 6),
              width: i == active ? 20 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == active ? AppColors.lime : AppColors.white(.5),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
        ]);
      }),
    );
  }
}

/// Pastille au-dessus d’un titre : point citron (ou icône) + texte en capitales.
class HeroEyebrow extends StatelessWidget {
  const HeroEyebrow(this.label, {super.key, this.icon});

  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
      decoration: BoxDecoration(
        color: AppColors.white(.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: AppColors.white(.18)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null)
          Sym(icon!, size: 15, fill: true, color: AppColors.lime)
        else
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
                color: AppColors.lime, shape: BoxShape.circle),
          ),
        const SizedBox(width: 8),
        Text(
          label.toUpperCase(),
          style: jakarta(11,
              weight: FontWeight.w700, color: Colors.white, tracking: .12),
        ),
      ]),
    );
  }
}

/// Bouton rond en verre dépoli (retour, fermeture) posé sur une photo.
class HeroGlassButton extends StatelessWidget {
  const HeroGlassButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.semanticLabel,
    this.label,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String semanticLabel;

  /// Texte facultatif à droite de l’icône.
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              height: 44,
              constraints: const BoxConstraints(minWidth: 44),
              padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 14),
              decoration: BoxDecoration(
                color: AppColors.white(.14),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: AppColors.white(.22)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Sym(icon, size: 20, color: Colors.white),
                  if (label != null) ...[
                    const SizedBox(width: 6),
                    Text(label!,
                        style: jakarta(13,
                            weight: FontWeight.w700, color: Colors.white)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Grand bouton d’action posé sur une photo : citron plein (principal) ou
/// verre dépoli (secondaire), avec icône facultative, titre, sous-titre et flèche.
class HeroCta extends StatelessWidget {
  const HeroCta({
    super.key,
    required this.primary,
    required this.title,
    required this.hint,
    required this.onTap,
    this.icon,
    this.hintLines = 1,
  });

  final bool primary;

  /// Icône à gauche ; `null` = texte seul, aligné à gauche.
  final IconData? icon;
  final String title;
  final String hint;
  final VoidCallback onTap;
  final int hintLines;

  @override
  Widget build(BuildContext context) {
    final titleColor = primary ? AppColors.forest : Colors.white;
    final hintColor = primary
        ? AppColors.forest.withValues(alpha: .72)
        : AppColors.white(.72);

    final icon = this.icon;
    final content = Container(
      // Même hauteur avec ou sans icône (tuile de 52 + marges).
      constraints: const BoxConstraints(minHeight: 72),
      padding: EdgeInsets.fromLTRB(icon == null ? 20 : 10, 10, 12, 10),
      decoration: BoxDecoration(
        color: primary ? AppColors.lime : AppColors.white(.12),
        borderRadius: BorderRadius.circular(24),
        border: primary ? null : Border.all(color: AppColors.white(.24)),
        boxShadow: primary
            ? [
                BoxShadow(
                  color: AppColors.lime.withValues(alpha: .28),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: Row(children: [
        if (icon != null) ...[
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: primary ? AppColors.forest : AppColors.white(.16),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Center(
              child: Sym(icon,
                  size: 26,
                  fill: true,
                  color: primary ? AppColors.lime : Colors.white),
            ),
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      jakarta(17, weight: FontWeight.w800, color: titleColor)),
              const SizedBox(height: 3),
              Text(hint,
                  maxLines: hintLines,
                  overflow: TextOverflow.ellipsis,
                  style: jakarta(12.5, color: hintColor, height: 1.3)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: primary ? AppColors.forest : AppColors.white(.16),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Sym(Symbols.arrow_forward_rounded,
                size: 20, color: primary ? AppColors.lime : Colors.white),
          ),
        ),
      ]),
    );

    return Semantics(
      button: true,
      label: '$title. $hint',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        scale: .97,
        child: primary
            ? content
            : ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                  child: content,
                ),
              ),
      ),
    );
  }
}
