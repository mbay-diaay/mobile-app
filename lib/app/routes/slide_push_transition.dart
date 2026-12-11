import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../core/app_theme.dart';

/// Activation : la page suivante arrive de la droite et pousse la page
/// courante vers la gauche, les deux bougeant ensemble (effet carrousel).
///
/// [animation] fait entrer la page ; [secondaryAnimation] (la page suivante
/// qui entre) la fait sortir. Avec [fadeIn], l'entrée se fait en fondu
/// (première page, après le démarrage) mais la sortie reste un glissé.
class SlidePushTransition extends CustomTransition {
  SlidePushTransition({this.fadeIn = false});
  final bool fadeIn;

  static const curve = Motion.emphasized;

  @override
  Widget buildTransition(
    BuildContext context,
    Curve? curve,
    Alignment? alignment,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final enter =
        CurvedAnimation(parent: animation, curve: SlidePushTransition.curve);
    final exit = CurvedAnimation(
        parent: secondaryAnimation, curve: SlidePushTransition.curve);
    final entering = fadeIn
        ? FadeTransition(opacity: enter, child: child)
        : SlideTransition(
            position: Tween(begin: const Offset(1, 0), end: Offset.zero)
                .animate(enter),
            child: child,
          );
    return SlideTransition(
      position:
          Tween(begin: Offset.zero, end: const Offset(-1, 0)).animate(exit),
      child: entering,
    );
  }
}

/// Parcours d’accueil (choix du rôle → bienvenue → inscription / connexion) :
/// glissement « naturel » façon iPhone.
///
/// - En avant, la nouvelle page arrive de la droite par-dessus, avec une
///   ombre sur son bord ; celle du dessous recule d’un tiers vers la gauche
///   et s’assombrit à peine.
/// - Au retour (bouton, geste depuis le bord, retour Android), tout se
///   rejoue à l’envers : de la gauche vers la droite.
/// - Départ vif, arrivée douce ; pendant le geste de retour, la page suit
///   le doigt (mouvement linéaire).
///
/// Avec [fadeIn], l’entrée se fait en fondu (page ouverte depuis le
/// démarrage) mais la sortie reste un glissé.
class NaturalSlideTransition extends CustomTransition {
  NaturalSlideTransition({this.fadeIn = false});
  final bool fadeIn;

  static const duration = Duration(milliseconds: 440);

  /// Recul de la page du dessous (fraction de la largeur).
  static const _parallax = .3;

  @override
  Widget buildTransition(
    BuildContext context,
    Curve? curve,
    Alignment? alignment,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final gesture = Navigator.of(context).userGestureInProgress;
    Animation<double> eased(Animation<double> parent) => gesture
        ? parent
        : CurvedAnimation(
            parent: parent,
            curve: Curves.easeOutQuart,
            reverseCurve: Curves.easeOutQuart.flipped,
          );
    final enter = eased(animation);
    final exit = eased(secondaryAnimation);

    final Widget entering = fadeIn
        ? FadeTransition(opacity: enter, child: child)
        : SlideTransition(
            position: Tween(begin: const Offset(1, 0), end: Offset.zero)
                .animate(enter),
            child: DecoratedBox(
              // Ombre du bord gauche : visible seulement pendant le glissé.
              decoration: const BoxDecoration(boxShadow: [
                BoxShadow(
                  color: Color(0x22000000),
                  blurRadius: 24,
                  offset: Offset(-4, 0),
                ),
              ]),
              child: child,
            ),
          );

    return SlideTransition(
      position: Tween(begin: Offset.zero, end: const Offset(-_parallax, 0))
          .animate(exit),
      child: Stack(fit: StackFit.passthrough, children: [
        entering,
        // Léger voile sur la page qui passe dessous.
        IgnorePointer(
          child: FadeTransition(
            opacity: Tween(begin: 0.0, end: .08).animate(exit),
            child: const ColoredBox(
              color: Color(0xFF000000),
              child: SizedBox.expand(),
            ),
          ),
        ),
      ]),
    );
  }
}
