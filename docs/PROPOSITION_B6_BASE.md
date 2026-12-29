# B6 — Base locale non chiffrée (proposition, sans migration)

> **Remplacée le 29/12/2026** : chiffrement par valeur en place, voir « Chiffrement des données locales » dans `OFFLINE_SYNC.md`.

La base Drift (`mbay_diaay_tech`) est un fichier SQLite **non chiffré**. Elle peut contenir des fiches, des brouillons de dossier et des numéros ou photos de CNI encore en file.

**Pas de migration dans cette livraison.** Passer à SQLCipher maintenant obligerait à ouvrir les bases terrain déjà en schéma v7, exporter, rechiffrer et remplacer le fichier. Une erreur rendrait illisibles les saisies hors ligne. Ce n’est pas une opération à lancer avant le 30 sans essai sur Android, iOS et macOS, ni procédure si la clé manque.

## Solution sans danger avant le 30

1. **Ne pas migrer** les téléphones déjà en service.
2. **Réduire ce qui reste en clair** : après un envoi confirmé, retirer de Drift et des caches le n° de CNI et les chemins de photos dès que le serveur a l’id ; ne garder en local que ce qui n’est pas encore parti.
3. **PIN et jetons** restent dans le stockage sécurisé, indépendamment de Drift.
4. **Décider ensemble** plus tard : SQLCipher + clé dans le secure storage, conservation du schéma v7, test de reprise, et filet si la clé est absente.

Rien de ceci n’est implémenté ici : c’est une proposition à valider.
