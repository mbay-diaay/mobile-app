# Offline + synchro — état réel (déc. 2026)

Bilan aligné sur le code (`NetworkService`, Drift, outbox, `SessionService`, cache annuaire). Distingue **technicien** et **producteur**.

## Architecture

```
connectivity_plus ──► NetworkService.online
        │                    │
        │                    ├── OutboxService.flush() (retour réseau + boot + Sync UI)
        │                    └── SyncController / chip « Hors ligne »
        ▼
AppDatabase (Drift, mbay_diaay_tech) — schéma v4
  ├── local_producers   — fiches créées / hydratées localement (par tenant)
  ├── local_plots       — parcelles + contourJson (GPS), syncStatus pending|synced
  ├── outbox_entries    — file mutations (pending | error | sent | dead | skipped)
  └── local_commerce    — ventes / charges / récoltes locales

ProducerRepository — cache SharedPreferences de GET /producers (+ orgs) par tenant
SessionService     — vérité UI en mémoire (Rx) ; hydrate Drift au boot
MyPlots (producteur) — plots + cropPlans en SharedPreferences (P2 : unifier Drift)
```

Services au boot (`main.dart`) : `NetworkService` → `AppDatabase` → `SessionService` → `ApiClient` → `ProducerRepository` → `OutboxService` (écoute `online` + flush retardé ~2 s).

### Réseau

- `NetworkService` : connectivité réelle (`connectivity_plus`) **et** bascule manuelle Profil › simulation (`simulatedOffline`).
- `online = deviceOnline && !simulatedOffline`.
- Seul `ConnectivityResult.none` compte comme hors ligne (évite faux « offline » simulateur / filaire).
- **Debounce ~1,5 s** avant de basculer en offline sur un `none` transitoire (cold start Android) ; retour en ligne immédiat.
- **`ApiClient` fail-fast** si `!online` (appareil ou simulation) : plus de timeout 20 s en chaîne au boot hors ligne.
- **Shell / `refreshProducers`** : hors ligne → rejoue le cache prefs + Drift, **aucun** GET `tenants` / `producers` / `plots` / `activity`.

### Drift

- Fichier : `lib/app/data/local/app_database.dart` · tables : `tables.dart` · schéma **v4** (`local_plots` + `tenantId`).
- Génération : `dart run build_runner build`.
- `SessionService.revoke()` appelle `clearAll()` (outbox + producers + plots + commerce).

### Write path local-first (game-changer)

1. **Toujours** persister Drift **avant** le réseau (fiche → `local_producers` ; parcelle → `local_plots` + `contourJson`).
2. Enqueue outbox (`clientMutationId` + `clientCode` / `clientId`) même online.
3. Tenter POST ; succès → reconcile `remoteId` + marquer outbox `sent` ; NETWORK → pending silencieux (`runWithRetry(acceptNetworkAsSuccess: true)`).
4. Flush ordonné : `producer/create` → `plot/create` (résout `ownerRemoteId`) → validate / docs.
5. `loadPlots` : **merge** API + locaux pending (jamais d’écrasement).
6. Boot : `hydrateLocalPlots()` avec `restoreProducers()`.

### Outbox

- `OutboxService.enqueueProducerCreate` / `enqueueGeneric` ; `clientMutationId` UUID (aussi dans body plot) ; payload tagué `_tenant`.
- Flush : au retour réseau, au démarrage, et depuis l’écran Synchronisation ; **tri** producer → plot → reste.
- Skip si hors ligne, session seed/`local:`, ou JWT distant absent.
- Max 5 tentatives → `dead` ; routes commerce 404 legacy → `skipped` ; create producteur **rejoue** les erreurs (choix A dossiers).
- Dispatch create producteur : `POST /dossiers` (+ upload pièces + `submit`), **pas** `POST /producers` ; puis `SessionService.reconcileProducerCreate` (+ `setPlotOwnerRemote`).
- Plot create : résout path `/producers/{ownerRemoteId}/plots` ou `/me/plots` ; `reconcilePlotCreate`.
- UI Sync : `markSent(flushed: n)` ne retire de `pending` que ce qui a vraiment été envoyé.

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
| Cultures par saison | `SessionService.cropPlans` (mémoire ; P1 Drift) |
| Commerce vente / charge | Ledger mémoire + `LocalCommerce` Drift ; outbox `/commerce/entries` (souvent `skipped` si route absente) |
| PIN / unlock / activation flag | Secure storage + prefs (indépendant du réseau) |
| File « à envoyer » / Sync UI | `pending` + outbox Drift ; chip réseau |

### Producteur

| Capacité | Mécanisme |
|---|---|
| Parcelles / cultures de l’espace | `MyPlots` → `SharedPreferences` (`producer_space.my_plots` / `my_crops`) |
| Snapshot `/me/*` | Prefs `producer_space_snapshot_v1` (summary, ledger, plans, campagnes, fiche) servi au boot hors ligne |
| UI shell Accueil–Campagnes | Données seed / locales / cache ; empty state si pas de snapshot |
| Auth seed locale | Pas d’API ; outbox flush no-op |

---

## Ce qui ne marche pas / limites

| Limite | Détail |
|---|---|
| **Pas d’annuaire sans 1er sync** | Hors ligne froid sans cache prefs = empty state explicite (plus de page morte + timeouts) ; seed / fiches Drift locales restent |
| **Crops tech** | Encore mémoire `cropPlans` (P1 : `local_crop_plans`) ; plots = Drift v4 OK |
| **Write API plots/crops** | Prod encore lecture-first ; mutations restent locales / outbox en attente |
| **Commerce API** | Persisté Drift ; sync réelle absente → entrées souvent `skipped` |
| **Carte** | Fond mock ; pas de tuiles Niayes offline |
| **Todo « À compléter »** | Encore largement mock / counters locaux |
| **Producteur métier serveur** | Pas d’outbox Drift dédiée producteur ; finance seed = contenu libre non i18n |
| **SQLCipher** | Drift non chiffré (P2) |
| **Durée max offline / politique révocation** | Wipe complet = `revoke()` ; pas de TTL offline produit formalisé au-delà de la session refresh (7 j) |
| **Seed** | Flush outbox volontairement bloqué (`isLocalSession` / `protectSeedSession`) |

---

## Technicien vs producteur

| | Technicien | Producteur |
|---|---|---|
| Drift outbox | Oui (create dossiers, docs, plots génériques, commerce) | Non (parcours seed / `/me` cache) |
| Cache annuaire / espace | Oui (`producers_cache_*` + fallback) | Snapshot prefs `/me/*` |
| Plots persistés | Mémoire (+ API GET si online) | Prefs `MyPlots` |
| Flush auto | Oui si JWT réel + online | No-op en seed |

### Cold start Android (lecture)

1. Sync au moins une fois **en ligne**.  
2. Kill app → mode avion → rouvrir.  
3. Attendu : shell en quelques secondes, chip « Hors ligne », annuaire / récents (tech) ou snapshot Accueil (producteur), **aucun** enchaînement de timeouts API.  
4. Install frais hors ligne : empty state clair, pas de freeze.

### Write offline (phase game-changer)

1. Mode avion → créer fiche → relever parcelle (3+ points) → Valider.  
2. Kill app → rouvrir → fiche + parcelle encore là (Drift).  
3. Wi‑Fi → flush auto → `remoteId` rattaché ; Sync vide.  
4. Flap mid-POST : pas de dialogue panique ; pending → reconnect → commit.

---

## Pour un offline « solide » (reste à faire)

1. Tables Drift (ou store unifié) pour **plots + cropPlans + corrections** tech, pas seulement mémoire.  
2. Routes API write plots/crops/commerce **stables** + rejeu outbox sans `skipped` silencieux.  
3. SQLCipher (ou équivalent) sur Drift.  
4. Indicateur sync branché sur compteurs outbox réels (pending / error / dead).  
5. Politique claire : durée max hors ligne, wipe à révocation / changement de compte, réconciliation `remoteId` systématique.  
6. Producteur : même modèle outbox si les écritures `/me/*` deviennent critiques hors ligne.

Voir aussi : `docs/ETAT_PROJET.md`, `docs/STORE_ET_ALDRICH.md`, `docs/INTEGRATION_API.md`.
