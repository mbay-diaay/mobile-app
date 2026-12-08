# Store + blocages Aldrich (déc. 2026)

## 11 — Store (mobile / produit)

Checklist avant soumission :

| Étape | Owner | Statut |
|---|---|---|
| Keystore Android + AAB signé | Produit / Mobile | **À faire** (secrets hors git) |
| Compte Apple / Play | Produit | À provisionner |
| Compte Review déjà **validé coop** + code 5 chiffres | Aldrich + Produit | Notes store |
| Privacy / permissions (caméra, GPS, photos) | Mobile | Manifests OK ; textes Review à rédiger |
| Masquer seeds / modes debug en release | Mobile | `kDebugMode` déjà en place |

Ne jamais committer keystore, mots de passe Review, ni `.jks` / `.p12`.

## 12 — Blocages Aldrich

| Point | Impact mobile | Action Aldrich |
|---|---|---|
| Doc publique `authentification-mobile.html` encore sur `activate` | Confusion équipe / Review | Republier sur register + phone/sign-in + device |
| Pas de `POST /producers` classique | Création fiche terrain = dossiers `/dossiers` ou outbox locale | Soit documenter dossiers comme seul write, soit ajouter POST producers |
| Tuiles Mapbox / clé SIG | Carte mobile = GPS + points parcelles offline | Fournir token / style si fond sat voulu |
| Comptes démo prod stables | Tests E2E flaky | Seed technicien + producteur validés |

## Preuves mobile déjà livrées

Voir `docs/INTEGRATION_API.md` : auth, `/me/*`, dossiers, prix, ops, plan.assist, périmètre, permissions UI, PATCH /me.
