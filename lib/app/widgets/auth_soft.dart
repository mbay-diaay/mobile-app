import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../core/app_theme.dart';
import 'animations.dart';
import 'auth_form.dart';
import 'brand_logo.dart';
import 'buttons.dart';
import 'layout.dart';

/// Kit « doux » des écrans d’authentification (inscription + connexion,
/// technicien et producteur) : page crème à courbes de niveau, logo en haut,
/// grand titre surligné citron, champs blancs sans bordure, sélecteur qui
/// se déroule sur place, bouton à glisser en bas de page.

/// Page d’authentification : barre (retour + logo) puis contenu défilant.
/// Changer [pageKey] fait un fondu court vers un autre écran ; l’ouverture
/// du contenu (titre, texte) donne le mouvement.
class AuthSoftPage extends StatelessWidget {
  const AuthSoftPage({
    super.key,
    required this.child,
    this.onBack,
    this.pageKey = 0,
  });

  final Widget child;

  /// `null` = pas de bouton retour.
  final VoidCallback? onBack;
  final Object pageKey;

  @override
  Widget build(BuildContext context) {
    return StatusBarStyle(
      dark: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: GestureDetector(
          // Toucher hors d’un champ range le clavier.
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 20, 0),
                child: SizedBox(
                  height: 48,
                  child: Row(children: [
                    if (onBack != null)
                      AuthRoundButton(
                        icon: Symbols.arrow_back_rounded,
                        label: 'Retour',
                        onTap: onBack!,
                      )
                    else
                      const SizedBox(width: 4),
                    const Spacer(),
                    const BrandLogo(variant: BrandLogoVariant.color, size: 30),
                  ]),
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  // Pleine hauteur, calés en haut : titres au même niveau.
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    alignment: Alignment.topCenter,
                    children: [...previous, if (current != null) current],
                  ),
                  transitionBuilder: (child, anim) =>
                      FadeTransition(opacity: anim, child: child),
                  child: AuthPageSurface(
                    key: ValueKey(pageKey),
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                      child: child,
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Sous-titre gris sous un grand titre.
class AuthLead extends StatelessWidget {
  const AuthLead(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: jakarta(14.5, color: AppColors.muted, height: 1.45));
}

/// Préfixe des champs téléphone : drapeau du Sénégal + « +221 ».
class AuthPhonePrefix extends StatelessWidget {
  const AuthPhonePrefix({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      const SenegalFlag(width: 24),
      const SizedBox(width: 8),
      Text('+221',
          style: jakarta(17, weight: FontWeight.w800, color: AppColors.forest)),
      const SizedBox(width: 10),
    ]);
  }
}

/// Pastille « Afficher / Masquer » d’un code.
class AuthRevealToggle extends StatelessWidget {
  const AuthRevealToggle(
      {super.key, required this.hidden, required this.onToggle});

  final bool hidden;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: hidden ? 'Afficher le code' : 'Masquer le code',
      excludeSemantics: true,
      child: Pressable(
        onTap: onToggle,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: AppColors.sage,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Sym(
                hidden
                    ? Symbols.visibility_rounded
                    : Symbols.visibility_off_rounded,
                size: 16,
                color: AppColors.forest),
            const SizedBox(width: 6),
            Text(hidden ? 'Afficher' : 'Masquer',
                style: jakarta(12,
                    weight: FontWeight.w800, color: AppColors.forest)),
          ]),
        ),
      ),
    );
  }
}

/// Bouton à glisser en bas de page (pas suspendu) : erreur éventuelle
/// au-dessus, désactivé tant que l’écran est incomplet, avec ce qui manque.
class AuthSwipeBlock extends StatelessWidget {
  const AuthSwipeBlock({
    super.key,
    required this.label,
    required this.ready,
    required this.onConfirm,
    this.busy = false,
    this.busyLabel,
    this.missing,
    this.error,
    this.tone = AuthBannerTone.error,
    this.actionLabel,
    this.onAction,
  });

  final String label;
  final bool ready;
  final FutureOr<void> Function() onConfirm;
  final bool busy;
  final String? busyLabel;

  /// Ce qui manque, affiché sous le bouton tant qu’il est désactivé.
  final String? missing;
  final String? error;
  final AuthBannerTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.smooth,
          child: error == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AuthInfoBanner(
                    message: error,
                    hint: '',
                    tone: tone,
                    actionLabel: actionLabel,
                    onAction: onAction,
                  ),
                ),
        ),
        SwipeCta(
          label: label,
          busyLabel: busyLabel,
          onConfirm: ready && !busy ? onConfirm : null,
        ),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.smooth,
          child: ready || busy || missing == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    missing!,
                    textAlign: TextAlign.center,
                    style: jakarta(13,
                        weight: FontWeight.w600, color: AppColors.muted),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Fond opaque d’une page (crème + courbes de niveau) : pendant le
/// changement d’écran, les deux pages ne se mélangent pas.
class AuthPageSurface extends StatelessWidget {
  const AuthPageSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.cream,
      child: Stack(children: [
        const Positioned(
          top: -60,
          left: 0,
          right: 0,
          height: 420,
          child: IgnorePointer(
            child: CustomPaint(painter: _ContourPainter()),
          ),
        ),
        Positioned.fill(child: child),
      ]),
    );
  }
}

/// Titre de l’écran coopérative, interactif :
/// - sans choix : « Quelle est votre coopérative ? » — le mot
///   surligné ouvre la liste ;
/// - après choix : « Votre coopérative : » + le nom dans une
///   pastille citron, qu’on touche pour changer.
class AuthCoopHeadline extends StatelessWidget {
  const AuthCoopHeadline(
      {super.key, required this.chosenName, required this.onTap});

  final String? chosenName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = display(36, color: AppColors.ink, height: 1.06);
    final name = chosenName;
    return AnimatedSwitcher(
      duration: Motion.medium,
      switchInCurve: Motion.smooth,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topLeft,
        children: [...previous, if (current != null) current],
      ),
      child: Semantics(
        key: ValueKey(name),
        button: true,
        label: name == null
            ? 'Quelle est votre coopérative ? Toucher pour choisir'
            : 'Votre coopérative : $name. Toucher pour changer',
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          child: Text.rich(
            TextSpan(style: style, children: [
              if (name == null) ...[
                const TextSpan(text: 'Quelle est votre '),
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: AuthMarked(
                    text: 'coopérative',
                    style: style,
                  ),
                ),
                const TextSpan(text: ' ?'),
              ] else ...[
                const TextSpan(text: 'Votre coopérative :\n'),
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.fromLTRB(12, 4, 8, 6),
                    decoration: BoxDecoration(
                      color: AppColors.lime,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(
                        child: Text(name,
                            style: display(26,
                                color: AppColors.forest, height: 1.15)),
                      ),
                      const SizedBox(width: 6),
                      const Sym(Symbols.edit_rounded,
                          size: 20, color: AppColors.forest),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Mot surligné d’un trait citron.
class AuthMarked extends StatelessWidget {
  const AuthMarked({super.key, required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(
        left: -4,
        right: -4,
        bottom: 3,
        height: 15,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.lime,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ),
      Text(text, style: style),
    ]);
  }
}

/// Grand titre : le rôle en tête (« Technicien, ») en vert forêt, puis la
/// phrase avec un mot surligné d’un trait citron
/// (« Technicien, rejoignez le terrain. », « …votre code secret. »).
class AuthHeadline extends StatelessWidget {
  const AuthHeadline({
    super.key,
    required this.lead,
    required this.marked,
    this.tail = '',
    this.role,
  });

  /// Rôle affiché en tête du titre (« Technicien, »), facultatif.
  final String? role;
  final String lead;
  final String marked;
  final String tail;

  @override
  Widget build(BuildContext context) {
    final style = display(36, color: AppColors.ink, height: 1.06);
    return Text.rich(
      TextSpan(style: style, children: [
        if (role != null)
          TextSpan(
            text: '$role,\n',
            style: style.copyWith(color: AppColors.forest),
          ),
        TextSpan(text: lead),
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: -4,
              right: -4,
              bottom: 3,
              height: 15,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.lime,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
            Text(marked, style: style),
          ]),
        ),
        TextSpan(text: tail),
      ]),
    );
  }
}

/// « 01 — Vous » : numéro en mono + titre.
class AuthSectionTitle extends StatelessWidget {
  const AuthSectionTitle({super.key, required this.index, required this.title});

  final String index;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Text(index,
          style: mono(12, weight: FontWeight.w700, color: AppColors.forest)),
      const SizedBox(width: 8),
      Container(width: 18, height: 1.5, color: AppColors.forest),
      const SizedBox(width: 8),
      Flexible(
        child: Text(title,
            style: jakarta(17, weight: FontWeight.w800, color: AppColors.ink)),
      ),
    ]);
  }
}

/// Ombre douce commune aux champs.
List<BoxShadow> authSoftShadow(bool focused) => [
      BoxShadow(
        color: (focused ? AppColors.forest : AppColors.ink)
            .withValues(alpha: focused ? .14 : .05),
        blurRadius: focused ? 22 : 14,
        offset: Offset(0, focused ? 8 : 4),
      ),
    ];

/// Champ « doux » : carte blanche sans bordure, libellé intégré au-dessus de
/// la valeur, trait citron à gauche et ombre plus marquée au focus.
class AuthSoftField extends StatefulWidget {
  const AuthSoftField({
    super.key,
    required this.controller,
    required this.focus,
    required this.label,
    required this.hint,
    required this.onChanged,
    this.onSubmitted,
    this.keyboard,
    this.capitalization = TextCapitalization.none,
    this.autofillHints,
    this.leading,
    this.trailing,
    this.obscure = false,
    this.action = TextInputAction.next,
    this.valid = false,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final String label;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback? onSubmitted;
  final TextInputType? keyboard;
  final TextCapitalization capitalization;
  final Iterable<String>? autofillHints;
  final Widget? leading;
  final Widget? trailing;
  final bool obscure;
  final TextInputAction action;
  final bool valid;

  @override
  State<AuthSoftField> createState() => _AuthSoftFieldState();
}

class _AuthSoftFieldState extends State<AuthSoftField> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focused = widget.focus.hasFocus;
    widget.focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    try {
      widget.focus.removeListener(_onFocus);
    } catch (_) {
      // Focus déjà détaché pendant le démontage.
    }
    super.dispose();
  }

  void _onFocus() {
    if (!mounted) return;
    try {
      final next = widget.focus.hasFocus;
      if (next != _focused) setState(() => _focused = next);
    } catch (_) {
      // Widget déjà démonté : ignorer le changement de focus.
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => widget.focus.requestFocus(),
      child: AnimatedContainer(
        duration: Motion.fast,
        height: 70,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: authSoftShadow(_focused),
        ),
        child: Row(children: [
          AnimatedContainer(
            duration: Motion.medium,
            curve: Motion.smooth,
            width: 4,
            height: _focused ? 34 : 0,
            margin: const EdgeInsets.only(left: 8),
            decoration: BoxDecoration(
              color: AppColors.lime,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedDefaultTextStyle(
                  duration: Motion.fast,
                  style: jakarta(12,
                      weight: FontWeight.w700,
                      color: _focused ? AppColors.forest : AppColors.muted),
                  child: Text(widget.label),
                ),
                const SizedBox(height: 3),
                Row(children: [
                  if (widget.leading != null) widget.leading!,
                  Expanded(
                    child: TextField(
                      controller: widget.controller,
                      focusNode: widget.focus,
                      keyboardType: widget.keyboard,
                      textCapitalization: widget.capitalization,
                      autofillHints: widget.autofillHints,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: widget.action,
                      obscureText: widget.obscure,
                      cursorColor: AppColors.forest,
                      onChanged: widget.onChanged,
                      onSubmitted: (_) => widget.onSubmitted?.call(),
                      style: jakarta(17, weight: FontWeight.w700),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: widget.hint,
                        hintStyle: jakarta(17,
                            weight: FontWeight.w600, color: AppColors.faint),
                      ),
                    ),
                  ),
                ]),
              ],
            ),
          ),
          AnimatedScale(
            scale: widget.valid ? 1 : 0,
            duration: Motion.medium,
            curve: Curves.elasticOut,
            child: Container(
              width: 22,
              height: 22,
              margin: const EdgeInsets.only(right: 14, left: 6),
              decoration: const BoxDecoration(
                  color: AppColors.lime, shape: BoxShape.circle),
              child: const Center(
                child: Sym(Symbols.check_rounded,
                    size: 15, color: AppColors.forest),
              ),
            ),
          ),
          if (widget.trailing != null)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: widget.trailing!,
            ),
        ]),
      ),
    );
  }
}

/// Option d’un [AuthInlineSelect].
class AuthSelectOption {
  const AuthSelectOption(this.id, this.label, {this.subtitle});

  final String id;
  final String label;
  final String? subtitle;
}

/// Sélecteur maison (coopérative, GIE) : la carte s’ouvre sur place et
/// déroule la liste (recherche si plus de 6 choix) ; un choix la referme.
class AuthInlineSelect extends StatefulWidget {
  const AuthInlineSelect({
    super.key,
    required this.label,
    required this.icon,
    required this.placeholder,
    required this.options,
    required this.selectedId,
    required this.onSelected,
    this.loading = false,
    this.emptyHint = 'Aucun choix disponible.',
    this.onRetry,
  });

  final String label;
  final IconData icon;
  final String placeholder;
  final List<AuthSelectOption> options;
  final String? selectedId;
  final ValueChanged<String> onSelected;
  final bool loading;
  final String emptyHint;

  /// Liste vide : bouton « Réessayer ».
  final VoidCallback? onRetry;

  @override
  State<AuthInlineSelect> createState() => AuthInlineSelectState();
}

class AuthInlineSelectState extends State<AuthInlineSelect> {
  bool _open = false;
  String _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  AuthSelectOption? get _selected {
    for (final o in widget.options) {
      if (o.id == widget.selectedId) return o;
    }
    return null;
  }

  /// Ouvre la liste (depuis le titre de l’écran).
  void openList() {
    if (!_open) _toggle();
  }

  void _toggle() {
    if (widget.loading) return;
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    setState(() {
      _open = !_open;
      _query = '';
      _search.clear();
    });
  }

  void _pick(AuthSelectOption o) {
    HapticFeedback.selectionClick();
    widget.onSelected(o.id);
    setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final has = selected != null && selected.id.isNotEmpty;
    final q = _query.trim().toLowerCase();
    final visible = q.isEmpty
        ? widget.options
        : widget.options
            .where((o) => o.label.toLowerCase().contains(q))
            .toList();

    return AnimatedContainer(
      duration: Motion.medium,
      curve: Motion.smooth,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: authSoftShadow(_open),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // En-tête : icône, libellé, valeur, chevron qui pivote.
          Semantics(
            button: true,
            expanded: _open,
            label: '${widget.label} : '
                '${selected?.label ?? widget.placeholder}',
            excludeSemantics: true,
            child: Pressable(
              scale: .98,
              onTap: _toggle,
              child: SizedBox(
                height: 70,
                child: Row(children: [
                  const SizedBox(width: 14),
                  AnimatedContainer(
                    duration: Motion.medium,
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: has ? AppColors.forest : AppColors.sage,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(
                      child: Sym(widget.icon,
                          size: 22,
                          fill: has,
                          color: has ? AppColors.lime : AppColors.forest),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.label,
                            style: jakarta(12,
                                weight: FontWeight.w700,
                                color: _open
                                    ? AppColors.forest
                                    : AppColors.muted)),
                        const SizedBox(height: 3),
                        Text(
                          widget.loading
                              ? 'Chargement…'
                              : (selected?.label ?? widget.placeholder),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: jakarta(16,
                              weight: FontWeight.w700,
                              color: has ? AppColors.ink : AppColors.faint),
                        ),
                      ],
                    ),
                  ),
                  if (widget.loading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: AppColors.forest),
                    )
                  else
                    AnimatedContainer(
                      duration: Motion.medium,
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: _open ? AppColors.lime : AppColors.sage,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: AnimatedRotation(
                          turns: _open ? .5 : 0,
                          duration: Motion.medium,
                          curve: Motion.spring,
                          child: const Sym(Symbols.expand_more_rounded,
                              size: 22, color: AppColors.forest),
                        ),
                      ),
                    ),
                  const SizedBox(width: 14),
                ]),
              ),
            ),
          ),
          // Liste déroulée.
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.smooth,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          height: 1,
                          margin: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                          color: AppColors.divider,
                        ),
                        if (widget.options.length > 6) ...[
                          Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: AppColors.cream,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(children: [
                              const Sym(Symbols.search_rounded,
                                  size: 20, color: AppColors.muted),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: _search,
                                  onChanged: (v) => setState(() => _query = v),
                                  cursorColor: AppColors.forest,
                                  style: jakarta(15, weight: FontWeight.w600),
                                  decoration: InputDecoration(
                                    isCollapsed: true,
                                    filled: false,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    hintText: 'Rechercher',
                                    hintStyle:
                                        jakarta(15, color: AppColors.faint),
                                  ),
                                ),
                              ),
                            ]),
                          ),
                          const SizedBox(height: 6),
                        ],
                        if (widget.options.isEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                            child: Row(children: [
                              Expanded(
                                child: Text(widget.emptyHint,
                                    style: jakarta(14, color: AppColors.muted)),
                              ),
                              if (widget.onRetry != null)
                                TextButton(
                                  onPressed: widget.onRetry,
                                  child: Text('Réessayer',
                                      style: jakarta(13,
                                          weight: FontWeight.w800,
                                          color: AppColors.forest)),
                                ),
                            ]),
                          )
                        else if (visible.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text('Aucun résultat',
                                style: jakarta(14, color: AppColors.muted)),
                          )
                        else
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 280),
                            child: ListView.builder(
                              shrinkWrap: true,
                              padding: EdgeInsets.zero,
                              physics: const BouncingScrollPhysics(),
                              itemCount: visible.length,
                              itemBuilder: (_, i) => _OptionRow(
                                option: visible[i],
                                selected: visible[i].id == widget.selectedId,
                                onTap: () => _pick(visible[i]),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final AuthSelectOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: option.label,
      excludeSemantics: true,
      child: Pressable(
        scale: .98,
        onTap: onTap,
        child: AnimatedContainer(
          duration: Motion.fast,
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.sage : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(option.label,
                      style: jakarta(15,
                          weight: selected ? FontWeight.w800 : FontWeight.w600,
                          color: selected ? AppColors.forest : AppColors.ink)),
                  if (option.subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(option.subtitle!,
                        style: jakarta(12, color: AppColors.muted)),
                  ],
                ],
              ),
            ),
            AnimatedContainer(
              duration: Motion.fast,
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? AppColors.forest : Colors.transparent,
                border: Border.all(
                  color: selected ? AppColors.forest : AppColors.faint,
                  width: 1.8,
                ),
              ),
              child: selected
                  ? const Center(
                      child: Sym(Symbols.check_rounded,
                          size: 14, color: AppColors.lime))
                  : null,
            ),
          ]),
        ),
      ),
    );
  }
}

/// Femme / Homme : deux pastilles douces, la choisie en forêt.
class AuthSexChoice extends StatelessWidget {
  const AuthSexChoice(
      {super.key, required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget option(String label, String code, IconData icon) {
      final selected = value == code;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          child: Pressable(
            onTap: () => onChanged(code),
            child: AnimatedContainer(
              duration: Motion.medium,
              curve: Motion.smooth,
              height: 56,
              decoration: BoxDecoration(
                color: selected ? AppColors.forest : Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: AppColors.forest.withValues(alpha: .28),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ]
                    : authSoftShadow(false),
              ),
              // Aligné à gauche comme les autres champs, rond à cocher à droite.
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: Motion.medium,
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: selected ? AppColors.white(.12) : AppColors.sage,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Center(
                      child: Sym(icon,
                          size: 20,
                          fill: selected,
                          color: selected ? AppColors.lime : AppColors.forest),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: jakarta(15,
                            weight: FontWeight.w800,
                            color: selected ? Colors.white : AppColors.ink)),
                  ),
                  AnimatedContainer(
                    duration: Motion.fast,
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? AppColors.lime : Colors.transparent,
                      border: Border.all(
                        color: selected ? AppColors.lime : AppColors.faint,
                        width: 1.8,
                      ),
                    ),
                    child: selected
                        ? const Center(
                            child: Sym(Symbols.check_rounded,
                                size: 13, color: AppColors.forest))
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(children: [
      option('Femme', 'F', Symbols.woman_rounded),
      const SizedBox(width: 10),
      option('Homme', 'H', Symbols.man_rounded),
    ]);
  }
}

/// Bouton rond blanc (retour) pour fond clair.
class AuthRoundButton extends StatelessWidget {
  const AuthRoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: authSoftShadow(false),
          ),
          child: Center(child: Sym(icon, size: 22, color: AppColors.forest)),
        ),
      ),
    );
  }
}

/// Courbes de niveau (contours de parcelles) en filigrane derrière le titre.
class _ContourPainter extends CustomPainter {
  const _ContourPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * .92, size.height * .18);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (var ring = 1; ring <= 9; ring++) {
      final r = 34.0 * ring;
      paint.color = AppColors.forest.withValues(alpha: .075 - ring * .005);
      final path = Path();
      const steps = 120;
      for (var i = 0; i <= steps; i++) {
        final t = i / steps * 2 * math.pi;
        // Ondulations irrégulières, comme un relevé topographique.
        final wobble = 1 +
            .07 * math.sin(3 * t + ring * .7) +
            .04 * math.sin(5 * t - ring * 1.3);
        final p = center +
            Offset(math.cos(t) * r * 1.25 * wobble, math.sin(t) * r * wobble);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(path..close(), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ContourPainter oldDelegate) => false;
}
