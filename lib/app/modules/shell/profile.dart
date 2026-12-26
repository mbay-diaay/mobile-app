import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../data/legal_texts.dart';
import '../../core/app_theme.dart';
import '../../core/phone_sn.dart';
import '../../routes/app_routes.dart';
import '../../services/tenant_service.dart';
import '../../widgets/choice_sheet.dart';
import '../../widgets/tenant_avatar.dart';
import '../../data/local/app_database.dart';
import '../../services/auth_service.dart';
import '../../services/api_client.dart';
import '../../services/outbox_service.dart';
import '../../services/locale_service.dart';
import '../account/legal.dart' show openExternal;
import '../../services/network_service.dart';
import '../../services/session_service.dart';
import '../../widgets/animations.dart';
import '../../widgets/auth_form.dart' show SenegalFlag;
import '../../widgets/buttons.dart';
import '../../widgets/confirm_sheet.dart';
import '../../widgets/layout.dart';
import 'shell.dart';

/// 24, Profil et paramètres. Le réseau simulé se coupe ici.
/// Les informations viennent de `GET /me` (relu à l'ouverture, gardé hors ligne).
class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  @override
  void initState() {
    super.initState();
    // Après la première image : met le profil à jour sans bloquer l'écran.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(Get.find<SessionService>().loadProfile());
    });
  }

  static String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  /// « 771234567 » → « +221 77 123 45 67 ».
  static String? _phone(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    var d = raw.replaceAll(RegExp(r'\D'), '');
    if (d.startsWith('221') && d.length > 9) d = d.substring(3);
    return '+221 ${PhoneSn.format(d)}';
  }

  /// Confirmation, puis `POST /auth/logout`, effacement local (session, PIN,
  /// profil chiffré) et retour à la connexion du bon rôle.
  /// « Actualiser mes données » : profil (`GET /me`) et, pour le technicien,
  /// l'annuaire des producteurs.
  final _refreshing = false.obs;

  Future<void> _refresh() async {
    if (_refreshing.value) return;
    final s = Get.find<SessionService>();
    _refreshing.value = true;
    try {
      final errors = <ApiException?>[
        await s.loadProfile(),
        if (s.appRole.value != AppRole.producer) await s.refreshProducers(),
      ].whereType<ApiException>().toList();
      if (errors.isEmpty) {
        showToast('profile.refreshDone'.tr, icon: Symbols.check_circle_rounded);
      } else {
        showToast(errors.first.userMessage, icon: Symbols.cloud_off_rounded);
      }
    } finally {
      _refreshing.value = false;
    }
  }

  /// Aide : e-mail (avec version et rôle préremplis) ou appel au CRADESC.
  Future<void> _openHelp() async {
    final s = Get.find<SessionService>();
    final role = s.appRole.value == AppRole.producer
        ? 'role.producer'.tr
        : 'role.tech'.tr;
    final body = Uri.encodeComponent(
        '\n\nMbay Diaay v0.1.0, $role, ${s.profile.value?.name ?? ''}');
    await Get.bottomSheet<void>(
      _HelpSheet(
        onMail: () => openExternal(Uri.parse(
            'mailto:${Cradesc.email}?subject=${Uri.encodeComponent('Aide Mbay Diaay')}&body=$body')),
        onCall: () => openExternal(Uri(scheme: 'tel', path: Cradesc.phoneHref)),
      ),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
  }

  /// Choix de la langue : feuille avec les deux drapeaux.
  Future<void> _pickLanguage() async {
    final locale = Get.find<LocaleService>();
    final picked = await Get.bottomSheet<String>(
      _LanguageSheet(current: locale.code.value),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
    );
    if (picked == null || picked == locale.code.value) return;
    await locale.setLocale(picked);
    showToast(locale.label, icon: Symbols.translate_rounded);
  }

  /// Logo ou initiales de la coopérative affichée.
  Widget? _activeTenantAvatar() {
    final activeId = Get.find<ApiClient>().tenantId;
    final active = Get.find<TenantService>()
        .tenants
        .firstWhereOrNull((t) => t.id == activeId);
    return active == null
        ? null
        : TenantAvatar(name: active.name, logoUrl: active.logoUrl);
  }

  /// Choix de la coopérative active parmi celles liées au compte.
  Future<void> _pickTenant() async {
    final tenants = Get.find<TenantService>();
    final session = Get.find<SessionService>();
    await tenants.refresh();
    final activeId = Get.find<ApiClient>().tenantId;
    final picked = await showChoiceSheet(
      title: 'profile.coopPick'.tr,
      items: [
        for (final t in tenants.tenants)
          ChoiceItem(
              id: t.id,
              label: t.name,
              subtitle: t.code,
              leading: TenantAvatar(name: t.name, logoUrl: t.logoUrl)),
      ],
      selectedId: activeId,
    );
    if (picked == null || picked == activeId) return;
    final tenant = tenants.tenants.firstWhere((t) => t.id == picked);
    await session.switchTenant(tenant);
    // Reconstruit toute la coquille : chaque onglet relit la nouvelle coopérative.
    Get.offAllNamed(Routes.shell);
    showToast(tenant.name, icon: Symbols.apartment_rounded);
  }

  Future<int> _unsentCount() async {
    if (!Get.isRegistered<AppDatabase>()) return 0;
    try {
      final db = Get.find<AppDatabase>();
      final session = Get.find<SessionService>();
      final producer = session.appRole.value == AppRole.producer;
      final account = producer ? session.producerAccountId : '';
      var n = 0;
      for (final e in await db.unfinishedOutbox()) {
        if (await db.outboxVisibleTo(
          entry: e,
          producerSession: producer,
          accountId: account,
        )) {
          n++;
        }
      }
      return n;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _logout() async {
    var unsent = await _unsentCount();
    if (unsent > 0) {
      final sendFirst = await confirmSheet(
        title: 'prod.logoutUnsentTitle'.tr,
        message: unsent == 1
            ? 'prod.logoutUnsentSubOne'.tr
            : 'prod.logoutUnsentSub'.trParams({'n': '$unsent'}),
        confirmLabel: 'prod.logoutSendFirst'.tr,
        cancelLabel: 'prod.logoutAnyway'.tr,
        icon: Symbols.cloud_upload_rounded,
      );
      if (sendFirst) {
        final online = Get.isRegistered<NetworkService>() &&
            Get.find<NetworkService>().online.value;
        if (!online) {
          showToast('prod.logoutNoNetwork'.tr, icon: Symbols.cloud_off_rounded);
          return;
        }
        if (Get.isRegistered<OutboxService>()) {
          await Get.find<OutboxService>().flush();
        }
        unsent = await _unsentCount();
      }
    }
    final ok = await confirmSheet(
      title: 'prod.logoutConfirm'.tr,
      message: unsent > 0
          ? (unsent == 1
              ? 'prod.logoutConfirmUnsentOne'.tr
              : 'prod.logoutConfirmUnsent'.trParams({'n': '$unsent'}))
          : 'prod.logoutConfirmSub'.tr,
      confirmLabel: 'prod.logoutConfirmCta'.tr,
      icon: Symbols.logout_rounded,
      destructive: true,
    );
    if (!ok) return;
    final session = Get.find<SessionService>();
    final producer = session.appRole.value == AppRole.producer;
    // Le serveur ferme la session ; hors ligne, la session locale est
    // effacée quand même.
    if (Get.isRegistered<AuthService>()) {
      await Get.find<AuthService>().logout();
    }
    await session.revoke();
    Get.offAllNamed(producer ? Routes.producerLogin : Routes.phone);
  }

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SessionService>();
    final net = Get.find<NetworkService>();
    final locale = Get.find<LocaleService>();
    // Le producteur n'a pas de code PIN (connexion par téléphone + code) :
    // « Changer mon PIN » et « Verrouiller » lui seraient inutilisables.
    final isProducer = s.appRole.value == AppRole.producer;
    var i = 0;
    Widget row(_Setting o) => FadeSlideIn(
        delay: Motion.stagger(i++, base: 150, step: 50),
        offset: const Offset(30, 0),
        child: o);

    return Column(children: [
      Obx(() {
        // Profil API si connu, sinon le compte gardé sur le téléphone.
        final me = s.profile.value ?? s.producerUser.value;
        final isProducer = me?.role == AuthUser.producerRole ||
            s.appRole.value == AppRole.producer;
        final name = (me?.name.trim().isNotEmpty ?? false)
            ? me!.name.trim()
            : s.technicianFull;
        final coop = me?.scoopName ?? s.scoop;
        final role = isProducer ? 'role.producer'.tr : 'role.tech'.tr;
        final phone = _phone(me?.phone);
        return DarkHeader(
          child: Row(children: [
            FadeSlideIn(
              scale: .3,
              offset: Offset.zero,
              curve: Curves.elasticOut,
              duration: const Duration(milliseconds: 1100),
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                    color: AppColors.lime,
                    borderRadius: BorderRadius.circular(26)),
                alignment: Alignment.center,
                child: Text(_initials(name),
                    style: jakarta(27,
                        weight: FontWeight.w800, color: AppColors.forest)),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: jakarta(24,
                            weight: FontWeight.w800,
                            color: Colors.white,
                            tracking: -.02)),
                    Text(coop.isEmpty ? role : '$role, $coop',
                        style: jakarta(14,
                            weight: FontWeight.w600,
                            color: AppColors.white(.75))),
                    if (phone != null) ...[
                      const SizedBox(height: 4),
                      Text(phone, style: mono(13, color: AppColors.white(.6))),
                    ] else if (me?.hasRealEmail ?? false) ...[
                      const SizedBox(height: 4),
                      Text(me!.email,
                          style: mono(13, color: AppColors.white(.6))),
                    ],
                  ]),
            ),
          ]),
        );
      }),
      Expanded(
        // La liste des coopératives peut arriver après l'ouverture du profil.
        child: Obx(() {
          final canSwitch =
              !isProducer && Get.find<TenantService>().tenants.length > 1;
          i = 0;
          return ListView(
            physics: const BouncingScrollPhysics(),
            padding:
                EdgeInsets.fromLTRB(16, 12, 16, ShellView.bottomInset(context)),
            children: [
              _Group(children: [
                row(_Setting(
                  icon: Symbols.edit_rounded,
                  title: 'profile.edit'.tr,
                  sub: 'profile.editSub'.tr,
                  onTap: () => Get.toNamed(Routes.accountEdit),
                )),
                if (canSwitch)
                  row(_Setting(
                    icon: Symbols.apartment_rounded,
                    leading: _activeTenantAvatar(),
                    title: 'profile.coop'.tr,
                    subWidget: Obx(() => Text(
                          s.profile.value?.scoopName ?? s.scoop,
                          style: jakarta(13, color: AppColors.muted),
                        )),
                    onTap: _pickTenant,
                  )),
                if (!isProducer)
                  row(_Setting(
                    icon: Symbols.hub_rounded,
                    title: 'profile.perimeter'.tr,
                    sub: 'profile.perimeterSub'.tr,
                    onTap: () => Get.toNamed(Routes.techPerimeter),
                  )),
                if (Get.find<SessionService>().appRole.value ==
                    AppRole.producer)
                  row(_Setting(
                    icon: Symbols.badge_rounded,
                    title: 'profile.fiche'.tr,
                    sub: 'profile.ficheSub'.tr,
                    onTap: () => Get.toNamed(Routes.accountFiche),
                  )),
                if (!isProducer)
                  row(_Setting(
                    icon: Symbols.pin_rounded,
                    title: 'profile.pin'.tr,
                    sub: 'profile.pinSub'.tr,
                    onTap: () =>
                        Get.toNamed(Routes.pinCreate, arguments: 'change'),
                  )),
                row(_Setting(
                  icon: Symbols.translate_rounded,
                  title: 'profile.language'.tr,
                  subWidget: Obx(() => Text(
                        locale.label,
                        style: jakarta(13, color: AppColors.muted),
                      )),
                  onTap: _pickLanguage,
                )),
                // Synchronisation : vrai état du réseau + envois en attente.
                row(_Setting(
                  icon: Symbols.sync_rounded,
                  title: 'profile.sync'.tr,
                  subWidget: Obx(() {
                    final n = s.pending.length;
                    final net0 = net.online.value
                        ? 'profile.online'.tr
                        : 'profile.offline'.tr;
                    return Text(
                      n == 0
                          ? 'profile.syncAllSent'.trParams({'net': net0})
                          : 'profile.syncPending'
                              .trParams({'net': net0, 'n': '$n'}),
                      style: jakarta(13,
                          color: n == 0 ? AppColors.muted : AppColors.amberIcon,
                          weight: n == 0 ? FontWeight.w400 : FontWeight.w700),
                    );
                  }),
                  trailing: Obx(() => _NetDot(online: net.online.value)),
                  onTap: () => Get.toNamed(Routes.sync),
                )),
                row(_Setting(
                  icon: Symbols.support_agent_rounded,
                  title: 'profile.helpContact'.tr,
                  sub: 'profile.helpContactSub'.tr,
                  last: true,
                  onTap: _openHelp,
                )),
              ]),
              const SizedBox(height: 12),
              _Group(children: [
                row(_Setting(
                  icon: Symbols.policy_rounded,
                  title: 'profile.legal'.tr,
                  sub: 'profile.legalSub'.tr,
                  last: true,
                  onTap: () => Get.toNamed(Routes.legal),
                )),
              ]),
              const SizedBox(height: 12),
              _Group(children: [
                row(_Setting(
                  icon: Symbols.refresh_rounded,
                  title: 'profile.refresh'.tr,
                  subWidget: Obx(() => Text(
                        _refreshing.value
                            ? 'profile.refreshBusy'.tr
                            : (isProducer
                                ? 'profile.refreshSubProducer'.tr
                                : 'profile.refreshSubTech'.trParams({
                                    'count': '${s.activeProducers.length}',
                                  })),
                        style: jakarta(13, color: AppColors.muted),
                      )),
                  trailing: Obx(() => _refreshing.value
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                              strokeWidth: 2.4, color: AppColors.forest),
                        )
                      : const SizedBox.shrink()),
                  last: isProducer,
                  onTap: _refresh,
                )),
                if (!isProducer)
                  row(_Setting(
                    icon: Symbols.lock_rounded,
                    title: 'profile.lock'.tr,
                    sub: 'profile.lockSub'.tr,
                    onTap: () => Get.offAllNamed(Routes.unlock),
                  )),
                row(_Setting(
                  icon: Symbols.wifi_rounded,
                  title: 'profile.network'.tr,
                  subWidget: Obx(() => Text(
                        net.simulatedOffline.value || !net.online.value
                            ? 'profile.networkOff'.tr
                            : 'profile.networkOn'.tr,
                        style: jakarta(13, color: AppColors.muted),
                      )),
                  last: true,
                  onTap: () {
                    net.toggle();
                    showToast(
                      net.online.value
                          ? 'offline.toastOn'.tr
                          : 'offline.toastOff'.tr,
                      icon: net.online.value
                          ? Symbols.wifi_rounded
                          : Symbols.wifi_off_rounded,
                    );
                  },
                )),
              ]),
              const SizedBox(height: 14),
              FadeSlideIn(
                delay: Motion.stagger(i++, base: 150, step: 50),
                offset: const Offset(30, 0),
                child: _LogoutButton(onTap: _logout),
              ),
              const SizedBox(height: 16),
              Center(
                  child:
                      Text('v0.1.0', style: mono(11, color: AppColors.gray))),
            ],
          );
        }),
      ),
    ]);
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(22)),
        child: Column(children: children),
      );
}

class _Setting extends StatelessWidget {
  const _Setting({
    required this.icon,
    required this.title,
    this.sub,
    this.subWidget,
    this.trailing,
    this.onTap,
    this.last = false,
    this.leading,
  });

  /// Remplace l'icône (logo d'une coopérative…).
  final Widget? leading;

  final IconData icon;
  final String title;
  final String? sub;
  final Widget? subWidget;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool last;

  @override
  Widget build(BuildContext context) => Pressable(
        scale: .97,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: last
                ? null
                : const Border(bottom: BorderSide(color: AppColors.divider)),
          ),
          child: Row(children: [
            leading ??
                IconTile(icon,
                    size: 44,
                    radius: 14,
                    bg: AppColors.sage,
                    fg: AppColors.forest,
                    iconSize: 23),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: jakarta(16,
                            weight: FontWeight.w800, color: AppColors.ink)),
                    subWidget ??
                        Text(sub ?? '',
                            style: jakarta(13, color: AppColors.muted)),
                  ]),
            ),
            trailing ??
                const Sym(Symbols.chevron_right_rounded,
                    size: 24, color: AppColors.faint),
          ]),
        ),
      );
}

/// Bouton « Se déconnecter » : pleine largeur, bien visible, en rouge doux.
class _LogoutButton extends StatelessWidget {
  const _LogoutButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'prod.profile.logout'.tr,
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: Container(
          height: 60,
          decoration: BoxDecoration(
            color: AppColors.redSoft,
            borderRadius: BorderRadius.circular(18),
          ),
          alignment: Alignment.center,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Sym(Symbols.logout_rounded,
                size: 23, color: AppColors.redInk),
            const SizedBox(width: 10),
            Text('prod.profile.logout'.tr,
                style: jakarta(15,
                    weight: FontWeight.w800, color: AppColors.redInk)),
          ]),
        ),
      ),
    );
  }
}

/// Feuille « Langue » : Français / Wolof, chacun avec son drapeau.
class _LanguageSheet extends StatefulWidget {
  const _LanguageSheet({required this.current});
  final String current;

  @override
  State<_LanguageSheet> createState() => _LanguageSheetState();
}

class _LanguageSheetState extends State<_LanguageSheet> {
  late String _code = widget.current;

  void _choose(String code) {
    HapticFeedback.selectionClick();
    setState(() => _code = code);
    // Laisse voir la coche avant de fermer.
    Future.delayed(const Duration(milliseconds: 280), () {
      if (mounted) Get.back(result: code);
    });
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.fromLTRB(
            18, 10, 18, 18 + MediaQuery.paddingOf(context).bottom),
        decoration: const BoxDecoration(
          color: AppColors.cream,
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 5,
                decoration: BoxDecoration(
                    color: AppColors.handle,
                    borderRadius: BorderRadius.circular(9)),
              ),
            ),
            const SizedBox(height: 18),
            Text('locale.pickTitle'.tr,
                style: display(24, color: AppColors.ink)),
            const SizedBox(height: 4),
            Text('locale.pickSub'.tr,
                style: jakarta(14,
                    weight: FontWeight.w600, color: AppColors.muted)),
            const SizedBox(height: 18),
            FadeSlideIn(
              child: _LanguageCard(
                flag: const _FranceFlag(width: 52),
                title: 'locale.fr'.tr,
                sub: 'locale.frSub'.tr,
                selected: _code == 'fr',
                onTap: () => _choose('fr'),
              ),
            ),
            const SizedBox(height: 10),
            FadeSlideIn(
              delay: Motion.stagger(1),
              child: _LanguageCard(
                flag: const SenegalFlag(width: 52),
                title: 'locale.wo'.tr,
                sub: 'locale.woSub'.tr,
                selected: _code == 'wo',
                onTap: () => _choose('wo'),
              ),
            ),
          ],
        ),
      );
}

class _LanguageCard extends StatelessWidget {
  const _LanguageCard({
    required this.flag,
    required this.title,
    required this.sub,
    required this.selected,
    required this.onTap,
  });

  final Widget flag;
  final String title;
  final String sub;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: Motion.medium,
          curve: Motion.smooth,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: selected ? AppColors.forest : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
                color: selected ? AppColors.forest : AppColors.sand,
                width: 1.5),
          ),
          child: Row(children: [
            flag,
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: jakarta(18,
                          weight: FontWeight.w800,
                          color: selected ? Colors.white : AppColors.ink)),
                  const SizedBox(height: 2),
                  Text(sub,
                      style: jakarta(13,
                          color: selected
                              ? AppColors.white(.7)
                              : AppColors.muted)),
                ],
              ),
            ),
            AnimatedScale(
              scale: selected ? 1 : 0,
              duration: Motion.medium,
              curve: Curves.easeOutBack,
              child: Container(
                width: 30,
                height: 30,
                decoration: const BoxDecoration(
                    color: AppColors.lime, shape: BoxShape.circle),
                child: const Sym(Symbols.check_rounded,
                    size: 20, color: AppColors.forest),
              ),
            ),
          ]),
        ),
      );
}

/// Drapeau français (bleu, blanc, rouge), même gabarit que [SenegalFlag].
class _FranceFlag extends StatelessWidget {
  const _FranceFlag({this.width = 28});
  final double width;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'France',
        child: Container(
          width: width,
          height: width * 2 / 3,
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
            child: const Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: ColoredBox(color: Color(0xFF0055A4))),
                  Expanded(child: ColoredBox(color: Colors.white)),
                  Expanded(child: ColoredBox(color: Color(0xFFEF4135))),
                ]),
          ),
        ),
      );
}

/// Pastille d'état réseau (vert en ligne, orange hors ligne).
class _NetDot extends StatelessWidget {
  const _NetDot({required this.online});
  final bool online;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: online ? AppColors.sage : AppColors.amberIconBg,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: online ? AppColors.green : AppColors.orange,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(online ? 'profile.online'.tr : 'profile.offline'.tr,
              style: jakarta(12,
                  weight: FontWeight.w800,
                  color: online ? AppColors.forest : AppColors.amberInk)),
        ]),
      );
}

/// Feuille « Aide et contact » : écrire ou appeler le CRADESC.
class _HelpSheet extends StatelessWidget {
  const _HelpSheet({required this.onMail, required this.onCall});
  final VoidCallback onMail;
  final VoidCallback onCall;

  @override
  Widget build(BuildContext context) {
    Widget action(IconData icon, String title, String sub, VoidCallback onTap,
            {bool dark = false}) =>
        Pressable(
          onTap: () {
            Get.back();
            onTap();
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: dark ? AppColors.forest : Colors.white,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(children: [
              IconTile(icon,
                  size: 48,
                  radius: 16,
                  bg: dark ? AppColors.lime : AppColors.sage,
                  iconSize: 24),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: jakarta(17,
                            weight: FontWeight.w800,
                            color: dark ? Colors.white : AppColors.ink)),
                    const SizedBox(height: 2),
                    Text(sub,
                        style: jakarta(13,
                            color:
                                dark ? AppColors.white(.7) : AppColors.muted)),
                  ],
                ),
              ),
              Sym(Symbols.chevron_right_rounded,
                  size: 24,
                  color: dark ? AppColors.white(.6) : AppColors.faint),
            ]),
          ),
        );
    return Container(
      padding: EdgeInsets.fromLTRB(
          18, 10, 18, 18 + MediaQuery.paddingOf(context).bottom),
      decoration: const BoxDecoration(
        color: AppColors.cream,
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 5,
              decoration: BoxDecoration(
                  color: AppColors.handle,
                  borderRadius: BorderRadius.circular(9)),
            ),
          ),
          const SizedBox(height: 18),
          Text('profile.helpTitle'.tr,
              style: display(24, color: AppColors.ink)),
          const SizedBox(height: 4),
          Text('profile.helpLead'.tr,
              style: jakarta(14, color: AppColors.muted)),
          const SizedBox(height: 18),
          FadeSlideIn(
            child: action(Symbols.call_rounded, 'profile.helpCall'.tr,
                Cradesc.phone, onCall,
                dark: true),
          ),
          const SizedBox(height: 10),
          FadeSlideIn(
            delay: Motion.stagger(1),
            child: action(Symbols.mail_rounded, 'profile.helpMail'.tr,
                Cradesc.email, onMail),
          ),
        ],
      ),
    );
  }
}
