# Offline + synchro : état réel (déc. 2026)

Bilan aligné sur le code (`NetworkService`, Drift, outbox, `SessionService`, cache annuaire, espace producteur). Distingue **technicien** et **producteur**.

## Architecture

```
connectivity_plus ──► NetworkService.online
        │                    │
        │                    ├── OutboxService.flush() (retour réseau + boot + Sync UI)
        │                    └── SyncController / chip « Hors ligne »
        ▼
AppDatabase (Drift, mbay_diaay_tech) : schéma v8, données personnelles chiffrées (AES-256)
  ├── local_producers   : fiches créées / hydratées / archivées / éditées localement
  ├── local_plots       : parcelles + contourJson (GPS), syncStatus pending|synced
  │                       clé {clientId, accountId} ; accountId vide = technicien
  ├── local_crop_plans  : cultures par parcelle et saison (pending|synced)
  │                       clé {plotCode, season, tenantId, accountId}
  ├── outbox_entries    : file mutations (pending | error | sent | dead)
  │                       + attempts + nextAttemptAt (backoff) + accountId
  └── local_commerce    : ventes / charges / récoltes locales (technicien)

ProducerRepository : cache SharedPreferences de GET /producers (+ orgs) par tenant
ReadCache          : dernière lecture réussie des hubs (alertes, prix, dossiers…)
SessionService     : vérité UI en mémoire (Rx) ; hydrate Drift au boot
MyPlots (producteur) : plots + cropPlans dans Drift (owner `MOI`, isolés par compte)
ProducerSpace      : snapshot prefs `producer_space_snapshot_v1_{id}` + saisies `local:`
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

- Fichier : `lib/app/data/local/app_database.dart` · tables : `tables.dart` · schéma **v7**.
- Migration v5 → v6 : colonnes `accountId`, nouvelles clés primaires parcelles / cultures. Ouverture v3 ou v4 → v6 : les tables absentes sont créées au schéma actuel (déjà avec `accountId`) ; `addColumn` n’est appliqué que si la table existait déjà, pour éviter un double ajout.
- Génération : `dart run build_runner build`.
- `SessionService.revoke()` **attend** `clearCache()` et `clearAll()` avant de continuer, purge aussi `ReadCache` et les snapshots producteur (clés isolées comprises).
- D’anciennes lignes outbox au statut `skipped` restent lisibles comme closes ; ce statut n’est plus écrit.

### Write path local-first

1. **Toujours** persister en local **avant** le réseau (fiche → `local_producers` ; parcelle → `local_plots` + `contourJson` ; cultures → `local_crop_plans` ; édition fiche / parcelle ; charges et ventes producteur → snapshot ; dossier → cache prefs). La persistance Drift est attendue avant l’écran de succès.
2. Enqueue outbox (`clientMutationId` + `clientCode` / `clientId`) même online. Cultures : une entrée stable `crops:{plotCode}`. Édition fiche : `producer-update:{code}`. Validation parcelle : `plot-validate:{localId}` même sans `remoteId` (le flush lève `WAIT:`). Mutations producteur : colonne `accountId` + payload `_account`.
3. Tenter l’appel API ; succès réel → reconcile `remoteId` + **marquer l’entrée `sent` tout de suite**. Un NETWORK (même avalé par `runWithRetry`) laisse l’entrée `pending`.
4. Flush ordonné : `producer/create` → `producer/update` → `plot/create` → `plot/update|validate` → `crops/sync` → campagnes → plans → reste. Le flush appelle le vrai `OutboxService.flush()` (succès, retry, WAIT, marquage sent). Une entrée d’un autre compte producteur est ignorée, jamais envoyée sous le JWT courant. Une ligne producteur legacy encore sans `accountId` ne part sous aucun JWT.
5. `loadPlots` : lit d’abord les parcelles locales `pending` (et celles encore dans l’outbox), **puis** merge le GET. Une update locale n’est jamais réécrite en `synced` avant ce merge. L’écriture Drift du serveur (`persistLocalPlot` / `persistCropPlans`) est **attendue**, pour qu’un kill juste après le GET ne perde pas la copie locale.
6. Boot : `hydrateLocalProducers()` réapplique village, archive, édition Drift si l’outbox n’a pas confirmé. `hydrateLocalPlots()` réinjecte le pending par-dessus la mémoire. `hydrateLocalCropPlans()` + `refreshPendingFromOutbox()`.

### Merge et hydratation

- `applyServerProducers` prend la copie serveur, sauf fiche encore `isNew` ou archivée locale. L’édition pending est réappliquée ensuite par `hydrateLocalProducers` **seulement** si l’outbox de cette fiche est encore ouverte.
- `hydrateLocalProducers` réapplique les champs Drift quand la fiche est déjà là **et** qu’une mutation locale n’est pas confirmée (ou archive / `isNew`). Une entrée déjà `sent` n’empêche plus la mise à jour serveur.
- Tant que l’outbox n’a pas marqué `sent`, un GET ne doit pas faire disparaître la saisie, y compris après fermeture de l’app.
- Espace producteur : `loadFiche` garde les champs locaux tant qu’un `me_producer` est pending. `keepPlans` ne garde un plan que si son outbox est encore ouverte. Après un `POST /me/plans` réussi, l’id `local:` est remplacé par l’id serveur. GET dossiers : les brouillons `local:` (ou encore pending) restent, les dossiers serveur s’ajoutent ou se mettent à jour.
- `GET /me/plots` est persisté dans Drift (`synced`) sans écraser une ligne pending, puis servi hors ligne.

### Outbox

- `OutboxService.enqueueProducerCreate` / `enqueueGeneric` / `enqueueOrReplace` ; payload tagué `_tenant` et, pour le producteur, `_account`.
- Flush : au retour réseau, au démarrage, depuis l’écran Synchronisation, et après backoff.
- Skip du flush seulement si hors ligne, session seed/`local:`, ou JWT distant absent. **Les mutations restent en file.**
- Isolation par compte : au changement de producteur, les saisies du précédent restent sur le téléphone, taguées, et **ne partent jamais** sous le nouveau JWT. Au retour du même compte, elles peuvent être envoyées. Même compte : rien n’est effacé. `markPlotSent` et le marquage des cultures filtrent par compte, pour que deux comptes avec le même `clientId` ne soient pas marqués ensemble.
- Classement propriétaire : `me_*` et `dossier` sont producteur. `plot` / `crops` le sont seulement si `ownerClientId = MOI` (ou chemin `/me/`). `dossier_document` est producteur si `clientMutationId` commence par `dossier-doc:` (page dossier) ; les pièces d’une création de fiche technicien restent technicien. Une culture technicien n’est jamais attribuée à un producteur, ni bloquée pour le technicien.
- Lignes legacy `accountId` vide : le stamp a lieu au **login producteur** et au **cold start** déjà connecté (`restoreProducerSpace`). Entrées technicien : jamais stampées par un login producteur. Une ligne producteur n’est attribuée automatiquement que si son propriétaire est **prouvé** : payload `_account` / `accountId` / `userId` / `producerUserId` qui correspond. Un identifiant unique mémorisé après coup (`producer_last_id`) n’est **pas** une preuve : l’ancien code ne listait pas tous les comptes, donc « dernier = seul » attribuerait les saisies de A au JWT de B. Sans preuve, la ligne reste non attribuée, visible avec le libellé `offline.awaitAccount`, et n’est jamais envoyée automatiquement. Modifier une parcelle, des cultures, un dossier, une charge, une vente ou une fiche encore sans compte ne tamponne jamais le compte courant : la retouche reste locale, l’entrée reste sans compte. Seule la confirmation explicite attribue l’ensemble lié (parcelle, cultures, outbox) au compte qui confirme. Au retour d’un compte, `isolateProducerAccount` n’attribue jamais les lignes sans propriétaire au compte précédent.
- Écran de confirmation : Sync et Parcelles affichent la liste des saisies en attente (type, libellé ou montant, date, parcelle ou dossier quand c’est connu). L’accueil producteur montre le même bandeau, sans le détail. La confirmation porte sur cette liste. « Ce ne sont pas mes saisies » laisse les lignes en attente, non envoyées, sans les supprimer, et affiche `offline.confirmDeclined`.
- Limite du téléphone partagé : une saisie vraiment sans preuve peut être confirmée par le producteur alors connecté, même s’il n’en est pas l’auteur. Le refus évite l’envoi, il n’identifie pas le propriétaire.
- Réparation à l’ouverture : si une base déjà en v6 (`5d97641`) a tagué d’un `accountId` producteur une culture technicien ou une pièce de création de fiche technicien, `repairMisattributedTechnicianOutbox` remet `accountId` à vide. Les lignes réellement producteur ne sont pas touchées.
- Parcelles et cultures `MOI` sans compte : restent visibles au producteur connecté comme données en attente de confirmation (`hydrateLocalPlots` / `hydrateLocalCropPlans` lisent aussi `accountId` vide), puis sont attribuées seulement après confirmation. La confirmation n’attribue jamais une ligne outbox dont le payload prouve un autre compte. `refreshUnconfirmedProducerData` est rappelé après chaque écriture outbox producteur, pour que le bandeau reste juste sans redémarrer l’app.
- File Sync : les libellés techniques (`me_expense · create`) sont remplacés par un type lisible (`offline.type.*`, FR + WO) et le contenu de la saisie. Un changement de langue recalcule ces libellés. `sendPlot` vérifie `mutationHeldForAccount` avant le POST, comme les autres envois directs.
- Preuves retenues pour le stamp automatique : `_account`, `accountId`, `userId`, `producerUserId` dans le payload, s’ils correspondent au compte courant. Un identifiant mémorisé seulement dans les prefs après coup n’en est pas une.
- Compteurs Sync et `refreshPendingFromOutbox` : filtrés par le compte / rôle courant. Le technicien voit ses entrées technicien.
- `plotByClientId` / `plotByCode` : résolus avec le `accountId` de l’entrée, pour ne pas lever si deux comptes partagent le même `clientId`.
- Dossier créé en ligne : l’id `local:` est remplacé par l’id serveur avant `load()`, pour ne pas afficher le brouillon et le dossier serveur ensemble.
- **Backoff** : 2 s, 4 s, 8 s, 16 s, 32 s, 60 s. Erreurs réseau, `WAIT:` ou route d’écriture 404 restent `pending` sans plafond. Erreurs métier : max 5 tentatives → `dead`.
- **409 « déjà reçu »** : si le serveur répond `CAMPAIGN_EXISTS` (ou un 409 équivalent) et qu’une campagne du même nom, du même compte et de la même période est déjà sur le serveur, l’id local est remplacé par l’id serveur et l’entrée passe `sent`. Même idée pour un plan, une parcelle, une charge, une vente ou un dossier quand le rapprochement est sûr. Sinon l’entrée reste visible avec `offline.alreadyExistsUnsure`, pas un code technique. Une ressemblance (même montant, même surface) ne marque pas l’entrée envoyée. Au lancement, les anciennes lignes `dead` de ce type sont rapprochées de la même façon, sans les effacer à la main.
- **Après une panne, app encore ouverte** : un envoi direct raté relance la file tout seul (délai 2 s). Panne de lecture de liste (réseau, 5xx, 408, 429) : on attend. 403 ou 404 sur la liste : le premier envoi part quand même. Si la réponse de cet envoi se perd, la saisie reste visible et l’app demande à l’utilisateur, sans second envoi automatique.
- **Verrou de saisie** : charge, vente, campagne, plan, parcelle et fiche ignorent un second glisser tant que le premier enregistrement n’est pas terminé.
- **Modification en file + nouvelle modification en ligne** (dossier technicien, « Mon dossier », fiche producteur, parcelle, profil, fiche de l’espace producteur) :
  - la nouvelle saisie est fusionnée dans l’entrée encore ouverte, y compris quand une modification plus ancienne est déjà `sent` (la ligne de reprise `id-<horodatage>` est retrouvée par `openOutboxFor`) ;
  - l’envoi direct passe par `OutboxService.sendOpen` : il attend l’envoi de la file en cours pour la même entrée, puis envoie tout ce qui attend (A + B) ; le PUT dossier relit le serveur puis y pose ces champs ;
  - une saisie arrivée pendant un envoi garde l’entrée ouverte (compteur de saisies) : elle n’est jamais marquée `sent` avec l’ancien contenu ; une modification ou un statut déjà envoyé par l’écran pendant cet envoi est renvoyé une fois, pour que la dernière valeur arrive en dernier ;
  - d’anciennes lignes ouvertes en double (build précédent) sont regroupées en une ; les autres passent `replaced`.
- **Plus de skip silencieux** commerce 404 : l’entrée reste en file. L’écran de succès n’affiche `offline.commerceWait` que si le POST n’est pas confirmé.
- Cultures producteur (`ownerClientId = MOI`) : entrée outbox `crops:{plotCode}` qui lève `WAIT:` (route `/me/crops` absente). Pas d’envoi fantôme. L’écran succès affiche `offline.cropsWait`.
- Dispatch create producteur : `POST /dossiers` (+ upload pièces + `submit`), **pas** `POST /producers`. Dès que le POST réussit, `dossierId` est écrit dans le payload. Chaque photo réussie est mémorisée dans `uploadedSides` pour ne pas être renvoyée à la reprise. Un submit raté reprend à l’upload / submit, **sans** recréer le dossier.
- Plot create : `/producers/{ownerRemoteId}/plots` ou `/me/plots`. `clientMutationId` est déjà dans le contrat mobile de création de parcelle. Le serveur peut encore ignorer `contour` : le polygone reste dans Drift.
- Autres routes (`/me/expenses`, `/me/sales`, `/dossiers`, corrections, commerce) : le contrat mobile actuel **ne documente pas** `clientMutationId`. La protection client est le marquage `sent` immédiat après succès, pour ne pas rejouer au flush.
- Photos / pièces : ajout, remplacement et retrait sont local-first + outbox. Le cache `producer_record_*` est réécrit après chaque changement local. Le fichier copié hors cache temporaire est conservé jusqu’à l’envoi.
- UI Sync : `markSent(flushed: n)` ne retire de `pending` que ce qui a vraiment été envoyé ; bandeau si `error` / `dead`. Le producteur ouvre la même file depuis Profil › Synchronisation, ou depuis le bandeau d’accueil s’il reste des saisies. L’écran montre les envois en attente, en erreur et déjà reçus, en FR + WO.

---

## Inventaire vérifié dans le code

### Technicien : ce qui marche hors ligne

| Parcours | Mécanisme |
|---|---|
| Cold start | PIN local, `restoreProducers()` cache + Drift, fail-fast API, pas de freeze |
| Consulter l’annuaire déjà téléchargé | Cache prefs + `hydrateLocalProducers` (édition / archive locales réappliquées seulement si l’outbox est encore ouverte) |
| Recherche annuaire hors ligne | Filtre local sur le cache ; pas d’appel `GET /producers?q=` |
| Accueil hors ligne **et** en ligne | Bandeau `offline.expired` après 7 jours sans synchro |
| Fiche : lecture identité / photos | Cache prefs `producer_record_cache_{id}` si un GET a déjà réussi ; réécrit après suppression ou remplacement local |
| Alertes qualité de la fiche | Cache `ReadCache` ; hors ligne ou échec : cache + `offline.cacheHint` ; jamais lu : `offline.neverLoaded` |
| Créer une fiche | Local-first Drift + outbox ; `dossierId` persisté si submit échoue ; photos déjà envoyées non renvoyées |
| Éditer une fiche | Local-first `saveProducerEdit` + outbox `producer/update` ; survit au cold start |
| Archiver / restaurer | Persisté Drift (`archived`) ; pas d’API dédiée |
| GPS / relevé parcelle | Local-first Drift + contour + outbox ; persist attendu avant l’ajout mémoire |
| Modifier / supprimer une parcelle | Local d’abord ; outbox update/delete ; delete marqué `sent` si le DELETE réussit |
| Valider la géométrie | Local + outbox même online ; `WAIT:` sans `remoteId` |
| Cultures par saison | Drift + outbox `crops/sync` |
| Commerce vente / charge (technicien) | Ledger + `LocalCommerce` + outbox `/commerce/entries` ; message d’attente seulement si l’envoi n’est pas confirmé |
| Photos / pièces sur fiche existante | Fichier persisté + outbox ajout / remplacement / retrait ; cache fiche réécrit |
| Corrections | Outbox `correction/create` ; entrée `sent` si le POST direct réussit |
| « À compléter » | Dérivé des fiches / parcelles / cultures déjà en mémoire + Drift |
| Carte | GET `/plots` ; en échec (même en ligne) repli Drift / mémoire ; hors ligne : centroïdes locaux |
| Hubs (dossiers, alertes, prix, opérations, agro, aide plan, périmètre) | Cache de la dernière lecture ; hors ligne affichage du cache ; jamais lu : état vide explicite |
| Détail dossier technicien | Cache de la dernière lecture (`tech_dossier_{id}`) ; hors ligne : cache + `offline.cacheHint` |
| Compteur fiches incomplètes | Cache `tech_incomplete` à la dernière lecture |
| Écritures hubs (prix, opérations, photos d’opération, dossiers, pièces, campagnes / plans assistés) | Local-first + outbox `http` (routes présentes au contrat mobile). Les fichiers sont copiés avant la mise en file |
| File Sync | Réhydratée depuis Drift au boot |

### Producteur : ce qui marche hors ligne

| Parcours | Mécanisme |
|---|---|
| Cold start / consultation espace | Snapshot prefs `/me/*` isolé par compte + Drift MOI ; empty state si jamais chargé |
| Bandeau 7 jours | Accueil espace producteur, comme le technicien |
| Changement de compte | Isolation : stamp du compte précédent, mémoire MOI / `cropPlans` / `ProducerSpace` vidée, snapshots namespacés. L’outbox du précédent reste, elle n’est pas envoyée sous le nouveau JWT. Même compte : données gardées. Expiration : on retient l’id. Cold start déjà connecté : stamp avant hydratation |
| Parcelles | `MyPlots` → Drift ; `GET /me/plots` persisté `synced` ; hors ligne l’onglet et le sélecteur de plan lisent Drift, avec `offline.cacheHint` ou `offline.neverLoaded` |
| Cultures | Drift isolé par compte ; outbox `WAIT:` (`/me/crops` absente) ; `offline.cropsWait` |
| Charges et ventes | Insertion locale `local:…` + snapshot + outbox ; `sent` si le POST réussit, avec remplacement de l’id local par l’id serveur. Une copie locale déjà reçue n’est pas recomptée à côté de la ligne serveur. Totaux et répartitions recalculés depuis les listes locales, y compris les saisies en attente, dès l’ouverture hors ligne |
| Annulation charge / vente déjà envoyée | Local-first + outbox `POST /me/expenses|sales/:id/cancel` |
| Campagnes et plans | Insertion locale + snapshot + outbox ; édition d’une campagne `local:` met à jour snapshot **et** payload de création ; pas de doublon de plan après envoi. Un second glisser pendant l’enregistrement est ignoré. Le même nom de campagne personnelle est refusé localement (`offline.campaignNameTaken`) |
| Statut de campagne | Local-first + outbox `PATCH /me/campaigns/:id/status` |
| Compléter ma fiche | `patchFicheLocal` + outbox `me_producer` ; `loadFiche` garde le pending ; photo CNI persistée + outbox `me_piece` |
| Dossier d’adhésion | Cache prefs isolé + brouillon local fusionné avec le GET + outbox create/update/submit/pièces ; `sent` après succès direct |
| `loadFiche` / statut dossier | Snapshot si hors ligne ou GET en échec ; pending `me_producer` non écrasé |
| Corrections | `POST /me/corrections` en file `me_correction` ; `sent` si l’envoi direct réussit |
| Profil et préférences | `PATCH /me` et `PUT /users/me/preferences` en file `http` ; hors ligne, le profil déjà chargé reste affiché |
| Anciennes pages périodes / plans | Création, statut et plan passent par `ProducerSpace` ; hors ligne la liste relit le snapshot local. Une liste déjà lue et vide affiche « Aucune période » ou « Aucun plan », pas une demande de reconnexion |
| Carte des parcelles | Hors ligne ou GET en échec : centroïdes Drift `MOI` déjà connus. Si les données producteur ont déjà été lues et qu’aucune parcelle n’a de GPS, la carte dit « Pas encore de GPS » |
| Finances, cultures, statistiques | Hors ligne : snapshot `ProducerSpace` (charges, ventes, plans). Des statistiques déjà lues et vides restent à zéro |
| Fiche culture | Hors ligne : charges, ventes et plan du snapshot, filtrés sur la culture |
| Sélecteur de culture | Hors ligne : cultures des plans locaux, sinon catalogue |
| Périmètre technicien | Cache `tech_perimeter` ; jamais lu : `offline.neverLoaded` |

### Encore fragile ou dépendant de l’API

| Limite | Détail |
|---|---|
| **Pas d’annuaire sans 1er sync** | Hors ligne froid sans cache = empty state ; fiches Drift locales restent |
| **Fiche jamais ouverte en ligne** | Sans cache `producer_record_*`, identité en clair / photos serveur indisponibles hors ligne (la liste annuaire reste) |
| **Hub jamais ouvert en ligne** | Sans `ReadCache`, état vide `offline.neverLoaded`, pas d’erreur bloquante |
| **Write API plots/crops** | Le serveur peut refuser ou ignorer `contour`. Mutations restent locales / outbox |
| **Cultures producteur** | Pas de `POST /me/crops` : file `WAIT:`, dépendance Aldrich |
| **Commerce API technicien** | Route `/commerce/entries` souvent 404 : reste en file |
| **Idempotence serveur** | Dépendance Aldrich : le contrat actuel n’accepte pas `clientMutationId` sur les charges, ventes, périodes, plans, parcelles et dossiers. Tant que ce n’est pas le cas, avant le premier envoi l’app note les ids déjà présents. Au renvoi, une saisie n’est « déjà reçue » que si elle était absente de cette liste, et deux saisies du téléphone ne sont jamais reliées au même id serveur. Une parcelle technicien compare aussi le nom envoyé (`Parcelle PA-…`). Une correspondance incertaine n’est pas renvoyée ni abandonnée : l’état reste visible (`offline.alreadyExistsUnsure`). |
| **Photos d’opération et pièces de dossier technicien** | Copie locale, file `http` avec `filePath`, envoi au retour du réseau. Une pièce gardée hors ligne reste visible sur le dossier |
| **Carte** | Pas de tuiles Niayes empaquetées (voir décision ci-dessous) |
| **Chiffrement** | Colonnes et caches personnels chiffrés ; photos en attente aussi (voir ci-dessous) |

### En-tête `Idempotency-Key`

Envoyé depuis le 29/12/2026 (l'API le comprend depuis la PR #2) :

- **Créations seulement** : POST de dossier, parcelle, charge, vente, période, plan, opération et prix (`ApiClient.idempotencyKeyFor`), quand ils partent de la file (`asCreation`).
- **Clé** = UUID v5 de l'identifiant de la saisie, du chemin et du contenu. Même saisie renvoyée telle quelle : même clé, le serveur rend sa première réponse. Contenu corrigé : autre clé, donc jamais de 422 `IDEMPOTENCY_KEY_REUSED`.
- **Pas les cultures** (`crops:<parcelle>` est stable : une culture supprimée puis redéclarée à l'identique serait perdue), ni les modifications.
- **409 `IDEMPOTENCY_IN_PROGRESS`** : réessayable, la saisie reste en file.
- La relecture de la liste avant un renvoi reste en place : elle couvre les contenus corrigés.

---

## Décisions

### Chiffrement des données locales

Chiffrement par valeur (AES-256-CTR + HMAC-SHA256, `LocalCipher`), pas SQLCipher : aucune base terrain à exporter ni à remplacer.

- **Clé** : 32 octets tirés au hasard par chaque téléphone au premier lancement, gardés dans le Keychain (iOS) ou le Keystore (Android). Jamais dans le dépôt, l'API ou les journaux. En debug macOS, elle est dans les préférences.
- **Base** : nom, téléphone et village des producteurs ; position, contour et nom des parcelles ; contenu de la file d'envoi ; libellé et producteur du journal ventes / charges.
- **Préférences** (`SealedPrefs`) : annuaire, GIE, fiches, dossiers, espace producteur, dernières lectures, nom et e-mail du compte.
- **Anciennes données** : chiffrées à l'ouverture (`sealExistingRows`, `sealExistingPrefs`), sans perte et rejouable.
- **Coffre qui ne répond pas** : trois essais, puis démarrage sans clé. La clé existante n'est jamais remplacée ; les saisies attendent le lancement suivant.
- **Clé perdue** : les caches se rechargent en ligne. Une saisie pas encore envoyée devient « Envoi bloqué », avec un message qui demande de la refaire.
- **Photos** (CNI, dossiers, opérations) : chiffrées dans `Documents/cni`, déchiffrées en mémoire pour l'aperçu et l'envoi. Le serveur reçoit la photo normale.
- **Dossier de l'application déplacé** (mise à jour iPhone, application déplacée ou restaurée sur Android) : une photo est retrouvée par son nom dans le dossier actuel (`preparePhotoFolder`).
- **Photos effacées** (`tidyStoredPhotos`, 15 s après le lancement puis chaque heure) : celles qu'aucune saisie n'attend plus, après une heure. Une photo refusée reste 7 jours. Les copies laissées par l'appareil photo dans le dossier temporaire partent au lancement suivant.
- **Reste en clair** : la copie temporaire d'une photo jusqu'au lancement suivant, codes, surfaces, montants, cultures, identifiants.

### Politique hors ligne

- **Durée max** : 7 jours sans synchro réussie (`SessionService.offlineMax`), alignée sur la durée du refresh token. Au-delà, bandeau `offline.expired` sur l’accueil technicien (hors ligne **et** en ligne) et sur l’espace producteur. **Les données locales ne sont pas effacées.**
- **Révocation / déconnexion** : `revoke()` attend le wipe Drift, caches, PIN, rôle, snapshots producteur.
- **Changement de compte producteur** : isolation par identifiant de compte. Les saisies non envoyées du précédent restent sur l’appareil et ne partent qu’au retour de ce compte. Même compte : données conservées.
- **Lignes producteur legacy sans propriétaire** : jamais envoyées sous un autre JWT. Attribution automatique seulement si le payload prouve le compte. Sinon elles restent en attente, visibles, et ne partent qu’après confirmation explicite du producteur connecté. Aucune saisie n’est effacée.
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
5. Création de fiche : si `POST /dossiers` a réussi et `submit` a échoué, le retour réseau reprend submit, sans second dossier. Les photos déjà envoyées ne sont pas renvoyées.
6. Producteur : charge / vente / plan / dossier / correction de fiche / profil hors ligne restent visibles après kill, file Sync non vide, libellé « Gardé sur le téléphone… ». Le total finance hors ligne égale la somme des charges locales. Un second glisser sur la même campagne ne crée pas de doublon.
7. Changement de compte producteur : les mutations du compte précédent ne partent pas sous le nouveau JWT.
8. Producteur : `GET /me/plots` en ligne, puis hors ligne, les parcelles serveur restent visibles.

### Dépendances API

Cultures producteur, commerce 404, `contour` ignoré : la file ne passe pas à « envoyé ». L’écran Sync et les toasts le disent.

### Preuve exécutée (simulation, sans production)

Recette automatisée, réseau simulé hors ligne, API factice locale :

1. `./tools/check_analyze.sh` → 0 issue.
2. `flutter test` → suite complète verte.
3. `flutter test test/offline_journeys_test.dart test/offline_recette_fixes_test.dart test/offline_sync_hardening_test.dart test/offline_tech_files_test.dart test/offline_crop_outbox_test.dart test/offline_old_pages_test.dart test/offline_migration_v6_test.dart` → parcours hors ligne verts : file, cold start, flush, changement de compte, finances, carte, fiche culture, périodes, plans, périmètre.

Recette à l’écran, 25 déc. 2026, navigateur local contre une API factice `127.0.0.1:4010` (pas la production, pas la session macOS déjà ouverte) :

1. Producteur local connecté en ligne : charge 1 500 F visible sur Accueil, Finance et Cultures.
2. Profil › « Réseau (simulation) » : les mêmes 1 500 F restent visibles hors ligne.
3. Charge 800 F saisie hors ligne : total 2 300 F, bandeau « 1 saisie en attente », toast « Gardé sur le téléphone ».
4. Rechargement de la page : les deux charges restent ; le retour réseau envoie la charge de 800 F.
5. Technicien local : PIN, annuaire, carte, À compléter et périmètre lisibles en ligne puis hors ligne. Le périmètre relit Coop Recette depuis le cache.
6. Après correctif : périodes, plans, statistiques et carte hors ligne, déjà lus à vide, n’affichent plus « Aucune lecture n’a encore été faite ».

Voir aussi : `docs/ETAT_PROJET.md`, `docs/STORE_ET_ALDRICH.md`, `docs/INTEGRATION_API.md`.
