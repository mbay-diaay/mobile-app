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

## Question ouverte — `PUT /dossiers/{id}` avec un champ omis

Owner : **Aldrich**. Non vérifiable côté mobile (aucune route dossiers dans le dépôt API local, aucun appel production fait).

Ce que fait le mobile (`lib/app/services/dossier_put.dart`, `mergeDossierDraftForPut`) :

1. relit le dossier (`GET /dossiers/{id}`) juste avant l'envoi ;
2. y superpose seulement les champs modifiés (plusieurs modifications hors ligne sont fusionnées dans une seule ligne d'outbox) ;
3. garde une CNI complète venue du serveur, n'envoie jamais une CNI masquée ;
4. si le serveur ne renvoie que la CNI masquée, le champ `cni` est **omis** du `draft`.

Question : un `PUT` dont le `draft` omet `cni` laisse-t-il la CNI enregistrée intacte (fusion), ou remplace-t-il tout le brouillon (CNI effacée) ?  
Si c'est un remplacement : prévoir un `PATCH /dossiers/{id}` partiel, ou ignorer les clés absentes côté API. Tant que la réponse n'est pas connue, une modification d'un dossier dont la CNI est masquée par le serveur peut effacer cette CNI.

---

## Carte

`flutter_map` (Leaflet) + OpenStreetMap. Pas de token Mapbox requis.
