import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/legal_texts.dart';
import '../../routes/app_routes.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/layout.dart';

/// Ouvre un lien externe (site, e-mail, téléphone) ; message si impossible.
Future<bool> openExternal(Uri uri) async {
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) {
      showToast(
          'Impossible d\'ouvrir ${uri.scheme == 'mailto' ? 'la messagerie' : 'le lien'}.',
          icon: Symbols.error_rounded);
    }
    return ok;
  } catch (e) {
    debugPrint('[ERROR][openExternal] $e');
    showToast('Impossible d\'ouvrir le lien.', icon: Symbols.error_rounded);
    return false;
  }
}

/// En-tête vert commun aux pages légales : retour, titre, sous-titre.
class LegalHeader extends StatelessWidget {
  const LegalHeader({super.key, required this.title, this.sub, this.chip});

  final String title;
  final String? sub;
  final String? chip;

  @override
  Widget build(BuildContext context) => DarkHeader(
        padding: const EdgeInsets.fromLTRB(16, 6, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              button: true,
              label: 'Retour',
              excludeSemantics: true,
              child: Pressable(
                onTap: Get.back,
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.white(.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Sym(Symbols.arrow_back_rounded,
                      size: 22, color: Colors.white),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(title, style: display(28, color: Colors.white, height: 1.1)),
            if (sub != null) ...[
              const SizedBox(height: 8),
              Text(sub!,
                  style: jakarta(14,
                      weight: FontWeight.w500,
                      color: AppColors.white(.78),
                      height: 1.45)),
            ],
            if (chip != null) ...[
              const SizedBox(height: 14),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.lime,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(chip!,
                    style: jakarta(12,
                        weight: FontWeight.w800, color: AppColors.forest)),
              ),
            ],
          ],
        ),
      );
}

/// Profil › Légal : confidentialité, conditions, mentions, suppression du compte.
class LegalMenuView extends StatelessWidget {
  const LegalMenuView({super.key});

  @override
  Widget build(BuildContext context) {
    var i = 0;
    Widget row(Widget child) => FadeSlideIn(
          delay: Motion.stagger(i++, base: 120, step: 50),
          offset: const Offset(30, 0),
          child: child,
        );
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: Column(children: [
          const LegalHeader(
            title: 'Légal',
            sub: 'Vos données, les règles d\'utilisation et votre compte.',
          ),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                  16, 20, 16, 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                _Box(children: [
                  row(_MenuRow(
                    icon: Symbols.shield_person_rounded,
                    title: 'Politique de confidentialité',
                    sub: 'Quelles données, pourquoi, vos droits',
                    onTap: () =>
                        Get.toNamed(Routes.legalDoc, arguments: privacyPolicy),
                  )),
                  row(_MenuRow(
                    icon: Symbols.gavel_rounded,
                    title: 'Conditions d\'utilisation',
                    sub: 'Les règles pour utiliser l\'application',
                    onTap: () =>
                        Get.toNamed(Routes.legalDoc, arguments: termsOfUse),
                  )),
                  row(_MenuRow(
                    icon: Symbols.info_rounded,
                    title: 'Mentions légales',
                    sub: 'Éditeur, hébergeur, propriété',
                    last: true,
                    onTap: () =>
                        Get.toNamed(Routes.legalDoc, arguments: legalNotice),
                  )),
                ]),
                const SizedBox(height: 14),
                _Box(children: [
                  row(_MenuRow(
                    icon: Symbols.mail_rounded,
                    title: 'Contacter le CRADESC',
                    sub: Cradesc.email,
                    onTap: () => openExternal(Uri(
                        scheme: 'mailto',
                        path: Cradesc.email,
                        query:
                            'subject=${Uri.encodeComponent('Mbay Diaay — question')}')),
                  )),
                  row(_MenuRow(
                    icon: Symbols.call_rounded,
                    title: 'Appeler le CRADESC',
                    sub: Cradesc.phone,
                    last: true,
                    onTap: () => openExternal(
                        Uri(scheme: 'tel', path: Cradesc.phoneHref)),
                  )),
                ]),
                const SizedBox(height: 14),
                _Box(children: [
                  row(_MenuRow(
                    icon: Symbols.person_remove_rounded,
                    title: 'Supprimer mon compte',
                    sub: 'Demande définitive, avec confirmation',
                    bg: AppColors.redSoft,
                    ink: AppColors.redInk,
                    last: true,
                    onTap: () => Get.toNamed(Routes.accountDelete),
                  )),
                ]),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(22)),
        child: Column(children: children),
      );
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
    this.bg = AppColors.sage,
    this.ink = AppColors.ink,
    this.last = false,
  });

  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;
  final Color bg;
  final Color ink;
  final bool last;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: last
                ? null
                : const Border(bottom: BorderSide(color: AppColors.divider)),
          ),
          child: Row(children: [
            IconTile(icon,
                size: 44,
                radius: 14,
                bg: bg,
                fg: ink == AppColors.ink ? AppColors.forest : ink,
                iconSize: 23),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: jakarta(16, weight: FontWeight.w800, color: ink)),
                  const SizedBox(height: 2),
                  Text(sub, style: jakarta(13, color: AppColors.muted)),
                ],
              ),
            ),
            const Sym(Symbols.chevron_right_rounded,
                size: 24, color: AppColors.faint),
          ]),
        ),
      );
}

/// Lecture d'un texte légal (hors ligne), avec lien vers la version en ligne.
class LegalDocView extends StatelessWidget {
  const LegalDocView({super.key});

  @override
  Widget build(BuildContext context) {
    final doc =
        Get.arguments is LegalDoc ? Get.arguments as LegalDoc : privacyPolicy;
    return StatusBarStyle(
      dark: true,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: Column(children: [
          LegalHeader(
            title: doc.title,
            chip: 'Mise à jour le ${doc.updatedAt}',
          ),
          Expanded(
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                  16, 18, 16, 28 + MediaQuery.paddingOf(context).bottom),
              children: [
                if (doc.draft)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.amberIconBg,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(children: [
                      const Sym(Symbols.edit_note_rounded,
                          size: 22, color: AppColors.amberIcon),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                            'Texte provisoire, en cours de validation par le CRADESC.',
                            style: jakarta(13,
                                weight: FontWeight.w700,
                                color: AppColors.amberInk)),
                      ),
                    ]),
                  ),
                Text(doc.lead,
                    style: jakarta(15,
                        weight: FontWeight.w500,
                        color: AppColors.inkSoft,
                        height: 1.6)),
                const SizedBox(height: 16),
                for (var k = 0; k < doc.sections.length; k++)
                  FadeSlideIn(
                    delay: Motion.stagger(k, base: 80, step: 40),
                    child: _SectionCard(index: k + 1, section: doc.sections[k]),
                  ),
                if (doc.onlineUrl != null) ...[
                  const SizedBox(height: 6),
                  Pressable(
                    onTap: () => openExternal(Uri.parse(doc.onlineUrl!)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: AppColors.sage,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Sym(Symbols.open_in_new_rounded,
                              size: 20, color: AppColors.forest),
                          const SizedBox(width: 8),
                          Text('Voir la version en ligne',
                              style: jakarta(15,
                                  weight: FontWeight.w800,
                                  color: AppColors.forest)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.index, required this.section});

  final int index;
  final LegalSection section;

  @override
  Widget build(BuildContext context) {
    final body = jakarta(14.5, color: AppColors.inkSoft, height: 1.6);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.lime,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text('$index',
                  style: jakarta(13,
                      weight: FontWeight.w800, color: AppColors.forest)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(section.title,
                  style: jakarta(17,
                      weight: FontWeight.w800,
                      color: AppColors.ink,
                      height: 1.3)),
            ),
          ]),
          const SizedBox(height: 10),
          for (final p in section.paragraphs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(p, style: body),
            ),
          for (final it in section.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 10),
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                        color: AppColors.forest, shape: BoxShape.circle),
                  ),
                ),
                Expanded(child: Text(it, style: body)),
              ]),
            ),
          for (final (label, text) in section.rows)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: jakarta(13.5,
                          weight: FontWeight.w800, color: AppColors.forest)),
                  const SizedBox(height: 3),
                  Text(text, style: body),
                ],
              ),
            ),
          if (section.contact) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.sage,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${Cradesc.acronym} · ${Cradesc.address}',
                      style: jakarta(13.5,
                          weight: FontWeight.w700, color: AppColors.forest)),
                  const SizedBox(height: 8),
                  Pressable(
                    onTap: () => openExternal(
                        Uri(scheme: 'mailto', path: Cradesc.email)),
                    child: Text(Cradesc.email,
                        style: jakarta(14.5,
                            weight: FontWeight.w800,
                            color: AppColors.forestLight)),
                  ),
                  const SizedBox(height: 6),
                  Pressable(
                    onTap: () => openExternal(
                        Uri(scheme: 'tel', path: Cradesc.phoneHref)),
                    child: Text(Cradesc.phone,
                        style: jakarta(14.5,
                            weight: FontWeight.w800,
                            color: AppColors.forestLight)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
