# Phase 2 — livrables L3 → L4

| | |
|---|---|
| **Intervalle de build** | 20 novembre → 21 décembre 2026 |
| **Tests réels + formation admins CRADESC** | dès ~15 décembre → 29 décembre 2026 |
| **Réunion client (indicatif)** | entre le 29 décembre et le 11 janvier |
| **Formations coopératives** | janvier |

## Périmètre fonctionnel

Modules **tous fonctionnels** pour L3–L4 :

1. M1 Administratif  
2. M2 Commercial (stocks, ventes, crédits)  
3. M3 Compte d’exploitation  
4. M4 Agronomique  
5. M5 Cartographie  

Prototypes design **validés** en réunion client.

## Application mobile (une seule)

**Décision** : une seule app (`mbay-diaay-mobile`) avec écran de choix **Technicien / Producteur**.  
Le dépôt `mbay-diaay-producer` est conservé en proto/archive au cas où une 2ᵉ store serait exigée.

| Parcours | Auth |
|---|---|
| **Technicien** | Inscription (sexe + coop + code 5) → validation coop → `POST /auth/phone/sign-in` + `device` — [AUTHENTIFICATION_TECHNICIEN.md](./AUTHENTIFICATION_TECHNICIEN.md) |
| **Producteur** | Même schéma + espace `/me/*` — [AUTHENTIFICATION_PRODUCTEUR.md](./AUTHENTIFICATION_PRODUCTEUR.md) |

Swagger API : https://api.mbaydiaay.com/v1/docs

## Données M1 (base métier)

La base chargée pour la phase doit coller au MCD et couvrir au minimum : coopératives, GIE / organisations, producteurs, coordonnées et infos parcelles.

## Priorité immédiate (technicien)

1. ~~Auth téléphone API~~ (`/auth/register` + `sex`, `/auth/phone/sign-in` + `device`, refresh, `/me`).  
2. Nettoyage sécurité (PIN dans le trousseau ; prefs macOS debug seulement).  
3. **Drift + outbox** : créations producteurs hors ligne.  
4. Parcours producteur `/me/*` + modules tech dossiers/prix/ops (déc. 2026).  
5. Phase 3 : carte réelle, permissions UI `/me`, photos ops, store Review.
