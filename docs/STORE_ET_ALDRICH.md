# Store + ownership Aldrich (déc. 2026)

Mobile livré : auth, `/me/*`, dossiers, prix, ops, plan.assist, permissions UI, carte **Leaflet/OSM**.  
Décision produit (08/12) : **option A** — création fiche = `POST /dossiers` uniquement.

---

## Répartition

| Sujet | Owner | Statut |
|---|---|---|
| Création fiche terrain | Mobile | **Fait** : `POST /dossiers` + submit ; **plus** de `POST /producers` ni outbox sur 404 producers |
| Doc auth publique | Front / deploy | Source corrigée (`authentification-mobile.html`) ; PR / deploy |
| Token Mapbox | — | **Abandonné côté mobile** → Leaflet + tuiles OSM |
| Keystore + soumission stores | **Produit** (pris en charge) | Hors mobile |
| Comptes Review validés coop | **Produit** (pris en charge) | Hors mobile |
| Write plots/crops API | Aldrich (si besoin plus tard) | Outbox locale inchangée pour plots |

---

## Option A — implication technique

1. `ProducersService.create` → `POST /dossiers` puis `POST /dossiers/{id}/submit`.  
2. Outbox « producer/create » rejoue le **même** chemin dossiers (réseau), **sans** marquer `skipped` sur 404 producers.  
3. Photos CNI à la création → pièces dossier (`POST …/documents`).  
4. La fiche apparaît dans l’annuaire `GET /producers` **après validation coop** du dossier.

---

## Carte

`flutter_map` (Leaflet) + OpenStreetMap. Pas de token Mapbox requis.
