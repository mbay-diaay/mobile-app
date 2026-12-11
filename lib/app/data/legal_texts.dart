/// Textes légaux affichés dans l'app (Profil › Légal), lisibles hors ligne.
///
/// La politique de confidentialité reprend celle du site
/// (`mbay-diaay/web-angular/src/app/pages/confidentialite.page.ts`), adaptée
/// au téléphone (stockage local au lieu des cookies, connexion par téléphone).
/// Les conditions d'utilisation et les mentions légales sont des textes
/// provisoires : à faire valider par le CRADESC avant publication.
library;

/// Coordonnées du CRADESC (mêmes que `web-angular/src/config/brand.ts`).
abstract final class Cradesc {
  static const acronym = 'CRADESC';
  static const fullName =
      'Centre de Recherche et d\'Action sur les Droits Économiques, Sociaux et Culturels';
  static const address = 'Cité COSEPI, Ngor Almadies, Dakar';
  static const email = 'contact@cradesc.org';
  static const phone = '33 865 05 44';
  static const phoneHref = '+221338650544';
  static const website = 'https://cradesc.org';
}

/// Adresse publique de la politique (sans connexion).
const privacyUrl = 'https://mbaydiaay.com/confidentialite';

/// Une section : titre, paragraphes, puces, tableau facultatif.
class LegalSection {
  const LegalSection(
    this.title, {
    this.paragraphs = const [],
    this.items = const [],
    this.rows = const [],
    this.contact = false,
  });

  final String title;
  final List<String> paragraphs;
  final List<String> items;

  /// Lignes « libellé → texte » (tableaux du site, mis en cartes).
  final List<(String, String)> rows;

  /// Affiche les coordonnées du CRADESC sous la section.
  final bool contact;
}

class LegalDoc {
  const LegalDoc({
    required this.title,
    required this.updatedAt,
    required this.lead,
    required this.sections,
    this.draft = false,
    this.onlineUrl,
  });

  final String title;
  final String updatedAt;
  final String lead;
  final List<LegalSection> sections;

  /// Texte provisoire (non encore validé par le CRADESC).
  final bool draft;
  final String? onlineUrl;
}

const privacyPolicy = LegalDoc(
  title: 'Politique de confidentialité',
  updatedAt: '2 décembre 2026',
  onlineUrl: privacyUrl,
  lead:
      'Mbay Diaay aide le CRADESC et les coopératives (SCOOP) de la zone des Niayes à gérer leurs membres, leurs producteurs et leur activité. Cette page explique, simplement, quelles informations sont gardées, pourquoi, qui peut les voir, et comment vous gardez la main dessus.',
  sections: [
    LegalSection(
      'Qui est responsable de vos données ?',
      paragraphs: [
        'Le CRADESC (Centre de Recherche et d\'Action sur les Droits Économiques, Sociaux et Culturels) est le responsable du traitement : c\'est lui qui décide pourquoi et comment les données de la plateforme sont utilisées.',
        'Seules les personnes habilitées par le CRADESC peuvent administrer la plateforme et accéder aux données, et uniquement pour les besoins décrits ici.',
        'Ces traitements relèvent de la loi sénégalaise n° 2008-12 du 25 janvier 2008 sur la protection des données à caractère personnel, sous le contrôle de la Commission de Protection des Données Personnelles (CDP).',
      ],
    ),
    LegalSection(
      'Quelles informations sont gardées ?',
      paragraphs: [
        'La plateforme ne garde que ce qui sert à gérer les coopératives et à accompagner les producteurs.',
      ],
      rows: [
        (
          'Les personnes qui utilisent l\'application',
          'Nom, téléphone, sexe, âge, rôle, coopérative ; appareil utilisé (identifiant d\'installation, modèle, version) ; actions effectuées (journal).'
        ),
        (
          'Les producteurs et les membres',
          'Nom, sexe, âge, village, téléphone, numéro de CNI, adhésion, GIE, photo, situation de handicap.'
        ),
        (
          'Les parcelles',
          'Contour et position GPS, surface, cultures, photos.'
        ),
        (
          'La vie de la coopérative',
          'Cotisations, réunions, documents, et selon les modules : intrants, crédits, ventes, charges, plans de culture.'
        ),
        (
          'Fonctionnement',
          'Adresse IP, informations techniques de connexion, traces de sécurité.'
        ),
      ],
    ),
    LegalSection(
      'Informations sensibles',
      items: [
        'Le numéro de CNI n\'est affiché en clair qu\'aux personnes qui en ont le droit, et chaque consultation est enregistrée.',
        'La situation de handicap sert uniquement à des statistiques et à un accompagnement adapté.',
        'La position des parcelles n\'est visible que des équipes autorisées de la coopérative.',
        'Les photos sont stockées sur nos serveurs, jamais publiées.',
      ],
    ),
    LegalSection(
      'À quoi servent ces informations ?',
      items: [
        'Tenir à jour les producteurs, membres et coopératives, et vérifier la qualité des données.',
        'Suivre l\'activité des coopératives et des campagnes agricoles.',
        'Produire des statistiques pour le CRADESC et les coopératives.',
        'Cartographier les parcelles pour mieux accompagner les producteurs.',
        'Assurer la sécurité et savoir qui a fait quoi.',
      ],
      paragraphs: [
        'Ces informations ne servent jamais à la publicité et ne sont vendues à personne.',
      ],
    ),
    LegalSection(
      'Qui peut voir vos informations ?',
      items: [
        'Chacun ne voit que ce que son rôle autorise : un technicien voit les coopératives dont il s\'occupe, un producteur ne voit que ses propres données.',
        'Les actions sensibles (consultation d\'une CNI, modification, fusion, export) sont enregistrées.',
        'La maintenance n\'accède aux données que pour dépanner, avec l\'autorisation du CRADESC.',
        'Rien n\'est communiqué à d\'autres organisations sans base légale ou sans accord du CRADESC.',
      ],
    ),
    LegalSection(
      'Services extérieurs',
      paragraphs: [
        'Les données sont hébergées en France ; seules les informations nécessaires sont transmises aux autres services.',
      ],
      rows: [
        (
          'Hostinger (France)',
          'Hébergement du serveur, de la base de données, des photos et des sauvegardes.'
        ),
        (
          'OpenStreetMap',
          'Fond de carte : il reçoit les zones affichées et votre adresse IP, jamais les contours des parcelles.'
        ),
        ('Resend', 'Envoi des e-mails : adresse du destinataire et message.'),
      ],
    ),
    LegalSection(
      'Combien de temps ?',
      rows: [
        (
          'Producteurs et membres',
          'Pendant leur participation, puis 5 ans. Ensuite suppression ou anonymisation.'
        ),
        (
          'Parcelles, cultures, photos',
          'Même durée que la fiche du producteur.'
        ),
        (
          'Comptes',
          'Tant que le compte est actif ; un compte désactivé est supprimé après 12 mois.'
        ),
        (
          'Cotisations, ventes, crédits, charges',
          '10 ans, pour la comptabilité et les contrôles.'
        ),
        ('Journal et traces de sécurité', '3 ans.'),
        ('Sauvegardes', '30 jours.'),
        (
          'Session de l\'application',
          '1 heure, renouvelée pendant 7 jours au plus.'
        ),
      ],
    ),
    LegalSection(
      'Sur votre téléphone',
      paragraphs: [
        'L\'application ne contient aucune publicité ni outil de mesure d\'audience. Elle garde seulement :',
      ],
      items: [
        'Vos jetons de connexion, dans le coffre sécurisé du téléphone (Trousseau iOS, Keystore Android).',
        'Votre code PIN (technicien), qui n\'est jamais envoyé au serveur.',
        'Votre profil et votre date de naissance, chiffrés.',
        'L\'annuaire des producteurs et le travail hors ligne, en attendant l\'envoi.',
        'La langue choisie.',
      ],
    ),
    LegalSection(
      'Comment sont-elles protégées ?',
      items: [
        'Connexion par téléphone et code personnel à 5 chiffres, verrouillée après plusieurs échecs.',
        'Échanges chiffrés (HTTPS) entre l\'application et le serveur.',
        'Droits par rôle et par coopérative ; actions sensibles enregistrées.',
        'Sauvegardes régulières de la base de données.',
      ],
      paragraphs: [
        'Si une atteinte à vos données survenait, le CRADESC en serait informé immédiatement, et la CDP et les personnes concernées dans les 72 heures lorsque la loi le prévoit.',
      ],
    ),
    LegalSection(
      'Vos droits',
      paragraphs: ['Vous pouvez demander :'],
      items: [
        'à savoir quelles informations sont gardées sur vous et en recevoir une copie ;',
        'à faire corriger une information inexacte ;',
        'à faire supprimer vos informations, lorsque la loi le permet ;',
        'à vous opposer à leur utilisation pour un motif légitime.',
      ],
    ),
    LegalSection(
      'Comment exercer vos droits',
      paragraphs: [
        'Écrivez au CRADESC en indiquant votre nom, votre coopérative et votre demande. Une pièce d\'identité peut vous être demandée. Réponse sous un mois au plus ; la demande est gratuite.',
        'Vous pouvez aussi saisir la Commission de Protection des Données Personnelles (CDP) du Sénégal.',
      ],
      contact: true,
    ),
  ],
);

const termsOfUse = LegalDoc(
  title: 'Conditions d\'utilisation',
  updatedAt: '11 décembre 2026',
  draft: true,
  lead:
      'En utilisant l\'application Mbay Diaay, vous acceptez les règles ci-dessous. Elles servent à protéger les producteurs, les coopératives et la qualité des informations.',
  sections: [
    LegalSection(
      'L\'application',
      paragraphs: [
        'Mbay Diaay est un outil gratuit mis à disposition par le CRADESC pour les techniciens et les producteurs des coopératives de la zone des Niayes. Il sert à recenser les producteurs, relever les parcelles, suivre les cultures et l\'activité de la coopérative.',
      ],
    ),
    LegalSection(
      'Votre compte',
      items: [
        'Votre compte est personnel : ne partagez ni votre code de connexion ni votre code PIN.',
        'Votre inscription est validée par votre coopérative avant la première connexion.',
        'Prévenez votre coopérative ou le CRADESC si vous pensez que quelqu\'un utilise votre compte.',
        'La coopérative ou le CRADESC peut suspendre un compte en cas d\'usage contraire à ces règles.',
      ],
    ),
    LegalSection(
      'Ce que vous vous engagez à faire',
      items: [
        'Saisir des informations exactes, pour vous-même ou pour les producteurs que vous accompagnez.',
        'Recueillir l\'accord des producteurs avant de les recenser, de les photographier ou de relever leurs parcelles.',
        'Ne consulter que les informations nécessaires à votre mission.',
        'Ne pas copier, exporter ni diffuser les données en dehors de la plateforme.',
      ],
    ),
    LegalSection(
      'Les informations saisies',
      paragraphs: [
        'Les informations saisies restent la propriété des producteurs et des coopératives. Le CRADESC les utilise uniquement comme décrit dans la politique de confidentialité.',
        'Les modifications importantes d\'une fiche producteur passent par une demande de correction validée par la coopérative.',
      ],
    ),
    LegalSection(
      'Disponibilité',
      paragraphs: [
        'L\'application fonctionne aussi hors connexion ; le travail est envoyé dès que le réseau revient. Le CRADESC fait de son mieux pour que le service soit disponible, mais des interruptions (maintenance, réseau) restent possibles.',
        'Les surfaces mesurées par GPS sont des estimations : leur précision dépend du téléphone et du signal.',
      ],
    ),
    LegalSection(
      'Fin d\'utilisation',
      paragraphs: [
        'Vous pouvez demander la suppression de votre compte à tout moment depuis Profil › Légal. Certaines informations (cotisations, ventes, crédits) sont conservées le temps prévu par la loi.',
        'Ces conditions peuvent évoluer ; la date en haut de page indique la version en vigueur.',
      ],
      contact: true,
    ),
  ],
);

const legalNotice = LegalDoc(
  title: 'Mentions légales',
  updatedAt: '11 décembre 2026',
  draft: true,
  lead: 'Informations sur l\'éditeur et l\'hébergeur de l\'application.',
  sections: [
    LegalSection(
      'Éditeur',
      rows: [
        ('Organisation', '${Cradesc.acronym} — ${Cradesc.fullName}'),
        ('Adresse', Cradesc.address),
        ('Site', 'www.cradesc.org'),
      ],
      contact: true,
    ),
    LegalSection(
      'Hébergement',
      rows: [
        (
          'Hostinger',
          'Serveur privé virtuel (VPS) situé en France, qui héberge l\'API, la base de données, les photos et les sauvegardes.'
        ),
      ],
    ),
    LegalSection(
      'Propriété',
      paragraphs: [
        'Le nom Mbay Diaay, son logo et l\'application sont la propriété de leurs titulaires. Toute reproduction sans autorisation est interdite.',
        'Le fond de carte est fourni par OpenStreetMap (© contributeurs OpenStreetMap).',
      ],
    ),
    LegalSection(
      'Données personnelles',
      paragraphs: [
        'Le CRADESC est responsable du traitement, dans le cadre de la loi sénégalaise n° 2008-12 du 25 janvier 2008. Le détail est dans la politique de confidentialité.',
      ],
    ),
  ],
);
