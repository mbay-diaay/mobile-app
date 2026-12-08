# Intégration API · Mbay Diaay

API : `https://api.mbaydiaay.com/v1` (production).  
Surcharge : `flutter run --dart-define=API_URL=http://10.0.2.2:3000/v1` (émulateur Android) ou `http://localhost:3000/v1` (simulateur iOS).

**Contrat** : [application-mobile](https://www.mbaydiaay.com/application-mobile) · [OpenAPI](https://api.mbaydiaay.com/v1/docs).  
**Auth** : `docs/AUTHENTIFICATION_TECHNICIEN.md` · `docs/AUTHENTIFICATION_PRODUCTEUR.md`.  
**Store / ownership Aldrich** : `docs/STORE_ET_ALDRICH.md` (POST /producers prod, Mapbox token, deploy doc auth, Review).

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
| Carte | GPS réel + plots lat/lng session | Hors mock dur ; tuiles Mapbox = Aldrich |

---

## Limites encore ouvertes (**owner Aldrich / Produit**)

Détail et preuves : `docs/STORE_ET_ALDRICH.md`.

1. **`POST /producers` absent d’OpenAPI prod** (08/12) — mobile outbox + dossiers ; Aldrich expose la route **ou** confirme dossiers seuls.
2. **Token Mapbox** — `MapboxConfig` + `--dart-define=MAPBOX_TOKEN` ; sans token = GPS session.
3. **Doc auth publique** — source front corrigée ; **deploy site** = Aldrich/front.
4. **Store** — keystore + compte Review validé coop (Produit + seed Aldrich).
5. Photos ops / pièces dossiers : droits + multipart serveur.

---

## Fichiers clés

- `producer_me_service.dart` · `producer_planning.dart` · `producer_me_tabs.dart`
- `technician_api_service.dart` · `tech_field_pages.dart`
- `account_service.dart` · `account_settings.dart`
- `permission_gate.dart` · `map_tab.dart`
