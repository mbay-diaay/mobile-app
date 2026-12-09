# Brief Aldrich — seed producteur (données démo mobile)

**Date** : 9 déc. 2026 · Repo `mbay-diaay-mobile`  
**Objectif** : qu’un compte producteur API ait assez de trame pour tester finances / cultures / carte côté app, sans secrets dans git.

---

## Message prêt à coller (Aldrich)

Salut Aldrich —

Côté **mobile** (déjà poussé) :

1. Auth producteur (login + inscription « Je suis nouveau »).
2. Shell producteur : finances, cultures, carte, crédits — via `/me/*`.
3. Seed HTTP démo (campagne / plan / charges / ventes) : `./tools/seed_producer_demo.sh` (phone + code en env, rien en git).
4. UI « Mon compte » propre (plus de JSON brut).
5. Doc : https://github.com/mbay-diaay/mobile-app/blob/main/docs/ALDRICH_SEED_PRODUCTEUR.md

**Action BDD prioritaire** : attacher **des parcelles GPS** (lat/lng + surface + culture) au compte producteur de test — la carte / « Mes parcelles » ne peut pas les créer via `/me/*` (à faire en BDD ou flux technicien `POST /producers/:id/plots`).

Aussi utile : compte validé + lié SCOOP ; confirmer format tel (`77 123 45 67`).

Merci de ping quand les plots sont en base.

— Mobile

---

## Script `tools/seed_producer_demo.sh`

### Variables

| Var | Requis | Exemple | Notes |
|---|---|---|---|
| `PRODUCER_PHONE` | oui | `77 123 45 67` | Aussi `771234567` / `+221771234567` → normalisé |
| `PRODUCER_CODE` | oui | *(5 chiffres)* | Jamais dans le repo / docs versionnées |
| `API_URL` | non | `https://api.mbaydiaay.com/v1` | Défaut prod |

### Ce que le script crée (si sign-in OK)

1. Campagne personnelle `Démo seed mobile YYYY-MM-DD`
2. Plan avec lignes Oignon + Tomate (`sowingMonth` = `YYYY-MM`)
3. 3 charges (intrants, main-d’œuvre, transport)
4. 2 ventes (oignon, tomate) — statut « à valider » côté coop

**Hors scope script** : parcelles GPS, validation coop des ventes, crédits SCOOP.

### Résultat seed du 9 déc. 2026 (compte fourni hors git)

- Sign-in `POST /auth/phone/sign-in` → **OK** (rôle `producteur`, SCOOP `s14`, producteur lié `p1`).
- Campagne → **OK** (201, puis 409 si rejoué).
- Plan Oignon+Tomate → **OK** après correction `sowingMonth=YYYY-MM`.
- Charges ×3 + ventes ×2 → **OK** (201).
- `GET /me/stats` : périmètre perso encore pauvre (areaHa / campaigns stats à enrichir côté API si besoin carte / cultures).
- **Toujours manquant pour carte** : parcelles GPS en BDD (pas d’écriture `/me/plots`).

### Si login échoue

Noter HTTP + `code` JSON (`INVALID_CREDENTIALS`, `ACCOUNT_PENDING`, `NOT_FOUND`, …) et traiter la ligne correspondante du tableau ci-dessus.

---

## Déjà fait côté mobile (contexte)

- Responsive grille « Saisies rapides » (titres / sous-titres : `maxLines: 1` + ellipsis, icônes un peu plus compactes).
- Auth producteur : header / champs / CTA calqués sur `phone.dart` ; `confirmHidden` indépendant à l’inscription.
- `SwipeCta` : typo adaptée largeurs étroites.
- Écran **Mon compte** : plus de dumps JSON — préférences (empty state / langue), branding (logo `Image.network` + libellés), réglages publics (« Portail : non configuré » si `siteGate` null).
- Pas de credentials dans git ; seed uniquement via env.
