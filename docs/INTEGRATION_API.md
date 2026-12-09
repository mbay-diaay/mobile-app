# Intégration API · Mbay Diaay

API : `https://api.mbaydiaay.com/v1` (production).  
Surcharge : `flutter run --dart-define=API_URL=http://10.0.2.2:3000/v1` (émulateur Android) ou `http://localhost:3000/v1` (simulateur iOS).

**Contrat** : [application-mobile](https://www.mbaydiaay.com/application-mobile) · [OpenAPI](https://api.mbaydiaay.com/v1/docs).  
**Auth** : `docs/AUTHENTIFICATION_TECHNICIEN.md` · `docs/AUTHENTIFICATION_PRODUCTEUR.md`.  
**Store / ownership** : `docs/STORE_ET_ALDRICH.md` (création = dossiers **option A** · Leaflet/OSM · store = Produit).

---

## Matrice (déc. 2026 — lot reste)

| Domaine | Routes | Mobile |
|---|---|---|
| Auth | register + sex, phone/sign-in + device, refresh, logout, devices | Branché |
| Producteur me | summary, expenses, sales, credits, **campaigns, plans, stats** | Écrans + service |
| Dossier producteur | `/dossiers` create/submit | Écran self-service |
| Dossiers tech | list, detail, PUT draft, documents, submit | UI complète minimale |
| Prix | GET/POST + **cancel** | UI |
| Ops | GET/POST/DELETE + **photos PUT** | UI |
| plan.assist | POST campaigns + plans | UI Aide planification |
| Agro lecture | campaigns, calendars, plans, rotation, production, alerts | Écran Agro & alertes |
| Périmètre | producers/stats, stats/overview, scoops, orgs | Écran Périmètre |
| Permissions | matrice `/me` | `PermissionGate` |
| Compte | PATCH /me, prefs, branding, settings publics | Écran Mon compte |
| Carte | Leaflet (`flutter_map`) + OSM + GPS / plots | Pas de Mapbox |

---

## Limites encore ouvertes

Détail : `docs/STORE_ET_ALDRICH.md`.

1. ~~`POST /producers`~~ → **option A actée** : création = dossiers seulement (mobile à jour).
2. ~~Mapbox~~ → **Leaflet + OSM** (mobile à jour).
3. **Doc auth publique** — source front corrigée ; deploy / PR site.
4. **Store / Review** — pris en charge Produit.
5. Write plots/crops API (si besoin) ; photos multipart selon droits serveur.
6. **Pagination annuaire** — UI mobile : scroll infini local (fenêtre 40) via `LocalPaging` / `PagedListFooter` ; **stop** dès `shown >= total` et `remoteHasMore == false` (`nextCursor == null`). API stub = `{ items, nextCursor: null }` (tout d’un coup). Besoin prod : `page`/`limit` (+ `pages`/`total`) **ou** cursor stable, filtre `q` serveur. Hook : `ProducerRepository.fetchPage` + `paging.loadMoreRemote` (+ `remoteHasMore`). Même garde-fou sur Sync / À compléter / dossiers-ops tech ; Carte = filtre viewport + clusters (plafond 200).

---

## Fichiers clés

- `producer_me_service.dart` · `producer_planning.dart` · `producer_me_tabs.dart`
- `technician_api_service.dart` · `tech_field_pages.dart`
- `account_service.dart` · `account_settings.dart`
- `permission_gate.dart` · `map_tab.dart`
