part of 'phone.dart';

/// Carte technicien « vivante » (initiales, nom, coopérative, numéro,
/// progression), prévue pour l’inscription. Mise de côté à la demande :
/// l’inscription utilise désormais `register_flow.dart` (partagé avec le
/// producteur). À rebrancher dans `_IdentityScreen` si on la veut.

/// Carte technicien : se remplit en direct pendant la saisie.
/// Désactivée pour l’instant (appel commenté dans le formulaire).
// ignore: unused_element
class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.c});

  final PhoneController c;

  @override
  Widget build(BuildContext context) {
    final first = c.first.text.trim();
    final last = c.last.text.trim();
    final name = '$first $last'.trim();
    final initials = [first, last]
        .where((p) => p.isNotEmpty)
        .map((p) => p[0].toUpperCase())
        .join();
    final coop = c.selectedScoopName;
    final phoneOk = c.phone.text.trim().isNotEmpty;
    final filled = c.filledCount;
    const total = 7;
    final ghost = AppColors.white(.35);

    return Semantics(
      label: 'Aperçu de votre carte technicien, $filled champs sur $total '
          'remplis',
      excludeSemantics: true,
      child: Transform.rotate(
        angle: -.018,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppColors.forestLight,
                AppColors.forest,
                AppColors.forestDeep
              ],
              stops: [0, .45, 1],
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.forest.withValues(alpha: .35),
                blurRadius: 30,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: Stack(children: [
            // Symbole en filigrane.
            const Positioned(
              right: -34,
              bottom: -40,
              child: Opacity(
                opacity: .08,
                child: BrandLogo(
                  variant: BrandLogoVariant.inverse,
                  size: 170,
                  wordmark: false,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Text('CARTE TECHNICIEN',
                        style: jakarta(10.5,
                            weight: FontWeight.w800,
                            tracking: .18,
                            color: AppColors.lime)),
                    const Spacer(),
                    const SenegalFlag(width: 22),
                  ]),
                  const SizedBox(height: 18),
                  Row(children: [
                    AnimatedContainer(
                      duration: Motion.medium,
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: initials.isEmpty
                            ? AppColors.white(.1)
                            : AppColors.lime,
                        border:
                            Border.all(color: AppColors.white(.25), width: 1.5),
                      ),
                      alignment: Alignment.center,
                      child: AnimatedSwitcher(
                        duration: Motion.medium,
                        child: initials.isEmpty
                            ? Sym(Symbols.person_rounded,
                                key: const ValueKey('p'),
                                size: 28,
                                color: AppColors.white(.6))
                            : Text(initials,
                                key: ValueKey(initials),
                                style: display(22, color: AppColors.forest)),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name.isEmpty ? 'Prénom Nom' : name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: display(22,
                                color: name.isEmpty ? ghost : Colors.white),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            coop ?? 'Coopérative à choisir',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: jakarta(13,
                                weight: FontWeight.w600,
                                color: coop == null
                                    ? ghost
                                    : AppColors.white(.78)),
                          ),
                        ],
                      ),
                    ),
                  ]),
                  const SizedBox(height: 18),
                  Text(
                    phoneOk ? '+221 ${c.phone.text}' : '+221 ·· ··· ·· ··',
                    style: mono(16,
                        weight: FontWeight.w600,
                        color: phoneOk ? Colors.white : ghost),
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: Stack(children: [
                          Container(height: 6, color: AppColors.white(.12)),
                          AnimatedFractionallySizedBox(
                            duration: Motion.slow,
                            curve: Motion.smooth,
                            widthFactor: filled / total,
                            child: Container(height: 6, color: AppColors.lime),
                          ),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      filled == total
                          ? 'Prête'
                          : '${(filled * 100 / total).round()} %',
                      style: jakarta(12,
                          weight: FontWeight.w800,
                          color: filled == total
                              ? AppColors.lime
                              : AppColors.white(.7)),
                    ),
                  ]),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
