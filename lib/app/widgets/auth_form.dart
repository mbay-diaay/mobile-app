import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../core/app_theme.dart';
import 'animations.dart';
import 'buttons.dart';

/// Briques des écrans d’authentification (technicien + producteur) : cases
/// de code façon OTP, drapeau, lien de bas de page, aide, bandeau d’erreur.
/// La page, les champs doux et le sélecteur sont dans `auth_soft.dart`.

/// Ton du bandeau auth (info / attente / erreur) — partagé tech + producteur.
enum AuthBannerTone { info, waiting, error }

/// Suit le focus d’un [FocusNode] fourni par un contrôleur GetX, sans planter
/// si le nœud est libéré pendant le démontage (course `onClose`).
mixin _FocusTracking<T extends StatefulWidget> on State<T> {
  FocusNode get trackedFocus;
  bool focused = false;

  void _onFocus() {
    if (!mounted) return;
    try {
      final next = trackedFocus.hasFocus;
      if (next != focused) setState(() => focused = next);
    } catch (_) {
      // Widget déjà démonté : ignorer le changement de focus.
    }
  }

  void startTracking() {
    focused = trackedFocus.hasFocus;
    trackedFocus.addListener(_onFocus);
  }

  void stopTracking(FocusNode node) {
    try {
      node.removeListener(_onFocus);
    } catch (_) {
      // Focus déjà détaché pendant le démontage.
    }
  }
}

/// Drapeau du Sénégal dessiné (vert, or, rouge, étoile verte) : net à toute
/// taille, sans image ni emoji (rendu des emojis variable selon les Android).
class SenegalFlag extends StatelessWidget {
  const SenegalFlag({super.key, this.width = 28});

  final double width;

  static const _green = Color(0xFF00853F);
  static const _gold = Color(0xFFFDEF42);
  static const _red = Color(0xFFE31B23);

  @override
  Widget build(BuildContext context) {
    final h = width * 2 / 3;
    return Semantics(
      label: 'Sénégal',
      child: Container(
        width: width,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          boxShadow: [
            BoxShadow(
              color: AppColors.ink.withValues(alpha: .18),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Stack(children: [
            Row(children: [
              Expanded(child: Container(color: _green)),
              Expanded(child: Container(color: _gold)),
              Expanded(child: Container(color: _red)),
            ]),
            Center(
              child: Icon(Symbols.star_rounded,
                  size: h * .58, fill: 1, color: _green),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Cases de code façon OTP : un champ invisible capte la saisie (clavier
/// numérique, collage, remplissage auto), les cases se remplissent en forêt
/// avec un rebond, la case courante est surlignée avec un curseur qui clignote.
class AuthCodeBoxes extends StatefulWidget {
  const AuthCodeBoxes({
    super.key,
    required this.controller,
    required this.focus,
    this.length = 5,
    this.obscure = false,
    this.error = false,
    this.onChanged,
    this.onCompleted,
    this.oneTimeCode = false,
    this.semanticLabel = 'Code à 5 chiffres',
  });

  final TextEditingController controller;
  final FocusNode focus;
  final int length;
  final bool obscure;

  /// Cases en rouge (codes différents, code refusé…).
  final bool error;
  final ValueChanged<String>? onChanged;

  /// Appelé quand toutes les cases sont remplies.
  final ValueChanged<String>? onCompleted;

  /// Propose le code reçu par SMS / e-mail (remplissage automatique).
  final bool oneTimeCode;
  final String semanticLabel;

  @override
  State<AuthCodeBoxes> createState() => _AuthCodeBoxesState();
}

class _AuthCodeBoxesState extends State<AuthCodeBoxes> with _FocusTracking {
  @override
  FocusNode get trackedFocus => widget.focus;

  @override
  void initState() {
    super.initState();
    startTracking();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant AuthCodeBoxes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focus != widget.focus) {
      stopTracking(oldWidget.focus);
      startTracking();
    }
    if (oldWidget.controller != widget.controller) {
      _detach(oldWidget.controller);
      widget.controller.addListener(_onText);
    }
  }

  @override
  void dispose() {
    stopTracking(widget.focus);
    _detach(widget.controller);
    super.dispose();
  }

  void _detach(TextEditingController c) {
    try {
      c.removeListener(_onText);
    } catch (_) {
      // Contrôleur déjà libéré pendant le démontage.
    }
  }

  void _onText() {
    if (mounted) setState(() {});
  }

  /// Le curseur reste toujours à la fin : on corrige en effaçant.
  void _toEnd() {
    final c = widget.controller;
    c.selection = TextSelection.collapsed(offset: c.text.length);
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text;
    return SizedBox(
      height: 64,
      child: Stack(children: [
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            alwaysIncludeSemantics: true,
            child: Semantics(
              label: widget.semanticLabel,
              child: TextField(
                controller: widget.controller,
                focusNode: widget.focus,
                keyboardType: TextInputType.number,
                autofillHints: widget.oneTimeCode
                    ? const [AutofillHints.oneTimeCode]
                    : null,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(widget.length),
                ],
                showCursor: false,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onTap: _toEnd,
                onChanged: (v) {
                  HapticFeedback.selectionClick();
                  widget.onChanged?.call(v);
                  if (v.length == widget.length) widget.onCompleted?.call(v);
                },
                style: const TextStyle(color: Colors.transparent),
                decoration: const InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  counterText: '',
                ),
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: Row(children: [
            for (var i = 0; i < widget.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: _CodeBox(
                  char: i < text.length ? text[i] : null,
                  active: focused && i == text.length,
                  obscure: widget.obscure,
                  error: widget.error,
                ),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _CodeBox extends StatelessWidget {
  const _CodeBox({
    required this.char,
    required this.active,
    required this.obscure,
    required this.error,
  });

  final String? char;
  final bool active;
  final bool obscure;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final filled = char != null;
    final ink = error ? AppColors.redInk : AppColors.lime;
    final Widget content;
    if (filled) {
      content = obscure
          ? Container(
              key: const ValueKey('dot'),
              width: 14,
              height: 14,
              decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
            )
          : Text(char!,
              key: ValueKey('c$char'),
              style: jakarta(28, weight: FontWeight.w800, color: ink));
    } else if (active) {
      content = const _Caret(key: ValueKey('caret'));
    } else {
      content = const SizedBox.shrink(key: ValueKey('empty'));
    }
    return AnimatedContainer(
      duration: Motion.medium,
      curve: Motion.smooth,
      decoration: BoxDecoration(
        color: error
            ? AppColors.redSoft
            : (filled ? AppColors.forest : Colors.white),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: error
              ? AppColors.redInk
              : (active || filled ? AppColors.forest : Colors.transparent),
          width: active ? 2.5 : 1.5,
        ),
        boxShadow: active
            ? [
                BoxShadow(
                    color: AppColors.lime.withValues(alpha: .6),
                    spreadRadius: 4),
              ]
            : (filled && !error
                ? [
                    BoxShadow(
                      color: AppColors.forest.withValues(alpha: .18),
                      blurRadius: 12,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : [
                    BoxShadow(
                      color: AppColors.ink.withValues(alpha: .05),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ]),
      ),
      alignment: Alignment.center,
      child: AnimatedSwitcher(
        duration: Motion.medium,
        transitionBuilder: (c, a) => ScaleTransition(
          scale: CurvedAnimation(parent: a, curve: Curves.elasticOut),
          child: c,
        ),
        child: content,
      ),
    );
  }
}

class _Caret extends StatefulWidget {
  const _Caret({super.key});

  @override
  State<_Caret> createState() => _CaretState();
}

class _CaretState extends State<_Caret> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _c,
        child: Container(
          width: 2.5,
          height: 26,
          decoration: BoxDecoration(
            color: AppColors.forest,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      );
}

/// Lien de bas de page : « Pas encore de compte ? Créer un compte ».
class AuthFooterLink extends StatelessWidget {
  const AuthFooterLink({
    super.key,
    required this.lead,
    required this.action,
    required this.onTap,
  });

  final String lead;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        button: true,
        label: '$lead $action',
        excludeSemantics: true,
        child: Pressable(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            child: Text.rich(TextSpan(children: [
              TextSpan(
                  text: '$lead ', style: jakarta(14, color: AppColors.muted)),
              TextSpan(
                  text: action,
                  style: jakarta(14,
                      weight: FontWeight.w800, color: AppColors.forest)),
            ])),
          ),
        ),
      ),
    );
  }
}

/// Petite ligne d’aide sous un champ (icône + texte discret).
class AuthHint extends StatelessWidget {
  const AuthHint(this.text,
      {super.key, this.icon = Symbols.info_rounded, this.color});

  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? AppColors.muted;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Sym(icon, size: 16, color: fg),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(text, style: jakarta(13, color: fg, height: 1.35)),
      ),
    ]);
  }
}

/// Bandeau info / erreur / attente sous les champs auth.
class AuthInfoBanner extends StatelessWidget {
  const AuthInfoBanner({
    super.key,
    required this.message,
    required this.hint,
    this.success = false,
    this.tone = AuthBannerTone.info,
    this.actionLabel,
    this.onAction,
  });

  final String? message;
  final String hint;
  final bool success;
  final AuthBannerTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final hasMsg = message != null;
    final waiting = hasMsg && tone == AuthBannerTone.waiting;
    final bad = hasMsg && tone == AuthBannerTone.error;
    final bg = bad
        ? AppColors.redSoft
        : (waiting ? AppColors.amberSoft : AppColors.sage);
    final fg = bad
        ? AppColors.redInk
        : (waiting ? AppColors.amberInk : AppColors.forest);
    final icon = bad
        ? Symbols.error_rounded
        : (waiting
            ? Symbols.hourglass_top_rounded
            : (success ? Symbols.check_circle_rounded : Symbols.info_rounded));
    return Semantics(
      liveRegion: hasMsg,
      child: AnimatedContainer(
        duration: Motion.medium,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Sym(icon, size: 20, color: fg, fill: true),
              const SizedBox(width: 10),
              Expanded(
                child: Text(message ?? hint,
                    style: jakarta(13,
                        height: 1.35,
                        color: hasMsg ? fg : AppColors.inkSoft,
                        weight: hasMsg ? FontWeight.w700 : FontWeight.w500)),
              ),
            ]),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Pressable(
                  onTap: onAction,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(actionLabel!,
                        style: jakarta(12, weight: FontWeight.w800, color: fg)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
