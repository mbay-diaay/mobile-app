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
