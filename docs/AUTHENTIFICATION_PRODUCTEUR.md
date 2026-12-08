# Authentification producteur (mobile)

Même contrat que le technicien (déc. 2026) : **inscription** (sexe + coop + code 5 chiffres) puis **validation coop**, puis **téléphone + code 5 chiffres** avec bloc `device`.

Spec publique : [application-mobile](https://www.mbaydiaay.com/application-mobile).

## Parcours mobile

```
Rôle Producteur
├── Je suis nouveau → Inscription
│     POST /auth/register {
│       role: producteur, phone, password(=code5), scoopId,
│       firstName, lastName, sex: F|H, organisationId?
│     }
│     → « en attente » → écran succès → Connexion
└── J’ai déjà un compte → Connexion
      POST /auth/phone/sign-in {
        phone, password: code5,
        device: { type, model, osVersion, appVersion, installationId,
                  latitude?, longitude?, accuracyM? }
      }
      → jetons → GET /me (rôle producteur) → shell producteur (/me/*)
```

Seed debug : bouton « Accès seed · Aïssa Diop » (sans API).

## Endpoints

| Méthode | Route | Notes |
|---|---|---|
| GET | `/public/registration/scoops` | Liste coop |
| GET | `/public/registration/scoops/{id}/organisations` | GIE |
| POST | `/auth/register` ou `/auth/producer/register` | Inscription (`sex` obligatoire) |
| POST | `/auth/phone/sign-in` (alias `/auth/producer/sign-in`) | Connexion + `device` |
| POST | `/devices/register` | Après jetons |
| GET | `/me` | Profil |
| GET | `/me/summary` · `/me/expenses` · `/me/sales` · `/me/credits` | Espace producteur |

## Messages refus

- Compte non validé coop → `FORBIDDEN` / `REGISTRATION_PENDING` (message API affiché).
- Fiche non liée après validation → `NOT_LINKED` (404) sur `/me/*` → écran « en attente de liaison ».

## Hors scope mobile (web coop)

- Valider / refuser : `POST /scoops/{id}/registrations/{userId}/approve|refuse`
