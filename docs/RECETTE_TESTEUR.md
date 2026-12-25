# Fiche testeur : espace producteur

Cette fiche sert à vérifier les 8 points du jour. L'application à ouvrir est celle du dépôt `mbay-diaay-mobile` (une seule app, rôle Producteur).

## Lancer l'app

Dans un terminal :

```bash
cd /Users/moha/Dev/mbay-diaay-mobile
flutter run -d macos --dart-define=API_URL=https://api.mbaydiaay.com/v1
```

API de production : `https://api.mbaydiaay.com/v1`

Pour arrêter l'app ensuite (fermer la fenêtre ne suffit pas) :

```bash
./tools/stop_local.sh
```

Puis vérifier qu'il ne reste rien :

```bash
pgrep -lf 'mbay_diaay|flutter run'
```

## Se connecter

Deux cas, à ne pas mélanger.

### 1. Seed local (sans API)

D'anciennes notes (`docs/QA_LOCAL.md`, `docs/AUTHENTIFICATION_PRODUCTEUR.md`) parlent d'un bouton seed **Aïssa Diop**, téléphone affiché `77 000 00 00`. Dans le code actuel, ce bouton n'est plus branché sur l'écran de connexion. Ne comptez pas dessus.

Le fichier `lib/app/data/producer_seed.dart` décrit encore ce compte local. Ce n'est pas un compte API. La connexion producteur actuelle demande un téléphone et un **code à 5 chiffres**.

### 2. Compte API producteur (téléphone + code 5 chiffres)

Aucun téléphone ni code de producteur API n'est écrit dans ce dépôt. Demandez le compte au responsable (Produit). Les docs utiles :

- `docs/AUTHENTIFICATION_PRODUCTEUR.md` : parcours (rôle producteur, téléphone, code 5 chiffres)
- `docs/QA_LOCAL.md` : le dépôt dit de demander le compte à Produit / Aldrich
- Les comptes e-mail de `mbay-diaay-api/docs/COMPTES_RECETTE.md` sont pour le **web**, pas pour la connexion producteur mobile

Le compte doit être validé par la coopérative et relié à une fiche. Sinon l'app affiche que la fiche n'est pas encore reliée : ce n'est pas un bug des écrans ci-dessous.

## Hors ligne sans toucher au Wi-Fi

Ne coupez pas le Wi-Fi du Mac.

1. Onglet **Profil**
2. Ligne **Réseau (simulation)**
3. Touchez pour couper, puis pour rétablir

Les saisies restent sur le téléphone et partent plus tard.

## Point 1. Charges et recettes par culture

Où : onglet **Finance**.

Quoi faire : s'il y a des charges ou des ventes de plusieurs cultures (oignon, tomate, etc.), touchez **Total**, puis une culture.

Résultat attendu : la liste et le total du haut suivent le filtre. **Total** remontre tout.

## Point 2. Parcours terrain

Où : Accueil.

Quoi faire, dans l'ordre :

1. **Relever une parcelle** (GPS, ou saisie manuelle longueur x largeur si le GPS est faible)
2. Valider la parcelle
3. Sur l'écran de succès, **Noter une charge** (montant, type, culture)
4. Revenir, ouvrir **Finance**

Résultat attendu : la parcelle est dans **Parcelles**. La charge est dans Finance. Les totaux ont bougé.

Sur Mac, le GPS peut manquer : utilisez la saisie manuelle du relevé.

## Point 3. Ajout de campagne / plusieurs périodes

Où : onglet **Cultures** (plus nommé Campagnes), ou Accueil si aucune période n'est en cours.

Quoi faire : **Nouvelle période**, un nom, des dates, glisser pour créer. Recommencez avec un autre nom.

Résultat attendu : les deux périodes apparaissent. Un nom déjà utilisé est refusé.

Avant, la carte d'accueil ouvrait un ancien formulaire (dates AAAA-MM-JJ). Elle ouvre maintenant l'onglet Cultures.

## Point 4. Libellé

Ce qui a changé à l'écran :

- Barre du bas : **Cultures** au lieu de Campagnes
- Titre de l'onglet : **Planifier mes cultures**
- Accueil : le carrousel s'appelle **Planifier mes cultures**
- L'action principale est **Planifier mes cultures**. **Nouvelle période** reste disponible, en second
- Dans les fiches, formulaires de charges/ventes et planification, le mot visible est **période** plutôt que campagne

La notion de campagne reste dans les données et l'API, parce que les plans, charges et ventes s'y rattachent.

## Point 5. Liste des parcelles

Où : onglet **Parcelles**.

Quoi faire : tirer pour rafraîchir. Vérifier les parcelles déjà enregistrées, puis celles relevées sur ce téléphone.

Résultat attendu : une parcelle relevée ici apparaît dans « Relevées sur ce téléphone », sans doublon dans « Enregistrées au préalable ».

## Point 6. Dates de semis et de récolte

Où : **Cultures** puis **Planifier mes cultures**, ajouter une culture.

Quoi faire : choisir la culture, la parcelle, la surface, le mois et si possible le jour de semis.

Résultat attendu : l'écran explique ce qu'on renseigne. La durée (exemple : oignon 4 mois, tomate 3 mois) et une date de récolte proposée s'affichent.

Saisies en double encore en place (non retirées, pour ne pas casser le parcours technicien) :

- Après un relevé **technicien**, l'écran « Ajouter des cultures » (parts en %)
- Si le producteur touche une parcelle déjà relevée, le même écran de parts s'ouvre encore
- L'ancien écran Planifier mes cultures hors onglet (`/producer-app/plans`) existe encore pour d'anciens liens

Le producteur, après son propre relevé, n'est plus forcé vers l'écran des parts : il peut noter une charge.

## Point 7. Crédit

Où : **Finance**, segment **Crédits**.

Résultat attendu si la coopérative a accordé un crédit : montant accordé, montant remboursé, reste à payer, échéances.

Si la liste est vide : message clair. L'app n'invente pas de crédit.

La route existe en production : `GET /me/credits`. Un crédit n'apparaît que si la coopérative l'a créé côté web / API commerciale.

## Point 8. Compte d'exploitation

Où : onglet **Cultures**, bloc **Compte d'exploitation** en haut.

Résultat attendu : charges, recettes, marge, calculés à partir des charges et des ventes déjà saisies. Le filtre **Total** / culture fonctionne comme au point 1.

## Ce qui peut ne pas marcher sans être un bug de ces écrans

- Compte seed local : pas de données API, crédits vides, envoi serveur impossible
- Compte API non validé ou non relié (`NOT_LINKED`)
- Aucune parcelle en base : la liste « Enregistrées au préalable » reste vide tant que rien n'a été relevé ou saisi par la coopérative
- GPS sur Mac : utiliser la saisie manuelle
- Crédit : seulement si la coopérative en a accordé un. Route producteur : `GET /me/credits`
- Cultures déclarées sur une parcelle producteur : pas encore de route `/me/crops` ; elles restent sur le téléphone
- Ancienne page `/producer-app/campaigns` : encore joignable par d'anciens liens ; le parcours normal passe par l'onglet Cultures
