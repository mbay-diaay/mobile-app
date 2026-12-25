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

Résultat attendu : la parcelle est dans **Parcelles**. Sur l'écran de succès, **Planifier la culture** est proposé, et **Noter une charge** relie la charge à cette parcelle. La charge est dans Finance. Les totaux ont bougé. L'envoi serveur de la charge n'utilise que l'identifiant de parcelle (`plotId`). Tant que la parcelle n'a pas encore cet identifiant, la charge reste en file. Si le serveur refuse la charge, elle sort des totaux et un nouvel essai ne la compte pas deux fois.

Si **Planifier la culture** est lancé depuis un formulaire de plan déjà ouvert, on revient à ce formulaire : les lignes déjà saisies restent, et la nouvelle parcelle est choisie. Un second formulaire ne s'ouvre pas.

Deux relevés, même après avoir quitté puis rouvert l'app, donnent deux parcelles distinctes. Une nouvelle parcelle n'écrase pas la précédente.

Sur Mac, le GPS peut manquer : utilisez la saisie manuelle du relevé.

## Point 3. Ajout de campagne / plusieurs périodes

Où : onglet **Cultures** (plus nommé Campagnes), ou Accueil si aucune période n'est en cours.

Quoi faire : **Nouvelle période**, un nom, des dates, glisser pour créer. Recommencez avec un autre nom.

Résultat attendu : les deux périodes apparaissent. Un nom déjà utilisé, ou un nom refusé par le serveur, retire la période de l'écran. Si un plan avait été créé hors ligne pour cette période, le plan reste sur le téléphone, n'est pas marqué envoyé, et l'app propose de le rattacher à une autre période ou de choisir un autre nom. Après un rafraîchissement, le plan est toujours là.

Si vous créez une période sans la démarrer, elle s'affiche **planifiée** (à venir), pas **en cours**.

Si le démarrage échoue, l'app n'annonce pas « créée et démarrée ». La période reste à venir, et le démarrage est réessayé.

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

Résultat attendu : une parcelle relevée ici apparaît dans « Relevées sur ce téléphone ». Les parcelles de la coopérative restent dans « Enregistrées au préalable ». Tirer pour rafraîchir ne doit pas vider cette liste, ni relancer le chargement en boucle si personne ne touche l'écran.

## Point 6. Dates de semis et de récolte

Où : **Cultures** puis **Planifier mes cultures**, ajouter une culture.

Quoi faire : choisir la culture, la parcelle, la surface, le mois et si possible le jour de semis. Si le relevé part de ce formulaire, validez la parcelle puis **Planifier la culture** : vous devez retrouver le même formulaire.

Résultat attendu : l'écran explique ce qu'on renseigne. La durée (exemple : oignon 4 mois, tomate 3 mois) et une date de récolte proposée s'affichent. Si la durée de la culture est inconnue, aucune date de récolte n'est proposée. Les kilos prévus restent visibles dans le plan.

Saisies en double encore en place (non retirées, pour ne pas casser le parcours technicien) :

- Après un relevé **technicien**, l'écran « Ajouter des cultures » (parts en %)
- Si le producteur touche une parcelle déjà relevée, le même écran de parts s'ouvre encore
- L'ancien écran Planifier mes cultures hors onglet (`/producer-app/plans`) existe encore pour d'anciens liens

Le producteur, après son propre relevé, n'est plus forcé vers l'écran des parts : il peut noter une charge.

## Point 7. Crédit

Où : **Finance**, segment **Crédits**.

Résultat attendu si la coopérative a accordé un crédit : montant accordé, montant remboursé, reste à payer, échéances. Les intérêts s'affichent s'ils sont fournis par `GET /me/credits` (montant d'intérêts ou total dû). Si le serveur ne donne que le taux, l'app affiche des intérêts **estimés**, clairement présentés comme une estimation. Sinon l'écran indique que le serveur ne les fournit pas, sans inventer de montant.

Si la liste est vide : message clair. L'app n'invente pas de crédit.

La route existe en production : `GET /me/credits`. Un crédit n'apparaît que si la coopérative l'a créé côté web / API commerciale.

## Point 8. Compte d'exploitation

Où : onglet **Cultures**, bloc **Compte d'exploitation** en haut.

Résultat attendu : charges, recettes, marge, calculés à partir des charges et des ventes déjà saisies. Le filtre **Total** / culture fonctionne comme au point 1. L'écran précise que les recettes comptent les ventes saisies, hors refusées, selon le filtre culture, pour toutes les périodes.

## Ce qui peut ne pas marcher sans être un bug de ces écrans

- Compte seed local : pas de données API, crédits vides, envoi serveur impossible
- Compte API non validé ou non relié (`NOT_LINKED`)
- Aucune parcelle en base : la liste « Enregistrées au préalable » reste vide tant que rien n'a été relevé ou saisi par la coopérative
- GPS sur Mac : utiliser la saisie manuelle
- Crédit : seulement si la coopérative en a accordé un. Route producteur : `GET /me/credits`. Les intérêts dépendent de ce que cette route (ou le détail du crédit) renvoie vraiment.
- Cultures déclarées sur une parcelle producteur : pas encore de route `/me/crops` ; elles restent sur le téléphone
- Ancienne page `/producer-app/campaigns` : encore joignable par d'anciens liens ; le parcours normal passe par l'onglet Cultures
