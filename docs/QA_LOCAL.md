# Q&A local — où regarder / quoi tester

**Date** : 9 déc. 2026 · App lancée en debug **macOS** depuis `mbay-diaay-mobile`.

> **Pièges auth / seed / navigation GetX** (FocusNode, session expirée seed, `_dependents.isEmpty`, overflow dropdown) : [`PITFALLS_AUTH_SESSION.md`](./PITFALLS_AUTH_SESSION.md).

## Où est l’appli ouverte

| Élément | Valeur |
|---|---|
| Projet | `/Users/moha/Dev/mbay-diaay-mobile` |
| Device | **macOS** (desktop) — seul device connecté (pas de simulateur iOS/Android branché) |
| Binaire | `/Users/moha/Dev/mbay-diaay-mobile/build/macos/Build/Products/Debug/mbay_diaay.app` |
| API | `https://api.mbaydiaay.com/v1` |
| Relancer | `cd /Users/moha/Dev/mbay-diaay-mobile && flutter run -d macos --dart-define=API_URL=https://api.mbaydiaay.com/v1` |
| Au premier plan | `open build/macos/Build/Products/Debug/mbay_diaay.app` (Dock / Spotlight : **mbay_diaay**) |
| **Éteindre** | `./tools/stop_local.sh` — **OBLIGATOIRE** : tue `flutter run` + `mbay_diaay` + `frontend_server` (fermer la fenêtre seule → Flutter **respawn** l’app) |

> Note : Flutter a pu logger `Failed to foreground app` — l’app tourne quand même ; `open` ci‑dessus la ramène devant. **Après tout Q&A / fin de session** : toujours `./tools/stop_local.sh`, puis re-vérifier ~3 s (`pgrep -lf 'mbay_diaay|flutter run'`). Interdit de laisser `flutter run` en background. Règle agents : `.cursor/rules/stop-local-flutter.mdc`.

**État au 9 déc. 2026** : correctifs seed (plus d’expulsion 401), overflow GIE, et doc sans secrets. Binaire debug macOS à reconstruire après ces changements.

## Comptes pour tester (copier‑coller)

Deux familles **à ne pas confondre** :

- **Seed local** = aucune API, données fictives en mémoire/Keychain. Boutons visibles **uniquement en debug** (`kDebugMode` / `!kReleaseMode`) — c’est le cas de l’app macOS lancée ici. **C’est le chemin recommandé pour le Q&A.** Le PIN **`1234`** est local (pas un mot de passe API).
- **Compte API (recette)** = `https://api.mbaydiaay.com/v1`. Identifiants **non commités** ici — les demander à **Produit / Aldrich** (voir `mbay-diaay-api/docs/COMPTES_RECETTE.md` en interne, hors copie dans ce dépôt mobile).

### A. Seed local (sans API) — fonctionne hors ligne

| Profil | Identifiants | Où cliquer dans l’UI | Ce qu’on obtient |
|---|---|---|---|
| **Technicien — Fatou Sarr** | aucun champ à remplir · PIN local **`1234`** · affichage technique `…@cradesc.example` · SCOOP Démo Niayes | RoleGate → **Technicien** → Inscription **ou** Connexion → en bas : **« Accès seed local · Fatou Sarr (PIN 1234) »** | Shell technicien 6 onglets + catalogue démo — **sans bascule Reconnexion** (jeton `local:seed-tech`) |
| **Producteur — Aïssa Diop** | aucun champ à remplir · téléphone affiché **`77 000 00 00`** · SCOOP Démo Niayes | RoleGate → **Producteur** → écran d’accueil **ou** Connexion → **« Accès seed local · Aïssa Diop (…) »** | Shell producteur 5 onglets + catalogue fictif |
| **Producteur local créé à la main** | téléphone sénégalais libre (ex. `77 123 45 67`) + **code 5 chiffres** de votre choix | RoleGate → Producteur → **Inscription** ; si l’API refuse/absente, compte Keychain + **Connexion** avec les mêmes téléphone + code | Session `local:` (pas de sync serveur) |

Détails utiles :

- Le PIN seed technicien est `1234` (`SessionService.defaultPin`) — **ce n’est pas** un code de connexion API à 5 chiffres. 3 erreurs → écran bloqué.
- Ne pas saisir `1234` dans « CODE DE CONNEXION » en espérant une auth API : utiliser le **bouton seed**.
- Changer de profil : Profil → « Changer de rôle » (revient au RoleGate).
- Pack captures (facultatif) : `flutter run -d macos --dart-define=CAPTURE_TOUR=true` enchaîne les écrans avec le seed Fatou.

### B. Comptes API / recette

**Ne pas documenter d’e-mail / mot de passe / OTP prod dans ce fichier.**

Demander à **Produit** :

1. Un technicien déjà validé (téléphone SN + code 5 chiffres).
2. Un producteur validé (+ éventuellement un non relié NOT_LINKED).
3. Accès éventuel au mode e-mail de test (debug) : identifiants + OTP fournis hors git.
4. Confirmation que le seed API démo est rejoué si le parcours e-mail est requis.

Aucun compte **téléphone + code 5 chiffres** validé par une coopérative n’est versionné ici : le parcours API nominal terrain dépend du provisioning Produit.

**Seed API producteur (données `/me/*`)** — identifiants via env uniquement :

```bash
export PRODUCER_PHONE='…' PRODUCER_CODE='…'
./tools/seed_producer_demo.sh
```

Brief Aldrich (exigences BDD / parcelles GPS) : [`ALDRICH_SEED_PRODUCTEUR.md`](./ALDRICH_SEED_PRODUCTEUR.md).

## Parcours pas à pas depuis le RoleGate

**Technicien (seed)**
1. Splash → **RoleGate** (si déjà activé : PIN direct ; faire Profil → Changer de rôle pour revenir).
2. Carte **Technicien** → **AuthIntent** (« Je suis nouveau » / « J’ai déjà un compte »).
3. Bouton **« Accès seed local · Fatou Sarr (PIN 1234) »** → shell d’accueil (pas de PIN à cette étape).
4. Vérifier : Accueil, Producteurs, Carte, À compléter, Production, Profil — **rester connecté** (pas de Reconnexion auto).
5. Nouveau producteur → formulaire → succès « Dossier soumis ».
6. Régression PIN : Profil → verrou, puis PIN `1234`, puis 3 PIN faux → écran bloqué.

**Technicien — inscription API (aligné dashboard « Ajouter un technicien »)**
1. RoleGate → Technicien → **Je suis nouveau** (ou depuis Reconnexion : **« Créer un compte »**).
2. Remplir : prénom / nom (≥ 2 car.), sexe F/H, téléphone SN, **coopérative / GIE via feuille pleine largeur** (pas dropdown serré), code 5 chiffres × 2. CTA Swipe **sticky** toujours visible.
3. Glisser « m’inscrire » → écran dédié **« Demande envoyée à [coop] »** (suite + qui valide) → glisser vers **Connexion**.
4. Tant que la coop n’a pas validé : message ambre + CTA (« Compris » / « Changer de coop »), pas seulement un rouge mort.
5. Après validation admin → Connexion téléphone + code → PIN → annuaire.

**Technicien — reconnexion (session API expirée uniquement)**
1. Uniquement avec une **vraie** session API (pas le seed).
2. Écran **Reconnexion** + bandeau ambre session (ne disparaît pas à la frappe) — **pas** d’erreur FocusNode rouge ; seed debug replié sous « Debug local ».
3. Lien secondaire **« Créer un compte »** distinct du Swipe « Se connecter ».

**Producteur (seed)**
1. RoleGate → carte **Producteur**.
2. Bouton seed Aïssa → shell 5 onglets + catalogue fictif.

## Ce qui manque pour un vrai test API (Produit / Aldrich)

1. Technicien validé : téléphone + code 5 chiffres + SCOOP.
2. Producteur validé relié à une fiche (+ un NOT_LINKED).
3. Seed API / OTP de test **fournis hors dépôt**.
4. Compte App Review pré-activé.
5. Écritures API manquantes si Q&A création réelle : `POST /producers`, parcelles/cultures.

## Tests automatiques

```bash
cd /Users/moha/Dev/mbay-diaay-mobile
flutter test
flutter test test/responsive_smoke_test.dart
```

## Checklist manuelle Q&A

### Fenêtre macOS
1. Redimensionner étroit (~375–420 px) : **pas** de bande jaune overflow (feuille coop / GIE).
2. RoleGate / AuthIntent / seed Fatou (Debug local) : shell stable sans Reconnexion auto.
3. Inscription : sélecteur coop + GIE = bottom sheet pleine largeur.

### UX auth / accueil (goal déc. 2026)
4. Reconnexion : bandeau session ≠ erreur saisie ; « Créer un compte » vs Swipe connexion vs seed debug.
5. Post-inscription : écran « Demande envoyée à … » + CTA Connexion.
6. Erreur pending / code / réseau : message FR + CTA actionnable.
7. Accueil : « Action du jour » au-dessus des tuiles ; hors ligne / listes vides = phrase + « Réessayer le réseau ».
8. SwipeCta / tuiles : haptic léger + toast succès/échec sur parcours auth.

### Régression
9. PIN 1234 (seed) ; 3 erreurs → blocage.
10. Hors ligne (Profil › Réseau) : pas de crash.

## Hors scope cette passe
- Simulateur iPhone / émulateur Android (non connectés).
- Store / Review (Produit).
- Deploy doc auth (PR front).

## Analyze (même critère que la CI)

Avant commit / push :

```bash
./tools/check_analyze.sh
# ≡ flutter analyze --no-fatal-infos  → doit afficher 0 issues
```

Hook git optionnel (ce clone seulement) : `git config core.hooksPath tools/git-hooks` (voir `tools/git-hooks/README.md`).
