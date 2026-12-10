# Pièges auth / session (mobile) — à ne pas reproduire

**Public** : devs mobile + Clément (store / build).  
**Contexte** : incidents Q&A déc. 2026 (seed Fatou, Reconnexion, navigation GetX).

Voir aussi : [`QA_LOCAL.md`](./QA_LOCAL.md) · [`AUTHENTIFICATION_TECHNICIEN.md`](./AUTHENTIFICATION_TECHNICIEN.md) · [`PITFALLS_UI_AUTH.md`](./PITFALLS_UI_AUTH.md) (alignement UI producteur = technicien).

---

## 1. `FocusNode was used after being disposed`

### Symptôme
Bandeau rouge Flutter sur l’écran auth (souvent **Reconnexion**), champ téléphone :
`A FocusNode was used after being disposed`.

### Cause
Avec GetX, `GetxController.onClose()` peut disposer les `FocusNode` **avant** que les `TextField` / listeners soient détachés — typique après `Get.offAllNamed(Routes.phone)` (session expirée) ou changement de route rapide. Un `requestFocus` async (ex. OTP après `Future.delayed`) aggrave le cas.

### Règles / fix
- Garder `requestFocus` / `unfocus` derrière `isClosed` (ou flag `_focusDisposed`).
- Dans `onClose` : `unfocus` → disposer les `TextEditingController` → **différer** `FocusNode.dispose()` en `addPostFrameCallback`.
- Préférer un `StatefulWidget` de champ qui **retire son listener** dans `State.dispose` plutôt qu’un `ListenableBuilder` fragile sur le nœud.
- Ne pas recréer la route phone si on y est déjà (bascule in-place du mode reconnexion).

Réf. code : `lib/app/modules/activation/phone.dart`, `sms_code.dart`, `producer_login.dart`.

---

## 2. « Session expirée » / Reconnexion en mode **seed**

### Symptôme
Bouton **Accès seed local · Fatou Sarr (PIN 1234)** ou unlock PIN `1234` → shell → immédiatement écran **Reconnexion** (« Votre session a expiré… »).

### Cause
Le seed ne posait pas (ou ne gardait pas) un jeton `local:`. Le shell appelait `refreshProducers()` → `GET /producers` sans JWT valide → **401** → `clearTokens` + `onSessionExpired` → `Get.offAllNamed(Routes.phone, reconnect: true)`. Outbox / `devices/register` pouvaient aussi déclencher le même chemin.

Confusion produit : le **PIN `1234`** est local (déverrouillage) ; ce n’est **pas** le code API à **5 chiffres**.

### Règles / fix
- Seed = `ensureLocalSeedSession()` : purge JWT + jeton `local:seed-tech` + flag démo persisté + catalogue MockData.
- **Aucun** appel API authentifié en seed (`ApiClient.protectSeedSession` / `isLocalSession` → throw `NETWORK` local, pas de 401 « expiry »).
- `onSessionExpired` : si seed / `local:` → **IGNORE** (logs `[SESSION] IGNORE…`) et ré-assert tokens ; ne jamais naviguer vers Reconnexion.
- Shell / outbox / devices : skip total si seed.
- Cold start + unlock : si `isDemoSeed`, reposer le jeton local **avant** le shell.
- 401 **sans** JWT remote : ne pas traiter comme expiration de session.

Réf. code : `lib/app/services/session_service.dart`, `api_client.dart`, `main.dart`, `shell.dart`.

---

## 3. Assertion `_dependents.isEmpty` (écran rouge)

### Symptôme
Écran rouge :
`'package:flutter/src/widgets/framework.dart': Failed assertion: … '_dependents.isEmpty': is not true.`

### Cause
Mise à jour massive de listes Rx (`producers.assignAll`, etc. dans `ensureLocalSeedSession`) **puis** `Get.offAllNamed` pendant que Theme / MediaQuery / Navigator ont encore des dependents. Aggravé par un **`Obx` autour de `GetMaterialApp`** (reconstruction du navigator entier).

### Règles / fix
- Navigation via `SessionService.safeOffAllNamed` (= `addPostFrameCallback` puis `Get.offAllNamed`).
- **Pas** d’`Obx` racine sur `GetMaterialApp` ; langue via `Get.updateLocale` (`LocaleService`).
- Seed **idempotent** : `ensureLocalSeedSession(quiet: true)` ne recharge pas les listes Rx si déjà en seed (splash / unlock / ignore expiry).

Réf. code : `lib/main.dart`, `SessionService.safeOffAllNamed`, `ensureLocalSeedSession`.

---

## 4. Overflow dropdown (inscription)

### Symptôme
Bande jaune « RIGHT OVERFLOWED BY … PIXELS » sur **GIE** / **Coopérative**.

### Fix (déc. 2026 UX)
Les dropdowns serrés sont remplacés par une **feuille pleine largeur** (`showChoiceSheet` / `ChoiceField` dans `widgets/choice_sheet.dart`). Si un dropdown reste ailleurs : `isExpanded: true` + `Text(…, overflow: TextOverflow.ellipsis, maxLines: 1)`.

Réf. : `phone.dart`, `producer_register.dart`, `choice_sheet.dart`.

---

## 5. UX auth (session / inscription) — notes déc. 2026

- Bandeau **session expirée** = `sessionBanner` (persisté à la frappe), distinct de `error` métier.
- Succès inscription technicien → écran `Routes.success` « Demande envoyée à [coop] » (`showHome: false`) puis Connexion — plus seulement une bannière verte.
- Erreurs métier : message FR court + CTA (`Réessayer`, `Changer de coop`, …) ; attente validation en **ambre**, pas en rouge.
- Seed Fatou : reste sous **Debug local** (kDebugMode), PIN `1234` ≠ code API 5 chiffres.

---

## Checklist avant de toucher auth / seed

- [ ] Pas de `FocusNode.dispose()` synchrone dans `onClose` GetX sans post-frame.
- [ ] Seed → jeton `local:` + aucun `GET/POST` auth tant que seed.
- [ ] Tout `Get.offAllNamed` critique → `safeOffAllNamed` (ou post-frame).
- [ ] Pas d’`Obx(() => GetMaterialApp(…))`.
- [ ] Dropdowns longs → `isExpanded` + ellipsis.
- [ ] Aucun secret API (e-mail/MDP/OTP prod) dans les docs versionnées ; demander à Produit.
- [ ] UI auth producteur = patterns `phone.dart` / `auth_form.dart` — voir [`PITFALLS_UI_AUTH.md`](./PITFALLS_UI_AUTH.md).
