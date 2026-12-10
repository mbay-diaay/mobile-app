import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../core/app_theme.dart';
import 'animations.dart';
import 'buttons.dart';

/// Ton du bandeau auth (info / attente / erreur) — partagé tech + producteur.
enum AuthBannerTone { info, waiting, error }

/// Label uppercase des champs auth (`TÉLÉPHONE`, `CODE DE CONNEXION`…).
class AuthFieldLabel extends StatelessWidget {
  const AuthFieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: jakarta(11,
          weight: FontWeight.w700, tracking: .06, color: AppColors.muted));
}

/// Champ auth : bordure forêt 2 px, halo lime au focus (même rendu que phone.dart).
class AuthField extends StatefulWidget {
  const AuthField({
    super.key,
    required this.controller,
    required this.focus,
    required this.hint,
    required this.icon,
    required this.onChanged,
    required this.onSubmitted,
    this.onText,
    this.keyboard,
    this.formatters,
    this.obscure = false,
    this.trailing,
  });

  final TextEditingController controller;
  final FocusNode focus;
  final String hint;
  final IconData icon;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;
  final ValueChanged<String>? onText;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final bool obscure;
  final Widget? trailing;

  @override
  State<AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<AuthField> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focused = widget.focus.hasFocus;
    widget.focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(covariant AuthField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focus != widget.focus) {
      oldWidget.focus.removeListener(_onFocus);
      widget.focus.addListener(_onFocus);
      _focused = widget.focus.hasFocus;
    }
  }

  @override
  void dispose() {
    try {
      widget.focus.removeListener(_onFocus);
    } catch (_) {}
    super.dispose();
  }

  void _onFocus() {
    if (!mounted) return;
    try {
      final next = widget.focus.hasFocus;
      if (next != _focused) setState(() => _focused = next);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: Motion.medium,
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.forest, width: 2),
        boxShadow: _focused
            ? [
                BoxShadow(
                    color: AppColors.lime.withValues(alpha: .7),
                    spreadRadius: 4)
              ]
            : const [],
      ),
      child: Row(children: [
        Sym(widget.icon, size: 22, color: AppColors.forest),
        const SizedBox(width: 12),
        Expanded(
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focus,
            keyboardType: widget.keyboard,
            inputFormatters: widget.formatters,
            obscureText: widget.obscure,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction:
                widget.obscure ? TextInputAction.done : TextInputAction.next,
            onChanged: (v) {
              if (widget.onText != null) {
                widget.onText!(v);
              } else {
                widget.onChanged();
              }
            },
            onSubmitted: (_) => widget.onSubmitted(),
            style: jakarta(16, weight: FontWeight.w700),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: widget.hint,
              hintStyle: jakarta(15, color: AppColors.muted),
            ),
          ),
        ),
        if (widget.trailing != null) widget.trailing!,
      ]),
    );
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
            : (success
                ? Symbols.check_circle_rounded
                : Symbols.info_rounded));
    return AnimatedContainer(
      duration: Motion.medium,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Sym(icon, size: 20, color: fg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message ?? hint,
                  style: jakarta(13,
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
    );
  }
}
