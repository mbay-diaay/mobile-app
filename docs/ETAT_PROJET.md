# État du projet — Mbay Diaay (30 nov. 2026)

Document de reprise + **brief direction** (copiable).  
À lire en premier avant de reprendre le code ou d’arbitrer une priorisation.

**Périmètre agent mobile** : `mbay-diaay-mobile` uniquement. Web Angular = Aldrich (ne pas toucher).

**Session 30/11** : front Aldrich synchronisé (`bede39e`, SIG Mapbox) ; mobile `main` = PR #1 mergée ; API prod health OK (167 routes OpenAPI) ; CI mobile corrigée (`flutter analyze --no-fatal-infos`). Voir `docs/INTEGRATION_API.md`.

---

## Brief direction — à coller / envoyer tel quel

> **Date** : 30 novembre 2026  
> **Objet** : Point d’avancement Mbay Diaay avant mise sur store  
> **Périmètre** : App mobile terrain + API + front web SCOOP

### En une phrase

**On est prêts pour une mise sur store du parcours technicien** (connexion, annuaire, lecture parcelles, corrections). **Pas encore prêts** pour une sync complète des nouvelles fiches / GPS / cultures ni pour un vrai compte producteur serveur — ça attend 3 routes API chez Aldrich.

### Ce qui est livré

| Pilier | Statut | Preuve |
|---|---|---|
| **App mobile technicien** | **Prêt** sur `main` | PR [#1](https://github.com/mbay-diaay/mobile-app/pull/1) mergée ; auth activate/sign-in, PIN sécurisé, offline, outbox |
| **Front web (SCOOP + SIG)** | **En cours / à jour** côté Aldrich | `main` @ `bede39e` (carte SIG Mapbox, modules M2–M5) |
| **API production** | **Opérationnelle** | `GET /v1/health` → ok ; 167 routes ; auth tech + lecture producteurs/parcelles OK |
| **CI mobile** | Pipeline en place | analyze (sans infos fatales) + tests |

### Ce qui bloque encore

1. **`POST /producers`** — créer une fiche depuis le terrain ne part pas encore au serveur (reste en local / file d’attente).
2. **Écriture parcelles / cultures** — GPS et cultures restent sur le téléphone (API = lecture seule).
3. **Write commerce** — ventes/charges/récoltes persistées localement ; sync API absente.
4. **Carte mobile** — onglet remis, fond encore **mock** (pas Mapbox / GPS réel).
5. **Store** — keystore Android / App Store + compte Review déjà **validé coop** + code 5 chiffres.
6. **Doc publique auth** — page `authentification-mobile.html` encore sur `activate` (obsolète).

### Décision demandée à la direction

| Option | Contenu store semaine prochaine | Condition |
|---|---|---|
| **A — Store technicien** (recommandé) | Connexion tech, annuaire, consultation, corrections | Keystore + compte Review ; message clair « sync create en V+1 » |
| **B — Attendre sync complète** | + création fiches / GPS / cultures serveur + auth producteur | Aldrich livre les 3 routes ci-dessus **avant** soumission |

### Message type à Aldrich (si ping)

> Priorités API bloquantes mobile : (1) `POST /producers` + write plots/crops, (2) `/auth/producer/register` + `sign-in`, (3) reseeder comptes démo. Mobile déjà aligné lecture + PATCH + corrections sur OpenAPI prod.

### Décisions tech déjà prises (ne pas rouvrir sans raison)

| Décision | Statut | Implication |
|---|---|---|
| **Une seule app mobile** (technicien + producteur via `role_gate`) | Actée | Proto `mbay-diaay-producer` = archive uniquement |
| Stack mobile | Flutter 3.27+ / GetX / Drift (outbox) / secure storage | Continuer ; pas de rewrite |
| API cible | `https://api.mbaydiaay.com/v1` | Aldrich owner back ; Mobile consomme le contrat OpenAPI **déployé** |
| Front admin | Analog (`web-angular/`) = production ; React = archive | Ne plus développer dans `src/` React |
| i18n FR / WO | GetX Translations ; shell tech + producteur branchés `.tr` (déc. 2026) | Relecture locuteur avant « officiel » — `docs/I18N_WOLOF.md` |
| Offline | `connectivity_plus` + Drift outbox + cache annuaire | Bilan à jour : `docs/OFFLINE_SYNC.md` |

### Axes restants — arbitrage

| Prio | Axe | Owner | Statut |
|---|---|---|---|
| **P0** | `/auth/producer/*` | **Aldrich** | Bloquant producteur serveur |
| **P0** | `POST /producers` + write plots/crops | **Aldrich** | Bloquant terrain write |
| **P0** | Keystore + AAB / App Store + compte Review | **Produit / Mobile** | Bloquant soumission store |
| **P2** | Chiffrement des photos en attente ; permissions UI depuis `/me` | Mobile | Post-store |
| **P3** | i18n WO : relecture locuteur + restes auth/survey/commerce | Mobile + locuteur | Qualité — shell fait (`I18N_WOLOF.md`) |

---

## 1. Décisions produit actives (détail)

| Décision | Détail |
|---|---|
| **Une seule app mobile** | `mbay-diaay-mobile` : choix **Technicien / Producteur** (`role_gate`). |
| **Proto producteur séparé** | `~/Dev/mbay-diaay-producer` = **archive** (2ᵉ store si exigée). |
| **Répartition équipe** | **CTO + agent** : mobile + front. **Aldrich** : back API (+ web Angular sur `main`). |
| **API cible mobile** | `https://api.mbaydiaay.com/v1` (`--dart-define=API_URL=…`). |
| **Front web** | `mbay-diaay` → `web-angular/` (Analog) ; `origin/main` = travail Aldrich. |

---

## 2. Dépôts & branches

| Dépôt | Chemin | Branche | Notes |
|---|---|---|---|
| Mobile | `/Users/moha/Dev/mbay-diaay-mobile` | **`main`** (`e603662`+) | PR #1 mergée 30/11 ; CI analyze corrigée. |
| Web | `/Users/moha/Dev/mbay-diaay` | **`main`** (`bede39e`) | SIG Mapbox + modules M2–M5 (Aldrich). |
| API | prod `api.mbaydiaay.com` | OpenAPI live (167 paths) | Clone GitHub local souvent inaccessible / périmé. |
| Producer (proto) | `/Users/moha/Dev/mbay-diaay-producer` | `main` (pas de remote) | Archive. |

---

## 3. Relancer / se connecter

```bash
cd /Users/moha/Dev/mbay-diaay-mobile
flutter pub get
flutter run -d macos          # aperçu design (recommandé)
# iOS si Simulator.app dispo :
flutter run -d iPhone
```

Cibles : iOS pods ≥ 15.0 · macOS ≥ 12.0.

| Mode | Comment |
|---|---|
| **Seed local (démo)** | Écran 01 → **« Accès seed local · Fatou Sarr (PIN 1234) »** — sans API |
| Technicien e-mail (quand seed API OK) | `fatou.sarr@cradesc.example` / OTP `000000` |
| Admin web (réf.) | `aissatou.ndiaye@cradesc.example` / OTP `000000` |
| Technicien téléphone | Code 5 chiffres gestionnaire + MDP |
| Producteur | Inscription/connexion API + `/me/*` ; seed shell via « Compte seed » debug |

API health : `GET https://api.mbaydiaay.com/v1/health`  
Comptes : `mbay-diaay-api/docs/COMPTES_RECETTE.md` (prod : souvent `INVALID_CREDENTIALS`).

---

## 4. Fait récemment

### Déc. 2026 — UI / i18n (main `e8a2dcd`…`f509325`)

- **Placeholders logo** : blocs « Logo » stables en attendant le symbole officiel (`BrandLogo`).
- **Tirets cadratin** retirés des textes utilisateur (libellés, toasts, i18n).
- **Wolof shell technicien** : Accueil / Producteurs / Todo / Carte / Profil / Sync + bascule fiable.
- **Wolof shell producteur** : nav + Accueil / Finance / Parcelles / Campagnes (dates, catégories, labels métier via `domain_labels`) ; Profil aussi.
- Doc : [`docs/I18N_WOLOF.md`](I18N_WOLOF.md) · bilan offline enrichi : [`docs/OFFLINE_SYNC.md`](OFFLINE_SYNC.md).

### Sessions 22–25/11

- Une app dual-rôle + charte producteur alignée technicien  
- i18n FR/WO ; seed local ; offline simulé ; Espace producteur densifié  
- **25/11 — alignement OpenAPI prod** : mapping `ProducerDto`, `GET /plots`, PATCH + corrections + photo, create/plots/crops → outbox sans faux succès, sync `markSent` honnête, docs `INTEGRATION_API` / `ETAT_PROJET`
- **25/11 soir** : `Routes.authIntent` (nouveau / déjà inscrit) ; web PR #14 statut technicien Actif ; APK Android debug pour tests

### Déjà en place (socle)

- Auth technicien, PIN secure storage, devices, shell 01–25 + vente/charge (design)  
- `GET /producers` + cache ; outbox Drift (partiel)  
- Survey GPS réel, cultures locales  
- Docs auth tech/producteur, `PHASE2`, `OFFLINE_SYNC`, `I18N_WOLOF`, `AUDIT_ECRANS`

---

## 5. Pas fait / goulots

1. ~~Auth producteur API~~ → **fait** (register + phone/sign-in + device + `/me/*`)  
2. CRUD producers / plots / crops **sur prod** (Aldrich) — outbox + Drift OK ; dossiers API partiels  
3. Seed comptes démo prod (Aldrich) + compte Review validé coop  
4. **Store** : keystore Android + soumission AAB / iOS  
5. Phase 3 polish : carte réelle, permissions UI `/me`, photos ops, lien formulaire → `/dossiers`  
6. ~~Sync réconciliation + LocalProducers / connectivity / dual-rôle / PR #1~~ → **fait**  

**Web** : Aldrich sur `main` (SIG en cours de polish).

---

## 6. Axes d’amélioration (tableau opérationnel)

Voir aussi le **Brief CTO** en tête de document.

| Priorité | Axe | Owner |
|---|---|---|
| P0 | ~~Session dual-rôle~~ | Mobile (**fait**) |
| P0 | `/auth/producer/register` + `sign-in` | Aldrich (fallback local mobile **fait**) |
| P0 | Aligner prod API CRUD producers + plots/crops | Aldrich + Mobile |
| P1 | ~~Réconciliation outbox + markSent + LocalProducers~~ | Mobile (**fait**) |
| P1 | ~~Cold start producteur + logout au switch rôle~~ | Mobile (**fait**) |
| P1 | Corrections producteur + fiche | Mobile + API |
| P2 | ~~`connectivity_plus`~~ | Mobile (**fait**) |
| P2 | Chiffrement des photos en attente (données déjà chiffrées) | Mobile |
| P2 | Permissions depuis `/me` | Mobile |
| P2 | ~~Commit WIP~~ | Mobile (**fait**) |
| P3 | App Review (compte pré-activé) ; masquer seed en release | Produit / Mobile |
| P3 | i18n : auth / survey / commerce encore FR hardcodé + relecture WO | Mobile + locuteur |

---

## 7. Revue code (Bugbot — 23/11 soir)

Périmètre : changements non commités Phase 2 (dual-rôle, seed, outbox, i18n, shell producteur).  
Agent : [Bugbot Mobile](2ca36dca-fcc9-4801-8d11-ba128d813822).

### Confirmés OK

| Point | Note |
|---|---|
| `clearTokens` / garde `appRole` (`main.dart`) | Ne casse plus la session producteur au cold start |
| `queueRemote: false` après create | Évite le double POST *immédiat* |
| `loadDemoCatalog()` | Uniquement via seed explicite |
| Parcours tech refuse producteur | `clearTokens` + message |

### Findings ouverts (reprendre demain)

| Sévérité | Finding | Fichier (indicatif) |
|---|---|---|
| Critique | Cold start `appRole=producer` + jetons → `producerHome` sans `GET /me` → UI seed si `user.id` vide | `splash.dart`, `producer_home.dart` |
| Critique | Flush outbox « sent » sans réconcilier `SessionService` (`remoteId` / `code`) → risque 2ᵉ POST / UI non sync | `outbox_service.dart`, `session_service.dart` |
| Élevée | Sync `markSent()` vide tout `pending` même si flush a envoyé 0 | `sync.dart` |
| Élevée | « Changer de rôle » = `clearAppRole()` seulement → JWT de l’autre parcours reste | `profile.dart` |
| Élevée | Onglet À compléter = toujours `MockData.todos` | `todo.dart` |
| Élevée | Création offline : Drift outbox oui, `LocalProducers` jamais écrit → cold start fiche absente + fantôme serveur | `new_producer.dart` + Drift |
| Moyenne | Identifiants seed pré-remplis / annoncés (OK démo, risque release) | `producer_login.dart`, i18n |
| Moyenne | Compteur SCOOP biaisé + boutons seed sans garde `kReleaseMode` | `producers.dart`, `phone.dart` |
| Ouvert (ancien) | Entitlements macOS Release | `macos/` |
| Faible (ancien) | Unlock affiche PIN en clair | Proto OK |

### Analyze

`dart analyze` sur modules critiques : **0 erreur**, quelques infos style (`prefer_const`, braces).

---

## 8. Design vs données

### Technicien
| Zone | Design | Données |
|---|---|---|
| Auth + PIN + download | ✅ | API + trousseau |
| Annuaire / recherche | ✅ | API + cache ; mock seulement via seed local |
| Fiche / nouveau | ✅ | Mix API / local / outbox |
| GPS / cultures / carte / todo / sync UI | ✅ | Local + mock (todo = MockData) |
| Commerce / correction | ✅ UI | Pas d’API métier complète |

### Producteur
| Zone | Design | Données |
|---|---|---|
| Role gate + auth UI | ✅ | API absente ; seed / aperçu |
| Espace producteur (23) | ✅ densifié | Contenu maquette (MockData) |
| Shell Accueil / Parcelles / Calendrier / Profil | ✅ | Placeholders / seed |

---

## 9. Checklist store (option A)

1. Générer `android/key.properties` + keystore (hors git) → `flutter build appbundle`.  
2. Compte technicien déjà activé pour App Review / Play.  
3. Ping Aldrich pour date des 3 routes write si option B.  
4. Web / SIG : laisser Aldrich ; ne pas bloquer le store tech.

---

## 10. Liens

- Auth tech : `docs/AUTHENTIFICATION_TECHNICIEN.md` · https://www.mbaydiaay.com/docs/authentification-mobile.html  
- Auth producteur : `docs/AUTHENTIFICATION_PRODUCTEUR.md`  
- Écrans : `docs/ECRANS.md`  
- Audit design + i18n : `docs/AUDIT_ECRANS.md`  
- i18n Wolof (correctifs déc. 2026) : `docs/I18N_WOLOF.md`  
- Offline : `docs/OFFLINE_SYNC.md`  
- Intégration : `docs/INTEGRATION_API.md`  
- Swagger : https://api.mbaydiaay.com/v1/docs  
- Front : `/Users/moha/Dev/mbay-diaay/web-angular`  
- API : `/Users/moha/Dev/mbay-diaay-api`
