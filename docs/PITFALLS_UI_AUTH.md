# Pièges UI auth (mobile) — producteur = technicien

**Public** : devs mobile.  
**Contexte** : déc. 2026 — l’écran Connexion producteur a divergé plusieurs fois du login technicien (`phone.dart`), ce qui a frustré les relectures UX.

Voir aussi : [`PITFALLS_AUTH_SESSION.md`](./PITFALLS_AUTH_SESSION.md) · [`AUTHENTIFICATION_TECHNICIEN.md`](./AUTHENTIFICATION_TECHNICIEN.md).

---

## Règle d’or

**Toute page auth producteur** (`producer_login.dart`, `producer_register.dart`, et tout futur écran auth du parcours producteur) **doit réutiliser les mêmes widgets / patterns** que `lib/app/modules/activation/phone.dart` :

| Élément | Widget / pattern canonique |
|---|---|
| Fond header | `Scaffold(backgroundColor: AppColors.forest)` + `SafeArea` |
| Retour | `Row(spaceBetween)` + `TextButton.icon` + `Symbols.arrow_back_rounded` + `common.back` (le Row force la largeur plein écran) |
| Alignement header | `Column(crossAxisAlignment: CrossAxisAlignment.start)` — IconTile + titre **à gauche**, jamais centrés |
| Icône titre | `IconTile(..., size: 56, radius: 18, iconSize: 30, fill: true)` lime |
| Titre | `display(30, color: Colors.white)` |
| Feuille | `RisingSheet` → `Column` → `Expanded(FillScroll(…))` + **CTA sticky** |
| Labels | `AuthFieldLabel` (`lib/app/widgets/auth_form.dart`) |
| Champs | `AuthField` (bordure forêt 2 px, halo lime focus) |
| Hint / erreur | `AuthInfoBanner` |
| Action principale | `SwipeCta` **hors** du scroll (`Padding` sous `Expanded`) |
| Entrées | `FadeSlideIn` + `Shake` sur erreur |

Référence visuelle Connexion : mode `LoginMode.password` de `phone.dart` (Retour + téléphone lime + « Connexion » + TÉLÉPHONE / CODE DE CONNEXION + hint + « Glissez pour vous connecter »).

---

## Anti-patterns (ne plus faire)

1. **Centrer IconTile + titre** — **toujours** `CrossAxisAlignment.start` sur le header, **jamais** `Center` / `CrossAxisAlignment.center` autour de l’icône lime et du titre. Le `Row(mainAxisAlignment: spaceBetween)` du bouton Retour (comme `phone.dart`) est **obligatoire** : sans lui la `Column` header se shrink-wrap et la `Column` du `body` (alignement centre par défaut) **centre** tout le bloc.
2. **Inventer un style soft / sticky différent** (CTA dans le scroll « pour éviter le vide macOS », champs Material `TextField` AppBar crème, bordure 1.5, spacing 8/12 custom).
3. **Désactiver le SwipeCta tant que le formulaire est invalide** (`onConfirm: valid ? submit : null`) — le technicien laisse le CTA actif et valide au swipe (`busy ? null : submit`).
4. **Dupliquer `_Field` / `_Banner` locaux** avec des écarts (padding, radius, icônes manquantes) au lieu de `auth_form.dart`.
5. **Oublier le lien miroir** (« Créer un compte » / « Se connecter ») présent sur `phone.dart`.

---

## Checklist avant merge auth UI

- [ ] Capture producteur vs `phone.dart` mode Connexion : même header, mêmes labels uppercase, même bordure forêt, même bandeau sage+info, même SwipeCta sticky.
- [ ] `AuthField` / `AuthFieldLabel` / `AuthInfoBanner` importés depuis `widgets/auth_form.dart` (pas de clone soft).
- [ ] `SwipeCta` **sous** `Expanded(FillScroll)`, pas noyé dans le scroll.
- [ ] `onConfirm: busy ? null : submit` (validation dans `submit`, pas CTA grisé).
- [ ] Seed debug (`auth.prod.seed`) visible hors release, sans reinventer un autre footer.
- [ ] `./tools/check_analyze.sh` = 0 issues.
- [ ] Relance macOS + `./tools/stop_local.sh` en fin de session.

---

## Fiche culture / spinner (lié parcours producteur)

**Symptôme** : fiche « Tomate » (ou autre) = AppBar + spinner central infini, jamais de contenu.

**Cause** : `ProducerCropDetailPage` attendait l’API (`expenses` / `sales` / `stats`) avec `loading == true` plein écran. Si un appel réseau ne revient pas (ex. lecture de body sans timeout), l’UI reste bloquée.

**Règle** : afficher **immédiatement** un shell (`_minimalShell` / catalogue seed) ; enrichir en arrière-plan ; timeout court par appel + filet Timer ; **jamais** de spinner plein écran sans message ni contenu.
