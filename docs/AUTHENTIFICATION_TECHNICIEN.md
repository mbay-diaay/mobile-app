# Authentification du technicien (mobile)

API : `https://api.mbaydiaay.com/v1` · Contrat live OpenAPI (déc. 2026).  
Spec : [application-mobile](https://www.mbaydiaay.com/application-mobile).

> **Changement majeur** : plus de `POST /auth/technician/activate`.  
> Inscription libre + **validation coopérative**, puis connexion téléphone + **code à 5 chiffres** + bloc **device**.

## Parcours

```
Ouverture
├── Appareil neuf
│   ├── « Je suis nouveau » → Inscription
│   │     identité + sexe F/H + téléphone SN + coopérative (+ GIE opt.) + code 5 chiffres
│   │     POST /auth/register { role: technicien, sex, … }
│   │     → statut « en attente » (pas de jetons)
│   │     → message : attendre validation coop
│   └── « J’ai déjà un compte » → Connexion
│         téléphone + code 5 chiffres
│         POST /auth/phone/sign-in {
│           phone, password: code,
│           device: { type android|ios, model, osVersion, appVersion,
│                     installationId, latitude?, longitude?, accuracyM? }
│         }
│         → jetons → POST /devices/register → GET /me → PIN → annuaire
├── Appareil déjà activé → PIN → accueil
├── 401 → POST /auth/refresh ; refus → reconnexion téléphone + code
└── Déconnexion → POST /auth/logout + wipe local
```

Mode test (debug) : e-mail + OTP (`/auth/sign-in` + `/auth/otp/*`).  
Seed local debug : Fatou Sarr / PIN `1234`.

## Endpoints

| Méthode | Route | Corps | Réponse |
|---|---|---|---|
| GET | `/public/registration/scoops` | — | coopératives publiques |
| GET | `/public/registration/scoops/{id}/organisations` | — | GIE de la coop |
| POST | `/auth/register` | `RegisterDto` (+ `sex`) | `{ ok, status: en attente, message }` |
| POST | `/auth/phone/sign-in` | `{ phone, password, device }` | jetons + user |
| POST | `/devices/register` | appareil | id / active / resync |
| POST | `/auth/refresh` | `{ refreshToken }` | jetons |
| GET | `/me` | — | rôle, SCOOP, permissions |
| POST | `/auth/logout` | — | `{ ok: true }` |

Alias : `/auth/technician/register`, `/auth/technician/sign-in`.

## Règles

- Téléphone : format sénégalais `7[05678]` + 7 chiffres (ex. `77 123 45 67`).
- Code : **exactement 5 chiffres**, choisi à l’inscription (champ API `password` à la connexion).
- Sexe : `F` ou `H` à l’inscription.
- GPS dans `device` : optionnel ; refus permission = connexion quand même.
- Compte inactif tant que la coop n’a pas approuvé (`/scoops/{id}/registrations/.../approve` côté web).
- Message pending : privilégier le texte API (`REGISTRATION_PENDING` / `FORBIDDEN`).

## Points ouverts (hors mobile — voir `STORE_ET_ALDRICH.md`)

- Doc publique : **source front corrigée** ; deploy `mbaydiaay.com/docs/authentification-mobile.html` = **Aldrich/front**.
- `/auth/logout` : révocation refresh côté serveur encore limitée (**Aldrich**).
- App Review : compte déjà validé coop + code 5 chiffres (**Aldrich** seed + Produit notes).
- Token Mapbox tuiles (**Aldrich/infra**) — sans token : GPS + plots session.
