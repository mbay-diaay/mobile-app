# Q&A local — où regarder / quoi tester

**Date** : 9 déc. 2026 · App lancée en debug **macOS** depuis `mbay-diaay-mobile`.

## Où est l’appli ouverte

| Élément | Valeur |
|---|---|
| Projet | `/Users/moha/Dev/mbay-diaay-mobile` |
| Device | **macOS** (desktop) — seul device connecté (pas de simulateur iOS/Android branché) |
| Binaire | `/Users/moha/Dev/mbay-diaay-mobile/build/macos/Build/Products/Debug/mbay_diaay.app` |
| API | `https://api.mbaydiaay.com/v1` |
| Relancer | `cd /Users/moha/Dev/mbay-diaay-mobile && flutter run -d macos --dart-define=API_URL=https://api.mbaydiaay.com/v1` |
| Au premier plan | `open build/macos/Build/Products/Debug/mbay_diaay.app` (Dock / Spotlight : **mbay_diaay**) |

> Note : Flutter a pu logger `Failed to foreground app` — l’app tourne quand même ; `open` ci‑dessus la ramène devant.

**État au 9 déc. 2026** : l’app **tourne toujours** (process `mbay_diaay` + `flutter run -d macos` actifs, service Dart sur `127.0.0.1:61523`). Si elle ne répond plus, relancer avec la commande « Relancer » ci-dessus.

## Comptes pour tester (copier‑coller)

Deux familles **à ne pas confondre** :

- **Seed local** = aucune API, données fictives en mémoire/Keychain. Boutons visibles **uniquement en debug** (`kDebugMode` / `!kReleaseMode`) — c’est le cas de l’app macOS lancée ici. **C’est le chemin recommandé pour le Q&A.**
- **Compte API (recette)** = `https://api.mbaydiaay.com/v1`. Souvent `INVALID_CREDENTIALS` aujourd’hui (seed API non rejoué) → ne pas bloquer le Q&A dessus.

### A. Seed local (sans API) — fonctionne hors ligne

| Profil | Identifiants | Où cliquer dans l’UI | Ce qu’on obtient |
|---|---|---|---|
| **Technicien — Fatou Sarr** | aucun champ à remplir · PIN **`1234`** · e-mail technique affiché `fatou.sarr@cradesc.example` · SCOOP Démo Niayes | RoleGate → **Technicien** → Inscription **ou** Connexion → en bas de l’écran : **« Accès seed local · Fatou Sarr (PIN 1234) »** | Shell technicien 6 onglets + catalogue démo (producteurs, alertes, à compléter, pending) |
| **Producteur — Aïssa Diop** | aucun champ à remplir · téléphone affiché **`77 000 00 00`** · SCOOP Démo Niayes | RoleGate → **Producteur** → écran d’accueil producteur **ou** Connexion → **« Accès seed local · Aïssa Diop (77 000 00 00) »** | Shell producteur 5 onglets + catalogue fictif (campagnes, plans, stats) |
| **Producteur local créé à la main** | téléphone sénégalais libre (ex. `77 123 45 67`) + **code 5 chiffres** de votre choix | RoleGate → Producteur → **Inscription** ; si l’API refuse/absente, le compte est stocké en Keychain et la **Connexion** avec les mêmes téléphone + code marche | Session `local:` (pas de sync serveur) |

Détails utiles :

- Le PIN seed technicien est `1234` (`SessionService.defaultPin`). 3 erreurs → écran bloqué.
- Le mot de passe historique `Demonstration2026` du seed producteur **n’est plus saisissable** : l’écran de connexion producteur n’accepte que téléphone + code 5 chiffres. Utiliser **le bouton seed**.
- Changer de profil : Profil → « Changer de rôle » (revient au RoleGate).
- Pack captures (facultatif) : `flutter run -d macos --dart-define=CAPTURE_TOUR=true` enchaîne les écrans avec le seed Fatou.

### B. Comptes API / recette (documentés, souvent flaky)

Source : `mbay-diaay-api/docs/COMPTES_RECETTE.md`. Mot de passe commun **`Demonstration2026`**, OTP **`000000`**.

| E-mail | Rôle | Utilisable dans le mobile ? |
|---|---|---|
| `fatou.sarr@cradesc.example` | Technicien | Oui en théorie — écran 01 → « Compte e-mail (test) » (debug) ou Profil → **Session API (debug)** |
| `aissatou.ndiaye@cradesc.example` | Admin CRADESC | Référence web ; refusé côté mobile (rôle ≠ technicien) |
| `babacar.fall@scoop-kms.example` · `ousmane.gueye@uscn.example` · `moussa.diouf@scoop-kms.example` · `aminata.ba@scoop-kms.example` | Gestionnaire / faîtière / représentant / secrétaire | Web uniquement |
| `admin@mbay.sn` · `gestionnaire@mbay.sn` · `representant@mbay.sn` | seed initial API | Web uniquement |

Aucun compte **téléphone + code 5 chiffres** validé par une coopérative n’est documenté : il n’existe donc **pas** aujourd’hui de parcours API nominal (le parcours réel du terrain) testable.

## Parcours pas à pas depuis le RoleGate

**Technicien (seed)**
1. Splash → **RoleGate** (si déjà activé : PIN direct ; faire Profil → Changer de rôle pour revenir).
2. Carte **Technicien** → écran **Inscription / Connexion**.
3. Bouton **« Accès seed local · Fatou Sarr (PIN 1234) »** → shell d’accueil directement (pas de PIN demandé à cette étape).
4. Vérifier : Accueil (tuiles + raccourcis), Producteurs, Carte Leaflet, À compléter, Production, Profil.
5. Nouveau producteur → formulaire → succès « Dossier soumis » (option A, pas de `POST /producers`).
6. Régression PIN : Profil → révocation/verrou, puis PIN `1234`, puis 3 PIN faux → écran bloqué.

**Producteur (seed)**
1. RoleGate → carte **Producteur**.
2. Écran d’accueil producteur **ou** Inscription/Connexion → bouton **« Accès seed local · Aïssa Diop »**.
3. Vérifier les 5 onglets ; en seed, le **catalogue fictif** s’affiche (hors seed, ce sont les raccourcis `/me/*`).
4. Cas NOT_LINKED (compte non relié à une fiche) : message « fiche en attente ».

**Technicien via API (si la recette répond)**
1. RoleGate → Technicien → Connexion → lien debug **« Compte e-mail (test) »**.
2. `fatou.sarr@cradesc.example` / `Demonstration2026` → écran code → OTP `000000`.
3. Alternative : entrer en seed puis Profil → **Session API (debug)** (e-mail + mot de passe + OTP dans une seule boîte de dialogue).

## Ce qui manque pour un vrai test API (à fournir par Produit / Aldrich)

Pour sortir du seed, il faut qu’on nous **provisionne** (rien de cela n’est devinable depuis le code) :

1. **Un technicien déjà validé par une coopérative** : numéro sénégalais réel + **code à 5 chiffres** actif, rattaché à une SCOOP — pour `POST /auth/phone/sign-in`.
2. **Un producteur déjà validé + relié à une fiche producteur** : même format (téléphone + code 5 chiffres), pour tester `/me`, campagnes, plans, stats, dossier.
3. **Un producteur volontairement non relié**, pour vérifier le cas NOT_LINKED côté API et pas seulement en seed.
4. **Le seed API démo rejoué** (`fatou.sarr@…` et consorts renvoient aujourd’hui souvent `INVALID_CREDENTIALS`) + confirmation que l’OTP `000000` est encore accepté.
5. **Au moins une SCOOP + organisation actives** dans `/public/registration/scoops` pour que l’écran d’inscription puisse aboutir.
6. **Un compte pré-activé dédié App Review** (exigence store, cf. `docs/ETAT_PROJET.md`).
7. Côté API, les écritures manquantes si le Q&A doit couvrir la création réelle : `POST /producers`, écriture parcelles/cultures.

## Tests automatiques (déjà verts + nouveaux)

```bash
cd /Users/moha/Dev/mbay-diaay-mobile
flutter test
flutter test test/responsive_smoke_test.dart
```

Couverture smoke responsive :
- RoleGate / AuthIntent aux largeurs 375×667 (SE), 360×800 (Pixel), 420×900, 1024×768
- FloatingNav tech (6) + producteur (5) sans overflow
- Locale FR/WO

## Checklist manuelle Q&A (responsivité + parcours)

### Fenêtre macOS
1. Redimensionner étroit (~375–420 px) puis large : **pas de bande jaune/noire overflow**.
2. RoleGate : 2 cartes Technicien / Producteur lisibles, logo visible.
3. AuthIntent → Inscription / Connexion : champs + SwipeCta accessibles sans coupure bas d’écran.
4. Seed debug (si visible) : Fatou / Aïssa — shell + nav flottante OK.

### Technicien (seed ou compte API)
5. Accueil : tuiles + raccourcis dossiers / prix / ops / périmètre.
6. Carte Leaflet : tuiles OSM + bouton GPS.
7. Nouveau producteur → succès « Dossier soumis » (option A, pas POST /producers).
8. Profil → Mon compte API (si session API).

### Producteur (seed ou API)
9. Shell 5 onglets ; seed = catalogue ; API = `/me` + raccourcis campagnes/plans/stats/dossier.
10. NOT_LINKED : message « fiche en attente » si compte non relié.

### Régression
11. PIN 1234 (seed) ; 3 erreurs → blocage.
12. Hors ligne (Profil › Réseau) : pas de crash ; messages réseau FR.

## Hors scope cette passe
- Simulateur iPhone / émulateur Android (non connectés sur la machine).
- Store / Review (Produit).
- Deploy doc auth (PR front #17).
