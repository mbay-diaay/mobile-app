# Brief Aldrich — seed producteur (données démo mobile)

**Date** : 9 déc. 2026 · Repo `mbay-diaay-mobile`  
**Objectif** : qu’un compte producteur API ait assez de trame pour tester finances / cultures / carte côté app, sans secrets dans git.

---

## Message prêt à coller (Aldrich)

Salut Aldrich —

Côté **mobile** on a :

1. Auth producteur alignée tech (login + inscription « Je suis nouveau », œil confirm code indépendant, SwipeCta lisible).
2. Shell producteur qui consomme `/me/*` (summary, sales, expenses, campaigns, plans, stats, credits) + écrans finances / cultures / carte.
3. Script de seed HTTP (sans credentials commités) :
   ```bash
   cd mbay-diaay-mobile
   export PRODUCER_PHONE='…'   # format SN, ex. 77 123 45 67
   export PRODUCER_CODE='…'    # 5 chiffres (hors git)
   # optionnel : export API_URL=https://api.mbaydiaay.com/v1
   ./tools/seed_producer_demo.sh
   ```
   Le script fait `POST /auth/phone/sign-in` puis crée campagne, plan, charges, ventes via `/me/*`.

**Ce dont on a besoin en BDD / API pour que le parcours soit utile :**

| # | Exigence | Pourquoi |
|---|---|---|
| 1 | Compte **producteur** avec ce téléphone, **validé** (pas pending), rôle `producteur` | Sinon sign-in 401 / INVALID_CREDENTIALS / pending |
| 2 | Code 5 chiffres synchronisé avec le hash auth téléphone | Même contrat que tech : `phone` + `password` sur `/auth/phone/sign-in` |
| 3 | Producteur **relié** à une fiche / SCOOP (pas `NOT_LINKED` sur `GET /me/summary`) | Accueil + stats vides sinon |
| 4 | `POST/GET /me/campaigns`, `/me/plans`, `/me/expenses`, `/me/sales`, `GET /me/stats` ouverts au rôle producteur | Seed + écrans finances / planning |
| 5 | **Parcelles GPS** (lat/lng + surface + culture) attachées au producteur | Carte / « Mes parcelles » — **pas** créables via `/me/*` aujourd’hui ; à provisionner en BDD ou via flux technicien (`POST /producers/:id/plots` / outil admin) |
| 6 | (Souhaitable) 1–2 ventes en statut validé + charges sur les mêmes cultures | CA / solde lisibles dans « Mes finances » |
| 7 | Confirmer le format téléphone accepté (`77 123 45 67` vs `+221…`) | Mobile envoie `PhoneSn.forApi` → `77 123 45 67` |

Merci de confirmer quand le compte est prêt / si le seed a planté (on a loggé le HTTP + body).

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
- Pas de credentials dans git ; seed uniquement via env.
