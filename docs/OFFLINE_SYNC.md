# Offline + synchro : état réel (déc. 2026)

Bilan aligné sur le code (`NetworkService`, Drift, outbox, `SessionService`, cache annuaire, espace producteur). Distingue **technicien** et **producteur**.

## Architecture

```
connectivity_plus ──► NetworkService.online
        │                    │
        │                    ├── OutboxService.flush() (retour réseau + boot + Sync UI)
        │                    └── SyncController / chip « Hors ligne »
        ▼
AppDatabase (Drift, mbay_diaay_tech) : schéma v5, fichier SQLite non chiffré
  ├── local_producers   : fiches créées / hydratées / archivées / éditées localement
  ├── local_plots       : parcelles + contourJson (GPS), syncStatus pending|synced
  ├── local_crop_plans  : cultures par parcelle et saison (pending|synced)
  ├── outbox_entries    : file mutations (pending | error | sent | dead)
  │                       + attempts + nextAttemptAt (backoff)
  └── local_commerce    : ventes / charges / récoltes locales (technicien)

ProducerRepository : cache SharedPreferences de GET /producers (+ orgs) par tenant
ReadCache          : dernière lecture réussie des hubs (alertes, prix, dossiers…)
SessionService     : vérité UI en mémoire (Rx) ; hydrate Drift au boot
MyPlots (producteur) : plots + cropPlans dans Drift (owner `MOI`)
ProducerSpace      : snapshot prefs `producer_space_snapshot_v1` + saisies `local:`
```

Services au boot (`main.dart`) : `NetworkService` → `AppDatabase` → `SessionService` → `ApiClient` → `ProducerRepository` → `OutboxService` (écoute `online` + flush retardé ~2 s). Technicien : `restoreProducers()`. Producteur : `restoreProducerSpace()`.

### Réseau

- `NetworkService` : connectivité réelle (`connectivity_plus`) **et** bascule manuelle Profil › « Réseau (simulation) » (`simulatedOffline`). Le même toggle existe sur l’écran Synchronisation.
- `online = deviceOnline && !simulatedOffline`.
- Seul `ConnectivityResult.none` compte comme hors ligne (évite faux « offline » simulateur / filaire).
- **Debounce ~1,5 s** avant de basculer en offline sur un `none` transitoire (cold start Android) ; retour en ligne immédiat.
- **`ApiClient` fail-fast** si `!online` (appareil ou simulation) : plus de timeout 20 s en chaîne au boot hors ligne.
- **Shell / `refreshProducers`** : hors ligne → rejoue le cache prefs + Drift (fiches, parcelles, cultures, commerce), **aucun** GET `tenants` / `producers` / `plots` / `activity`.

### Drift

- Fichier : `lib/app/data/local/app_database.dart` · tables : `tables.dart` · schéma **v5**.
- Génération : `dart run build_runner build`.
- `SessionService.revoke()` **attend** `clearCache()` et `clearAll()` avant de continuer, et purge aussi `ReadCache`.

### Write path local-first

1. **Toujours** persister en local **avant** le réseau (fiche → `local_producers` ; parcelle → `local_plots` + `contourJson` ; cultures → `local_crop_plans` ; édition fiche / parcelle ; charges et ventes producteur → snapshot ; dossier → cache prefs).
2. Enqueue outbox (`clientMutationId` + `clientCode` / `clientId`) même online. Cultures : une entrée stable `crops:{plotCode}`. Édition fiche : `producer-update:{code}`. Validation parcelle : `plot-validate:{localId}` même sans `remoteId` (le flush lève `WAIT:`).
3. Tenter l’appel API ; succès réel → reconcile `remoteId` + **marquer l’entrée `sent` tout de suite**. Un NETWORK (même avalé par `runWithRetry`) laisse l’entrée `pending`.
4. Flush ordonné : `producer/create` → `producer/update` → `plot/create` → `plot/update|validate` → `crops/sync` → campagnes → plans → reste. Le flush appelle le vrai `OutboxService.flush()` (succès, retry, WAIT, marquage sent).
5. `loadPlots` : lit d’abord les parcelles locales `pending` (et celles encore dans l’outbox), **puis** merge le GET. Une update locale n’est jamais réécrite en `synced` avant ce merge.
6. Boot : `hydrateLocalProducers()` réapplique village, archive, édition Drift si l’outbox n’a pas confirmé. `hydrateLocalPlots()` réinjecte le pending par-dessus la mémoire. `hydrateLocalCropPlans()` + `refreshPendingFromOutbox()`.

### Merge et hydratation

- `applyServerProducers` conserve l’édition et l’archive déjà en mémoire (pas seulement `isNew`).
- `hydrateLocalProducers` réapplique les champs Drift quand la fiche est déjà là **et** qu’une mutation locale n’est pas confirmée (ou archive / `isNew`).
- Tant que l’outbox n’a pas marqué `sent`, un GET ne doit pas faire disparaître la saisie, y compris après fermeture de l’app.

### Outbox

- `OutboxService.enqueueProducerCreate` / `enqueueGeneric` / `enqueueOrReplace` ; payload tagué `_tenant`.
- Flush : au retour réseau, au démarrage, depuis l’écran Synchronisation, et après backoff.
- Skip du flush seulement si hors ligne, session seed/`local:`, ou JWT distant absent. **Les mutations restent en file.**
- **Backoff** : 2 s, 4 s, 8 s, 16 s, 32 s, 60 s. Erreurs réseau, `WAIT:` ou route d’écriture 404 restent `pending` sans plafond. Erreurs métier : max 5 tentatives → `dead`.
- **Plus de skip silencieux** commerce 404 : l’entrée reste en file, l’UI dit que c’est gardé sur le téléphone (`offline.commerceWait`).
- Cultures producteur (`ownerClientId = MOI`) : entrée outbox `crops:{plotCode}` qui lève `WAIT:` (route `/me/crops` absente). Pas d’envoi fantôme. L’écran succès affiche `offline.cropsWait`.
- Dispatch create producteur : `POST /dossiers` (+ upload pièces + `submit`), **pas** `POST /producers`. Dès que le POST réussit, `dossierId` est écrit dans le payload. Un submit raté reprend à l’upload / submit, **sans** recréer le dossier.
- Plot create : `/producers/{ownerRemoteId}/plots` ou `/me/plots`. `clientMutationId` est déjà dans le contrat mobile de création de parcelle. Le serveur peut encore ignorer `contour` : le polygone reste dans Drift.
- Autres routes (`/me/expenses`, `/me/sales`, `/dossiers`, corrections, commerce) : le contrat mobile actuel **ne documente pas** `clientMutationId`. La protection client est le marquage `sent` immédiat après succès, pour ne pas rejouer au flush.
- Photos / pièces : ajout, remplacement et retrait sont local-first + outbox. Le fichier copié hors cache temporaire est conservé jusqu’à l’envoi.
- UI Sync : `markSent(flushed: n)` ne retire de `pending` que ce qui a vraiment été envoyé ; bandeau si `error` / `dead`.

---

## Inventaire vérifié dans le code

### Technicien : ce qui marche hors ligne

| Parcours | Mécanisme |
|---|---|
| Cold start | PIN local, `restoreProducers()` cache + Drift, fail-fast API, pas de freeze |
| Consulter l’annuaire déjà téléchargé | Cache prefs + `hydrateLocalProducers` (édition / archive locales réappliquées) |
| Recherche annuaire hors ligne | Filtre local sur le cache ; pas d’appel `GET /producers?q=` |
| Accueil hors ligne **et** en ligne | Bandeau `offline.expired` après 7 jours sans synchro |
| Fiche : lecture identité / photos | Cache prefs `producer_record_cache_{id}` si un GET a déjà réussi |
| Alertes qualité de la fiche | Cache `ReadCache` ; hors ligne ou échec : cache + `offline.cacheHint` ; jamais lu : `offline.neverLoaded` |
| Créer une fiche | Local-first Drift + outbox ; `dossierId` persisté si submit échoue |
| Éditer une fiche | Local-first `saveProducerEdit` + outbox `producer/update` ; survit au cold start |
| Archiver / restaurer | Persisté Drift (`archived`) ; pas d’API dédiée |
| GPS / relevé parcelle | Local-first Drift + contour + outbox |
| Modifier / supprimer une parcelle | Local d’abord ; outbox update/delete ; delete marqué `sent` si le DELETE réussit |
| Valider la géométrie | Local + outbox même online ; `WAIT:` sans `remoteId` |
| Cultures par saison | Drift + outbox `crops/sync` |
| Commerce vente / charge (technicien) | Ledger + `LocalCommerce` + outbox `/commerce/entries` ; message `offline.commerceWait` |
| Photos / pièces sur fiche existante | Fichier persisté + outbox ajout / remplacement / retrait |
| Corrections | Outbox `correction/create` ; entrée `sent` si le POST direct réussit |
| « À compléter » | Dérivé des fiches / parcelles / cultures déjà en mémoire + Drift |
| Carte | GET `/plots` ; en échec (même en ligne) repli Drift / mémoire ; hors ligne : centroïdes locaux |
| Hubs (dossiers, alertes, prix, opérations, agro, aide plan) | Cache de la dernière lecture ; hors ligne affichage du cache ; jamais lu : état vide explicite |
| Écritures hubs (prix, opérations, campagnes / plans assistés) | Local-first + outbox `http` (routes présentes au contrat mobile) |
| File Sync | Réhydratée depuis Drift au boot |

### Producteur : ce qui marche hors ligne

| Parcours | Mécanisme |
|---|---|
| Cold start / consultation espace | Snapshot prefs `/me/*` + Drift MOI ; empty state si jamais chargé |
| Bandeau 7 jours | Accueil espace producteur, comme le technicien |
| Changement de compte | Login : si l’id diffère du précédent, wipe snapshot, caches, Drift `MOI`. Même compte : données gardées. Expiration : on retient l’id, on ne wipe qu’au login d’un autre compte |
| Parcelles | `MyPlots` → Drift ; hors ligne l’onglet et le sélecteur de plan lisent Drift, avec `offline.cacheHint` ou `offline.neverLoaded` |
| Cultures | Drift ; outbox `WAIT:` (`/me/crops` absente) ; `offline.cropsWait` |
| Charges et ventes | Insertion locale `local:…` + snapshot + outbox ; `sent` si le POST réussit |
| Annulation charge / vente déjà envoyée | Local-first + outbox `POST /me/expenses|sales/:id/cancel` |
| Campagnes et plans | Insertion locale + snapshot + outbox ; édition d’une campagne `local:` met à jour snapshot **et** payload de création |
| Statut de campagne | Local-first + outbox `PATCH /me/campaigns/:id/status` |
| Compléter ma fiche | `patchFicheLocal` + outbox `me_producer` ; photo CNI persistée + outbox `me_piece` |
| Dossier d’adhésion | Cache prefs + brouillon local + outbox create/update/submit/pièces ; `sent` après succès direct |
| `loadFiche` / statut dossier | Snapshot si hors ligne ou GET en échec |
| Corrections | Même écran que le technicien ; file locale |

### Encore fragile ou dépendant de l’API

| Limite | Détail |
|---|---|
| **Pas d’annuaire sans 1er sync** | Hors ligne froid sans cache = empty state ; fiches Drift locales restent |
| **Fiche jamais ouverte en ligne** | Sans cache `producer_record_*`, identité en clair / photos serveur indisponibles hors ligne (la liste annuaire reste) |
| **Hub jamais ouvert en ligne** | Sans `ReadCache`, état vide `offline.neverLoaded`, pas d’erreur bloquante |
| **Write API plots/crops** | Le serveur peut refuser ou ignorer `contour`. Mutations restent locales / outbox |
| **Cultures producteur** | Pas de `POST /me/crops` : file `WAIT:`, dépendance Aldrich |
| **Commerce API technicien** | Route `/commerce/entries` souvent 404 : reste en file |
| **Idempotence serveur** | Hors création de parcelle, le contrat mobile ne prévoit pas `clientMutationId`. Le client évite le rejeu en marquant `sent` |
| **Photos d’opération hub** | Upload / suppression photo d’opération encore liés au réseau (fichier non copié hors picker dans cette livraison) |
| **Carte** | Pas de tuiles Niayes empaquetées (voir décision ci-dessous) |
| **SQLCipher** | Non activé (voir décision ci-dessous) |

---

## Décisions

### SQLCipher

**Non réalisé dans cette livraison.** Raisons :

- Les bases terrain existantes sont en schéma **v5 non chiffré**. Un passage SQLCipher exige d’ouvrir l’ancien fichier, exporter vers un fichier chiffré, remplacer, et gérer la perte de clé. Une erreur de migration rendrait illisibles fiches, parcelles, cultures et outbox déjà saisies.
- `sqlcipher_flutter_libs` remplace `sqlite3_flutter_libs` sur Android, iOS et macOS. Ce n’est pas un simple flag Drift.
- En debug macOS, le trousseau est déjà contourné (`AppSecureStorage` → prefs) : une clé SQLCipher n’y serait pas mieux protégée.
- Les **jetons et le PIN restent dans le secure storage**, indépendamment de Drift.

À faire plus tard : migration one-shot testée sur les trois OS, clé dans le secure storage, conservation de la v5, procédure de récupération si la clé est absente.

### Politique hors ligne

- **Durée max** : 7 jours sans synchro réussie (`SessionService.offlineMax`), alignée sur la durée du refresh token. Au-delà, bandeau `offline.expired` sur l’accueil technicien (hors ligne **et** en ligne) et sur l’espace producteur. **Les données locales ne sont pas effacées.**
- **Révocation / déconnexion** : `revoke()` attend le wipe Drift, caches, PIN, rôle.
- **Changement de compte producteur** : wipe snapshot / Drift `MOI` / caches seulement si l’id change. Même compte : données conservées.
- **Changement de compte technicien** (reconnexion avec un autre e-mail) : `revoke()` puis message de réinitialisation.
- Session refresh refusée (401) : reconnexion, PIN et données locales conservés, sauf autre compte.

### Tuiles carte hors ligne

**Non empaquetées.** Un fond MBTiles Niayes (OSM ou satellite, zooms utiles) pèse facilement plusieurs dizaines de Mo et impose une mise à jour des tuiles. Hors ligne, la carte affiche les parcelles déjà connues (centroïdes Drift) sur fond clair. Le relevé GPS (caméra, coins, surface) n’a pas besoin de tuiles. À rouvrir si le terrain exige un fond de carte sans réseau.

---

## Recette hors ligne

Simulation : Profil › « Réseau (simulation) », ou le chip de l’écran Synchronisation.

### Cold start

1. Sync au moins une fois **en ligne**.
2. Couper le réseau (simulation) → tuer l’app → rouvrir → PIN.
3. Attendu : shell, chip « Hors ligne », annuaire / récents, parcelles + cultures locales, aucun enchaînement de timeouts API.
4. Éditer une fiche ou une parcelle hors ligne, tuer l’app, rouvrir : la saisie est encore là.
5. Install frais hors ligne : empty state clair.

### Write offline

1. Hors ligne → créer fiche → relever parcelle (3+ points) → déclarer cultures → Valider.
2. Éditer la fiche, noter une correction.
3. Tuer l’app → rouvrir → fiche + parcelle + cultures encore là (Drift).
4. Rétablir le réseau → flush auto ordonné → `remoteId` rattaché. Un succès déjà obtenu en ligne n’est pas renvoyé.
5. Création de fiche : si `POST /dossiers` a réussi et `submit` a échoué, le retour réseau reprend submit, sans second dossier.
6. Producteur : charge / vente / plan / dossier hors ligne restent visibles après kill, file Sync non vide, libellé « Gardé sur le téléphone… ».

### Dépendances API

Cultures producteur, commerce 404, `contour` ignoré : la file ne passe pas à « envoyé ». L’écran Sync et les toasts le disent.

Voir aussi : `docs/ETAT_PROJET.md`, `docs/STORE_ET_ALDRICH.md`, `docs/INTEGRATION_API.md`.
