# Offline + synchro — état réel (déc. 2026)

Bilan aligné sur le code (`NetworkService`, Drift, outbox, `SessionService`, cache annuaire). Distingue **technicien** et **producteur**.

## Architecture

```
connectivity_plus ──► NetworkService.online
        │                    │
        │                    ├── OutboxService.flush() (retour réseau + boot + Sync UI)
        │                    └── SyncController / chip « Hors ligne »
        ▼
AppDatabase (Drift, mbay_diaay_tech) — schéma v5
  ├── local_producers   — fiches créées / hydratées localement (par tenant)
  ├── local_plots       — parcelles + contourJson (GPS), syncStatus pending|synced
  ├── local_crop_plans  — cultures par parcelle et saison (pending|synced)
  ├── outbox_entries    — file mutations (pending | error | sent | dead | skipped)
  │                       + attempts + nextAttemptAt (backoff)
  └── local_commerce    — ventes / charges / récoltes locales

ProducerRepository — cache SharedPreferences de GET /producers (+ orgs) par tenant
SessionService     — vérité UI en mémoire (Rx) ; hydrate Drift au boot
MyPlots (producteur) — plots + cropPlans dans Drift (owner `MOI`) ; migration prefs une fois
```

Services au boot (`main.dart`) : `NetworkService` → `AppDatabase` → `SessionService` → `ApiClient` → `ProducerRepository` → `OutboxService` (écoute `online` + flush retardé ~2 s). Technicien : `restoreProducers()`. Producteur : `restoreProducerSpace()`.

### Réseau

- `NetworkService` : connectivité réelle (`connectivity_plus`) **et** bascule manuelle Profil › simulation (`simulatedOffline`).
- `online = deviceOnline && !simulatedOffline`.
- Seul `ConnectivityResult.none` compte comme hors ligne (évite faux « offline » simulateur / filaire).
- **Debounce ~1,5 s** avant de basculer en offline sur un `none` transitoire (cold start Android) ; retour en ligne immédiat.
- **`ApiClient` fail-fast** si `!online` (appareil ou simulation) : plus de timeout 20 s en chaîne au boot hors ligne.
- **Shell / `refreshProducers`** : hors ligne → rejoue le cache prefs + Drift, **aucun** GET `tenants` / `producers` / `plots` / `activity`.

### Drift

- Fichier : `lib/app/data/local/app_database.dart` · tables : `tables.dart` · schéma **v5** (`local_crop_plans` + backoff outbox).
- Génération : `dart run build_runner build`.
- `SessionService.revoke()` appelle `clearAll()` (outbox + producers + plots + cultures + commerce).

### Write path local-first (game-changer)

1. **Toujours** persister Drift **avant** le réseau (fiche → `local_producers` ; parcelle → `local_plots` + `contourJson` ; cultures → `local_crop_plans`).
2. Enqueue outbox (`clientMutationId` + `clientCode` / `clientId`) même online. Cultures technicien : une entrée stable `crops:{plotCode}`.
3. Tenter POST ; succès → reconcile `remoteId` + marquer outbox `sent` ; NETWORK → pending silencieux (`runWithRetry(acceptNetworkAsSuccess: true)`).
4. Flush ordonné : `producer/create` → `plot/create` → `plot/validate` → `crops/sync` → reste.
5. `loadPlots` : **merge** API + locaux pending (jamais d’écrasement). Les cultures locales `pending` ne sont pas écrasées par le GET. Les parcelles serveur lues sont aussi persistées Drift pour le cold start hors ligne.
6. Boot : `hydrateLocalPlots()` + `hydrateLocalCropPlans()` + `refreshPendingFromOutbox()`.

### Outbox

- `OutboxService.enqueueProducerCreate` / `enqueueGeneric` / `enqueueOrReplace` ; `clientMutationId` UUID (aussi dans body plot) ; payload tagué `_tenant`.
- Flush : au retour réseau, au démarrage, depuis l’écran Synchronisation, et après backoff ; **tri** producer → plot → validate → crops → reste.
- Skip si hors ligne, session seed/`local:`, ou JWT distant absent.
- **Backoff** : 2 s, 4 s, 8 s, 16 s, 32 s, 60 s. Erreurs réseau ou dépendance (`WAIT:`) restent `pending` sans plafond. Erreurs métier : max 5 tentatives → `dead`.
- Routes commerce 404 legacy → `skipped` ; create producteur **rejoue** les erreurs (choix A dossiers). Cultures / parcelles 404 restent en file (pas de skip silencieux).
- Dispatch create producteur : `POST /dossiers` (+ upload pièces + `submit`), **pas** `POST /producers` ; puis `SessionService.reconcileProducerCreate` (+ `setPlotOwnerRemote`).
- Plot create : résout path `/producers/{ownerRemoteId}/plots` ou `/me/plots` ; `reconcilePlotCreate`.
- Cultures technicien : `POST/PATCH/DELETE /producers/{id}/crops` une fois `ownerRemoteId` + `plotRemoteId` connus.
- UI Sync : `markSent(flushed: n)` ne retire de `pending` que ce qui a vraiment été envoyé ; bandeau si `error` / `dead`. Compteurs `pendingCount` / `errorCount` / `deadCount`.
- La file UI est réhydratée depuis Drift au boot (plus de perte à la fermeture).

---

## Ce qui marche hors ligne

### Technicien

| Capacité | Mécanisme |
|---|---|
| Consulter l’annuaire déjà téléchargé | Cache `SharedPreferences` (`ProducerRepository.cached`, fallback clé tenant / dernière clé) + `hydrateLocalProducers` Drift |
| Accueil hors ligne | `_HomeOffline` : tuiles, récents, historique local, empty state si jamais syncé |
| Créer une fiche | **Local-first** : Drift + outbox (`clientCode`) puis POST dossiers ; survit kill app |
| GPS / relevé parcelle | **Local-first** : Drift `local_plots` + contour + outbox ; flush au retour réseau |
| Caméra / calcul surface | 100 % local (`geolocator`, `camera`, `maps_toolkit`) — pas de tuiles carte |
| Cultures par saison | Drift `local_crop_plans` + outbox `crops/sync` ; envoi dès que parcelle + fiche ont un id serveur |
| Commerce vente / charge | Ledger mémoire + `LocalCommerce` Drift ; outbox `/commerce/entries` (souvent `skipped` si route absente) |
| PIN / unlock / activation flag | Secure storage + prefs (indépendant du réseau) |
| File « à envoyer » / Sync UI | `pending` réhydraté depuis l’outbox Drift ; chip réseau ; erreurs visibles |

### Producteur

| Capacité | Mécanisme |
|---|---|
| Parcelles / cultures de l’espace | `MyPlots` → Drift (`ownerClientId = MOI`) ; ancien cache prefs migré une fois |
| Envoi parcelles | Outbox `POST /me/plots` (même chemin que le relevé) |
| Cultures producteur | Persistées Drift ; **pas** d’envoi (route `/me/crops` absente du contrat mobile) |
| Snapshot `/me/*` | Prefs `producer_space_snapshot_v1` (summary, ledger, plans, campagnes, fiche) servi au boot hors ligne |
| UI shell Accueil–Campagnes | Données seed / locales / cache ; empty state si pas de snapshot |
| Auth seed locale | Pas d’API ; outbox flush no-op |

---

## Ce qui ne marche pas / limites

| Limite | Détail |
|---|---|
| **Pas d’annuaire sans 1er sync** | Hors ligne froid sans cache prefs = empty state explicite (plus de page morte + timeouts) ; seed / fiches Drift locales restent |
| **Write API plots/crops** | Contrat mobile : tech `/producers/:id/plots` et `/crops` ; le serveur peut encore refuser ou ignorer `contour`. Mutations restent locales / outbox en attente |
| **Cultures producteur** | Pas de `POST /me/crops` côté mobile : dépendance Aldrich si l’envoi devient requis |
| **Commerce API** | Persisté Drift ; sync réelle absente → entrées souvent `skipped` |
| **Carte** | Fond mock / OSM ; pas de tuiles Niayes offline empaquetées |
| **Todo « À compléter »** | Encore largement dérivé des compteurs locaux |
| **SQLCipher** | Drift non chiffré (P2) |
| **Durée max offline / politique révocation** | Wipe complet = `revoke()` ; pas de TTL offline produit formalisé au-delà de la session refresh (7 j) |
| **Seed** | Flush outbox volontairement bloqué (`isLocalSession` / `protectSeedSession`) |
| **Serveur ignore parfois `contour`** | Le contour reste sur le téléphone (Drift) ; dépendance API si le polygone doit vivre côté serveur |

---

## Technicien vs producteur

| | Technicien | Producteur |
|---|---|---|
| Drift outbox | Oui (dossiers, docs, plots, cultures, commerce) | Plots `/me/plots` ; cultures locales seulement |
| Cache annuaire / espace | Oui (`producers_cache_*` + fallback) | Snapshot prefs `/me/*` + Drift MOI |
| Plots persistés | Drift v5 | Drift v5 (ex-prefs) |
| Cultures persistées | Drift v5 | Drift v5 |
| Flush auto | Oui si JWT réel + online | Oui si JWT réel + online (plots) |

### Cold start Android (lecture)

1. Sync au moins une fois **en ligne**.  
2. Kill app → mode avion → rouvrir.  
3. Attendu : shell en quelques secondes, chip « Hors ligne », annuaire / récents (tech) ou snapshot Accueil (producteur), parcelles + cultures locales, **aucun** enchaînement de timeouts API.  
4. Install frais hors ligne : empty state clair, pas de freeze.

### Write offline (phase game-changer)

1. Mode avion → créer fiche → relever parcelle (3+ points) → déclarer cultures → Valider.  
2. Kill app → rouvrir → fiche + parcelle + cultures encore là (Drift).  
3. Wi‑Fi → flush auto ordonné → `remoteId` rattaché ; Sync vide si le serveur accepte.  
4. Flap mid-POST : pas de dialogue panique ; pending → backoff → reconnect → commit.

---

## Pour un offline « solide » (reste à faire)

1. SQLCipher (ou équivalent) sur Drift.  
2. Routes API write commerce stables + cultures producteur `/me/crops` si le métier l’exige (Aldrich).  
3. Persistance serveur du `contour` GPS si encore ignoré.  
4. Politique claire : durée max hors ligne, wipe à révocation / changement de compte.  
5. Tuiles carte Niayes hors ligne (MBTiles) si le terrain le demande.  
6. Corrections / todo encore partiellement hors Drift.

Voir aussi : `docs/ETAT_PROJET.md`, `docs/STORE_ET_ALDRICH.md`, `docs/INTEGRATION_API.md`.
