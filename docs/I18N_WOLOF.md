# i18n FR / Wolof — état (déc. 2026)

Référence courte pour l’équipe : ce qui a été corrigé sur la bascule de langue et les textes utilisateur.  
Infra de base : `lib/app/i18n/` + `LocaleService` + Profil › Langue. Voir aussi `docs/AUDIT_ECRANS.md`.

## Règle

- **FR** = source (`messages_fr.dart`).
- **WO** = brouillons affichables (`messages_wo.dart` / `brouillonsWo`) ; **pas** de traduction « officielle » sans relecture locuteur.
- Recette C11 (déc. 2026) : les clés encore en français ont reçu un brouillon wolof. **Un locuteur wolof doit relire** ces textes avant toute mise en production.
- Clé manquante → retombe sur le FR (pas de pseudo `[~~~]`).
- Labels métier (cultures, catégories finance, mois…) : `lib/app/i18n/domain_labels.dart`.
- Couverture : `test/i18n_wo_coverage_test.dart` (clés FR présentes en WO).

## Correctifs récents (chaîne `e8a2dcd` → `f509325`)

| Sujet | Ce qui a changé | Commits |
|---|---|---|
| **Placeholders logo** | En attendant le logo officiel, SVG / monogrammes remplacés par des blocs « Logo » stables (`BrandLogo`) | `e8a2dcd` |
| **Tirets typographiques** | Em dashes (cadratin) retirés des libellés, toasts, empty states et i18n → points / virgules. Les sentinelles « valeur manquante » (tiret seul) restent | `83001e9` |
| **Shell technicien + bascule** | Accueil / Producteurs / Todo / Carte / Profil / Sync branchés `.tr` ; bascule FR↔WO force un rebuild ; plus de faux sous-titre « Wolof · à traduire » | `101ecc6` |
| **Shell producteur + Profil** | Nav Accueil / Finance / Parcelles / Campagnes / Profil + `ProfileTab` en `.tr` (plus de FR hardcodé quand `LocaleService` est en WO) | `c5c7f85` |
| **Trous Accueil / Finance / dates / catégories** | Chrome Accueil–Campagnes : dates localisées, catégories/cultures mappées, stats sans mélange FR, séparateurs « · » retirés, footer serveur traduit. Contenu seed libre (ex. « Transport marché ») reste brut hors mention « (seed) » | `f509325` |

## Périmètre couvert aujourd’hui

**Technicien** : chrome shell (5 onglets + Sync + Profil langue).  
**Producteur** : nav shell + Accueil / Finance / Parcelles / Campagnes (chrome + labels métier via `domain_labels`).

Auth tech/producteur, survey GPS, commerce rapide, corrections : encore partiellement hardcodés FR — à brancher écran par écran (checklist `AUDIT_ECRANS.md`).

## Fichiers clés

| Fichier | Rôle |
|---|---|
| `lib/app/i18n/messages_fr.dart` | Clés FR |
| `lib/app/i18n/messages_wo.dart` | WO brouillon + `reviewedWo` |
| `lib/app/i18n/domain_labels.dart` | Libellés métier (cultures, catégories, dates) |
| `lib/app/i18n/app_translations.dart` | GetX `Translations` |
| `lib/app/services/locale_service.dart` | Persistance + bascule + rebuild |
| `lib/app/widgets/brand_logo.dart` | Placeholder logo (remplacer quand assets officiels transmis) |
| `test/i18n_wo_coverage_test.dart` | Garde-fou couverture FR→WO |

## Rappel logo

Les assets `assets/brand/` peuvent encore exister sur disque ; l’UI affiche volontairement le **placeholder** jusqu’à transmission / validation du symbole officiel. Remplacer en restaurant `BrandLogo` sur les vrais SVG une fois livrés.
