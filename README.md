<p align="center">
  <img src="assets/brand/mbay-diaay_symbole_couleur.png" alt="Mbay Diaay" width="120" />
</p>

<h1 align="center">Mbay Diaay · application mobile</h1>

<p align="center">
  <strong>Technicien + producteur</strong> · Flutter + GetX · charte forêt / citron / crème
</p>

Application terrain Phase 2, alignée sur la **charte graphique V2** du front web (symbole officiel soleil · sillons · pousse · goutte).

| | |
|---|---|
| **API** | `https://api.mbaydiaay.com/v1` |
| **Auth technicien** | Téléphone + code 5 chiffres — [`docs/AUTHENTIFICATION_TECHNICIEN.md`](docs/AUTHENTIFICATION_TECHNICIEN.md) |
| **Pièges session / seed** | [`docs/PITFALLS_AUTH_SESSION.md`](docs/PITFALLS_AUTH_SESSION.md) |
| **Q&A local** | [`docs/QA_LOCAL.md`](docs/QA_LOCAL.md) |
| **Logo** | `assets/brand/` (mêmes SVG que `web-angular/public/brand/`) |
| **État projet** | [`docs/ETAT_PROJET.md`](docs/ETAT_PROJET.md) · [`docs/INTEGRATION_API.md`](docs/INTEGRATION_API.md) |
| **i18n / offline** | [`docs/I18N_WOLOF.md`](docs/I18N_WOLOF.md) · [`docs/OFFLINE_SYNC.md`](docs/OFFLINE_SYNC.md) |

---

## Lancer

```bash
flutter pub get
flutter run          # Android ou iOS (portrait)
```

Flutter **3.27+** (Dart ≥ 3.6). Polices embarquées (Plus Jakarta Sans, JetBrains Mono) — aucun téléchargement au 1er lancement.

```bash
# API locale (émulateur Android)
flutter run --dart-define=API_URL=http://10.0.2.2:3000/v1
```

Sans `API_URL`, seul un binaire **release** (signé avec `android/key.properties`)
vise la production. Le web et les builds debug / profile n'appellent aucun
serveur et affichent un bandeau « Adresse du serveur de test manquante ».

## Identité visuelle

Le logo officiel (charte V2, front Angular) est embarqué :

| Fichier | Usage |
|---|---|
| `mbay-diaay_symbole_couleur.svg` | Fonds crème / blanc |
| `mbay-diaay_symbole_inverse.svg` | Fond forêt |
| `favicon.svg` / `app_icon_1024.png` | Icône store / launcher |
| Widget `BrandLogo` | Splash, choix de rôle, etc. |

```dart
BrandLogo.tile(size: 56)           // pastille citron
BrandLogo(                         // symbole + « Mbay / Diaay »
  variant: BrandLogoVariant.inverse,
  size: 44,
)
```

## Données de test

| Étape | Valeur |
|---|---|
| Technicien (API) | Inscription dans l’app → validation coop → téléphone + **code 5 chiffres**. |
| Seed local (démo debug) | Bouton **Accès seed local · Fatou Sarr** · PIN local `1234` (≠ code API). |
| Compte e-mail test (debug) | Identifiants + OTP **hors git** — demander à Produit / Aldrich. |
| PIN | Celui choisi à l’activation (`1234` en seed). 3 erreurs → blocage. |
| Réseau | Profil › « Réseau (simulation) » |
| Révocation | Profil › « Simuler une révocation » |

## Parcours

```
Démarrage ─► Choix rôle ─► Auth ─► PIN ─► Coquille (5 onglets)
  Accueil · Producteurs · Carte · À compléter · Profil
  Fiche · Nouveau · Relevé GPS · Cultures · Sync
```

Inventaire des écrans : [`docs/ECRANS.md`](docs/ECRANS.md).

## Structure

```
lib/
  main.dart
  app/core/          couleurs, typo, Motion
  app/widgets/       BrandLogo, SwipeCta, FadeSlideIn, PIN…
  app/modules/       un fichier = contrôleur + vue
  app/services/      Session, API, outbox Drift, auth
assets/
  brand/             logo officiel (SVG + PNG)
  fonts/
```

## Build partageable

APK de test (signé avec la clé debug, aucun `key.properties` nécessaire) :

```bash
flutter build apk --profile --dart-define=API_URL=<adresse du serveur de test>/v1
# → build/app/outputs/flutter-apk/app-profile.apk
```

Un `--release` exige `android/key.properties` (clé du store) : il est réservé
au Play Store.

Captures équipe : dossier `dist/captures-mobile/` (quand généré).

## Licence / marque

Symbole et logotype © charte Mbay Diaay V2 (CRADESC). Ne pas recomposer hors des variantes `color` / `inverse`.
