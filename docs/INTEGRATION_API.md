# Intégration API · Mbay Diaay

API : `https://api.mbaydiaay.com/v1` (production).  
Surcharge : `flutter run --dart-define=API_URL=http://10.0.2.2:3000/v1` (émulateur Android) ou `http://localhost:3000/v1` (simulateur iOS).

**Contrat de référence** : [application-mobile](https://www.mbaydiaay.com/application-mobile) · [OpenAPI Swagger](https://api.mbaydiaay.com/v1/docs).  
**Auth** : `docs/AUTHENTIFICATION_TECHNICIEN.md` · `docs/AUTHENTIFICATION_PRODUCTEUR.md`.

---

## Matrice contrat ↔ mobile (déc. 2026)

| Domaine | API | Mobile |
|---|---|---|
| Auth register | `POST /auth/register` (+ `sex`, `scoopId`) | Branché tech + prod |
| Auth sign-in | `POST /auth/phone/sign-in` + `device` | Branché (+ GPS opt.) |
| Devices | `POST /devices/register` | Après jetons |
| Auth e-mail (test) | `sign-in` + `otp/*` | Conservé (debug) |
| Producteur `/me/*` | summary, expenses, sales, credits, campaigns, plans, stats | Branché (`ProducerMeService` + écrans) |
| Annuaire | `GET /producers` · `PATCH` | Lecture + cache ; PATCH si `remoteId` |
| Création fiche | **pas de `POST /producers`** | Local + outbox ; dossiers API en lecture + create brouillon |
| Dossiers | `GET/POST /dossiers` · submit | UI liste + create API (`TechnicianApiService`) |
| Prix marché | `GET/POST /commercial/prices` · cancel | UI technicien |
| Agronomie | `/agronomy/operations` · upcoming · campaigns | UI liste + create assist |
| Parcelles | `GET /plots?producerId=` | Lecture ; write local |
| Corrections | `POST /producers/{id}/corrections` | Branché |
| Photo | `PUT /producers/{id}/photo` | Branché |

---

## Ce qui est fait (client)

| Domaine | Détail | Fichier |
|---|---|---|
| Client HTTP | Bearer, timeout 20 s, `ApiException.userMessage`, refresh 401 | `services/api_client.dart` |
| Device sign-in | `buildSignInDevice` + `POST /devices/register` | `device_service.dart` |
| Auth | register / phone/sign-in / me / PIN | `auth_service.dart`, `modules/activation/` |
| Producteur me | summary / expenses / sales / credits | `producer_me_service.dart`, `producer_me_tabs.dart` |
| Tech terrain | dossiers / prix / opérations | `technician_api_service.dart`, `tech_field_pages.dart` |
| Sync | Outbox Drift | `outbox_service.dart` |

---

## Limites encore ouvertes

1. **Pas de `POST /producers`** — nouvelle fiche reste locale / outbox en erreur tant que dossiers complets non liés au formulaire.
2. **Pas de write plots/crops** côté API classique — relevé GPS / cultures locaux.
3. **Commerce local** (`/commerce/entries`) — journal Drift ; producteur API utilise `/me/expenses|sales`.
4. `/auth/logout` ne révoque pas toujours le refresh serveur.
5. Doc publique `authentification-mobile.html` encore sur `activate` (owner Aldrich).
6. Carte mobile mock ; permissions UI `/me` partielle.

---

## Compte de test (réf.)

- Technicien e-mail (si seed prod OK) : `fatou.sarr@cradesc.example` / `Demonstration2026` / OTP `000000`
- Seed local app : Fatou Sarr, PIN `1234` (sans API)
- Producteur seed : Aïssa Diop (debug)

---

## Suite (Phase 3 polish)

- Carte réelle (Mapbox / GPS contours)
- Permissions UI depuis matrice `/me`
- Lier formulaire « Nouveau producteur » → brouillon `/dossiers` + submit
- Photos opérations (≤4) + aide planification `plan.assist`
- Store : compte Review déjà validé coop + code 5 chiffres
