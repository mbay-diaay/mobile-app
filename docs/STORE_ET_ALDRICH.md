# Store + ownership Aldrich (déc. 2026)

Document de référence pour ce qui **n’est pas** fermable uniquement dans `mbay-diaay-mobile`.  
Mobile livré : auth register/sign-in+device, `/me/*`, dossiers, prix, ops, plan.assist, permissions UI, GPS carte — voir `INTEGRATION_API.md`.

---

## Répartition claire

| Sujet | Owner | Statut mobile | Action restante |
|---|---|---|---|
| Keystore Android + AAB / iOS signing | **Produit** (+ Mobile pour build) | Non bloquant code | Générer keystore **hors git**, configurer CI secrets, produire AAB |
| Compte Review (Play / App Store) | **Produit** | — | Créer compte ; notes de review |
| Compte Review **déjà validé coop** + code 5 chiffres | **Aldrich** (seed/validation) + Produit (notes) | App prête à consommer | Aldrich : user tech + prod `active` + code connu ; Produit : coller dans notes store |
| Doc publique `authentification-mobile.html` | **Front / Aldrich (deploy)** | Contenu corrigé dans le dépôt front | **Déployer** le site pour que `mbaydiaay.com/docs/…` serve la nouvelle page |
| `POST /producers` sur **prod** | **Aldrich (API)** | Client tente déjà la route ; fallback outbox si 404 | Exposer/déployer `POST /v1/producers` (présent dans un build dist local, **absent** d’OpenAPI prod au 08/12/2026) |
| Write plots / crops | **Aldrich (API)** | Outbox locale | Publier routes write ou confirmer dossiers comme seul write |
| Token Mapbox (tuiles) | **Aldrich / Infra** | Carte = GPS + lat/lng session ; fond tuiles optionnel via `--dart-define=MAPBOX_TOKEN=` | Fournir token + style (ex. `mapbox://styles/mapbox/satellite-streets-v12`) ; **ne pas** committer le token |
| Comptes démo prod stables | **Aldrich** | Seeds debug locaux OK | Seed technicien + producteur validés coop |

---

## 1 — Store (Produit / Mobile)

Checklist soumission :

1. Keystore Android (`.jks`) + mots de passe **uniquement** dans le secret store (GitHub Actions / 1Password) — jamais dans git.
2. `flutter build appbundle --release` avec signing.
3. Compte Apple Developer / Play Console.
4. Compte Review : téléphone réel, **validé coop**, code 5 chiffres communiqué dans les notes Review.
5. Textes privacy (caméra, GPS, photos) — manifests déjà en place.
6. Build release sans boutons seed (`kDebugMode`).

---

## 2 — Doc auth publique (**Aldrich / front deploy**)

- Fichier source corrigé : `mbay-diaay/web-angular/public/docs/authentification-mobile.html`  
  (plus d’`activate` → `register` + `phone/sign-in` + `device`).
- URL publique : https://www.mbaydiaay.com/docs/authentification-mobile.html  
- **Owner Aldrich / front** : merger + déployer Vercel/hosting pour que la prod reflète le fichier. Tant que le deploy n’est pas fait, la page live peut encore montrer l’ancien contrat.

---

## 3 — `POST /producers` (**Aldrich API**)

### Preuve écart (08/12/2026)

- OpenAPI prod (`GET https://api.mbaydiaay.com/v1/docs-json`) :  
  `/v1/producers` = **GET + PATCH seulement** → `POST` **absent**.
- Dépôt API local : `apps/api/dist/producers/producers.controller.js` contient un handler `create` (`POST`, perm `producer.edit`) — **sources TS producers absentes** du checkout `main` (module non synchronisé / non déployé).
- Spec publique [application-mobile](https://www.mbaydiaay.com/application-mobile) : création terrain = **dossiers** (`POST /dossiers` … submit), pas `POST /producers`.

### Ce que fait le mobile aujourd’hui

- Nouveau producteur → tente `POST /producers` ; si `NOT_FOUND` → **outbox locale** (pas de faux succès).
- Parallèle : écrans **dossiers** tech + producteur branchés sur `/dossiers`.

### Demande Aldrich

Choisir et documenter **une** stratégie prod :

**A (recommandé, aligné page publique)** — dossiers = seul write de création ; confirmer que `POST /producers` ne sera pas exposé ; mobile garde outbox en file d’attente legacy.  
**B** — déployer `POST /v1/producers` (+ DTO OpenAPI `CreateProducerDto`) avec `producer.edit` / droit terrain ; alors le flush outbox mobile aboutira.

Sans décision + deploy, le mobile **ne peut pas** garantir la sync create fiche hors dossiers.

---

## 4 — Tuiles Mapbox (**Aldrich / infra**)

| Élément | Owner | Détail |
|---|---|---|
| Token public Mapbox | Aldrich / infra | Même famille que `mapboxToken` front (`web-angular` environments) — **jamais** committer |
| Style sat / outdoors | Aldrich | Ex. `mapbox/satellite-streets-v12` |
| Mobile | Mobile | Fond tuiles activable avec `flutter run --dart-define=MAPBOX_TOKEN=pk.…` (voir `lib/app/core/mapbox_config.dart`) ; sans token = GPS + plots session (comportement actuel) |

Front Angular : `mapboxToken` dans `environment*.ts` / `__MBAY_CONFIG__` — même contrainte secret.

---

## Message type à coller pour Aldrich

> 1. Déployer `authentification-mobile.html` (register + phone/sign-in + device, plus d’activate).  
> 2. Trancher `POST /producers` : exposer sur prod OpenAPI **ou** confirmer dossiers comme seul write create.  
> 3. Fournir token Mapbox (secret store / dart-define CI) pour tuiles mobile + front.  
> 4. Seed un technicien + un producteur **déjà validés coop** avec code 5 chiffres pour App Review.
