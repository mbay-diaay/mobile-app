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
  ├── local_producers   : fiches créées / hydratées / archivées localement
  ├── local_plots       : parcelles + contourJson (GPS), syncStatus pending|synced
  ├── local_crop_plans  : cultures par parcelle et saison (pending|synced)
  ├── outbox_entries    : file mutations (pending | error | sent | dead)
  │                       + attempts + nextAttemptAt (backoff)
  └── local_commerce    : ventes / charges / récoltes locales (technicien)

ProducerRepository : cache SharedPreferences de GET /producers (+ orgs) par tenant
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
- `SessionService.revoke()` appelle `clearAll()` (outbox + producers + plots + cultures + commerce) et purge les caches prefs (annuaire par tenant, snapshot producteur, dossier, fiches).

### Write path local-first

1. **Toujours** persister en local **avant** le réseau (fiche → `local_producers` ; parcelle → `local_plots` + `contourJson` ; cultures → `local_crop_plans` ; édition fiche / parcelle ; charges et ventes producteur → snapshot ; dossier → cache prefs).
2. Enqueue outbox (`clientMutationId` + `clientCode` / `clientId`) même online. Cultures : une entrée stable `crops:{plotCode}`. Édition fiche : `producer-update:{code}`.
3. Tenter l’appel API ; succès → reconcile `remoteId` + marquer outbox `sent` ; NETWORK → pending (`runWithRetry(acceptNetworkAsSuccess: true)`).
4. Flush ordonné : `producer/create` → `producer/update` → `plot/create` → `plot/update|validate` → `crops/sync` → campagnes → plans → reste.
5. `loadPlots` : hors ligne ou NETWORK → Drift seulement. En ligne : **merge** API + locaux pending (jamais d’écrasement). Les cultures locales `pending` ne sont pas écrasées par le GET.
6. Boot : `hydrateLocalPlots()` + `hydrateLocalCropPlans()` + `refreshPendingFromOutbox()`.

### Outbox

- `OutboxService.enqueueProducerCreate` / `enqueueGeneric` / `enqueueOrReplace` ; payload tagué `_tenant`.
- Flush : au retour réseau, au démarrage, depuis l’écran Synchronisation, et après backoff.
- Skip du flush seulement si hors ligne, session seed/`local:`, ou JWT distant absent. **Les mutations restent en file.**
- **Backoff** : 2 s, 4 s, 8 s, 16 s, 32 s, 60 s. Erreurs réseau, `WAIT:` ou route d’écriture 404 restent `pending` sans plafond. Erreurs métier : max 5 tentatives → `dead`.
- **Plus de skip silencieux** commerce 404 : l’entrée reste en file, l’UI dit que c’est gardé sur le téléphone.
- Cultures producteur (`ownerClientId = MOI`) : entrée outbox `crops:{plotCode}` qui lève `WAIT:` (route `/me/crops` absente). Pas d’envoi fantôme.
- Dispatch create producteur : `POST /dossiers` (+ upload pièces + `submit`), **pas** `POST /producers`.
- Plot create : `/producers/{ownerRemoteId}/plots` ou `/me/plots`. Le serveur peut encore ignorer `contour` : le polygone reste dans Drift.
- UI Sync : `markSent(flushed: n)` ne retire de `pending` que ce qui a vraiment été envoyé ; bandeau si `error` / `dead`.

---

## Inventaire vérifié dans le code

### Technicien : ce qui marche hors ligne

| Parcours | Mécanisme |
|---|---|
| Cold start | PIN local, `restoreProducers()` cache + Drift, fail-fast API, pas de freeze |
| Consulter l’annuaire déjà téléchargé | Cache prefs + `hydrateLocalProducers` |
| Accueil hors ligne | `_HomeOffline` : tuiles, récents, empty state si jamais syncé |
| Fiche : lecture identité / photos | Cache prefs `producer_record_cache_{id}` si un GET a déjà réussi |
| Créer une fiche | Local-first Drift + outbox ; photos CNI copiées hors cache temporaire |
| Éditer une fiche | Local-first `saveProducerEdit` + outbox `producer/update` |
| Archiver / restaurer | Persisté Drift (`archived`) ; pas d’API dédiée |
| GPS / relevé parcelle | Local-first Drift + contour + outbox |
| Modifier / supprimer une parcelle | Local d’abord ; outbox update/delete si ids serveur ; création jamais partie = outbox annulée |
| Valider la géométrie | Local + outbox `plot/validate` |
| Cultures par saison | Drift + outbox `crops/sync` |
| Commerce vente / charge (technicien) | Ledger + `LocalCommerce` + outbox `/commerce/entries` (reste en file si 404) |
| Photos / pièces sur fiche existante | Fichier persisté + outbox `producer_piece` |
| Corrections | Outbox `correction/create` ; message honnête si pas encore envoyé |
| « À compléter » | Dérivé des fiches / parcelles / cultures déjà en mémoire + Drift |
| Carte | Parcelles locales (lat/lng Drift) sur fond clair ; tuiles OSM absentes hors ligne |
| File Sync | Réhydratée depuis Drift au boot |

### Producteur : ce qui marche hors ligne

| Parcours | Mécanisme |
|---|---|
| Cold start / consultation espace | Snapshot prefs `/me/*` + Drift MOI ; empty state si jamais chargé |
| Parcelles | `MyPlots` → Drift ; outbox `POST /me/plots` |
| Cultures | Drift ; outbox `WAIT:` (`/me/crops` absente) ; libellé honnête |
| Charges et ventes | Insertion locale `local:…` + snapshot + outbox `/me/expenses` `/me/sales` |
| Campagnes et plans | Insertion locale + snapshot + outbox `/me/campaigns` `/me/plans` |
| Compléter ma fiche | `patchFicheLocal` + outbox `me_producer` ; photo CNI persistée + outbox `me_piece` |
| Dossier d’adhésion | Cache prefs + brouillon local + outbox create/update/submit/pièces |
| Corrections | Même écran que le technicien ; file locale |

### Encore fragile ou dépendant de l’API

| Limite | Détail |
|---|---|
| **Pas d’annuaire sans 1er sync** | Hors ligne froid sans cache = empty state ; fiches Drift locales restent |
| **Fiche jamais ouverte en ligne** | Sans cache `producer_record_*`, identité en clair / photos serveur indisponibles hors ligne (la liste annuaire reste) |
| **Write API plots/crops** | Le serveur peut refuser ou ignorer `contour`. Mutations restent locales / outbox |
| **Cultures producteur** | Pas de `POST /me/crops` : file `WAIT:`, dépendance Aldrich |
| **Commerce API technicien** | Route `/commerce/entries` souvent 404 : reste en file, plus de `skipped` |
| **Annulation charge / vente déjà envoyée** | Demande le réseau (écriture serveur). Une saisie encore `local:` s’annule hors ligne |
| **Outils hub technicien** (prix, opérations agro, plans assistés) | Encore réseau-first : hors périmètre des parcours terrain listés, à brancher plus tard |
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

- **Durée max** : 7 jours sans synchro réussie (`SessionService.offlineMax`), alignée sur la durée du refresh token. Au-delà, bandeau `offline.expired` : reconnectez-vous dès que le réseau revient. **Les données locales ne sont pas effacées.** Décision produit d’un verrou plus dur : non tranchée, donc pas de wipe automatique.
- **Révocation / déconnexion** : `revoke()` wipe Drift, caches, PIN, rôle.
- **Changement de compte** (reconnexion avec un autre e-mail) : `revoke()` puis message de réinitialisation. Même compte : données locales conservées.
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
4. Install frais hors ligne : empty state clair.

### Write offline

1. Hors ligne → créer fiche → relever parcelle (3+ points) → déclarer cultures → Valider.
2. Éditer la fiche, noter une correction.
3. Tuer l’app → rouvrir → fiche + parcelle + cultures encore là (Drift).
4. Rétablir le réseau → flush auto ordonné → `remoteId` rattaché.
5. Producteur : charge / vente / plan / dossier hors ligne restent visibles après kill, file Sync non vide, libellé « Gardé sur le téléphone… ».

### Dépendances API

Cultures producteur, commerce 404, `contour` ignoré : la file ne passe pas à « envoyé ». L’écran Sync et les toasts le disent.

Voir aussi : `docs/ETAT_PROJET.md`, `docs/STORE_ET_ALDRICH.md`, `docs/INTEGRATION_API.md`.
