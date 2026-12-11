/// Dictionnaire français (source de vérité UI mobile).
const Map<String, String> messagesFr = {
  // Locale
  'locale.fr': 'Français',
  'locale.wo': 'Wolof',
  'locale.switch': 'Langue',
  'locale.wolofSoon': 'Wolof · brouillon (à relire)',
  // Sous-titre sous les titres d’auth : vide en FR (plus de « Wolof · à traduire »).
  'locale.hint': '',

  // Commun
  'common.back': 'Retour',
  'common.continue': 'Continuer',
  'common.cancel': 'Annuler',
  'common.save': 'Enregistrer',
  'common.swipeSave': 'Glissez pour enregistrer',
  'common.swipeConnect': 'Glissez pour vous connecter',
  'common.swipeCreate': 'Glissez pour créer mon compte',
  'common.busy': 'Patientez…',
  'common.changeRole': 'Changer de rôle',

  // Rôle
  'role.title': 'Mbay Diaay',
  'role.lead': 'Qui êtes-vous ? Une seule application, deux parcours.',
  'role.tech': 'Technicien',
  'role.techSub': 'Enquêtes terrain, producteurs, parcelles, synchronisation.',
  'role.producer': 'Producteur',
  'role.producerSub':
      'Vos parcelles, calendrier cultural, demande de correction.',
  'role.eyebrow': 'Niayes · Sénégal',
  'role.headline': 'Cultivons ensemble\nles Niayes.',
  'role.producerCta': 'Je suis producteur',
  'role.producerHint': 'Parcelles, ventes et crédits',
  'role.techCta': 'Je suis technicien',
  'role.techHint': 'Recensement, cultures et prix',
  'role.supportedBy': 'Projet soutenu par',

  // Nouveau / déjà inscrit
  'intent.title': 'Bienvenue',
  'intent.leadTech':
      'Inscrivez-vous (validation coopérative), ou connectez-vous avec votre code.',
  'intent.leadProd':
      'Créez votre espace producteur, ou reconnectez-vous avec votre téléphone.',
  'intent.first': 'Je suis nouveau',
  'intent.returning': 'J’ai déjà un compte',
  'intent.firstTechSub':
      'Inscription : téléphone, coopérative et code à 5 chiffres.',
  'intent.returningTechSub':
      'Connexion : téléphone et code à 5 chiffres (après validation coop).',
  'intent.firstProdSub':
      'Inscription : téléphone, coopérative et code à 5 chiffres.',
  'intent.returningProdSub': 'Connexion : téléphone et code à 5 chiffres.',
  // Auth technicien
  'auth.tech.first': 'Première connexion',
  'auth.tech.register': 'Inscription',
  'auth.tech.password': 'Connexion',
  'auth.tech.email': 'Compte e-mail (test)',
  'auth.tech.reconnect': 'Reconnexion',
  'auth.tech.seed': 'Accès seed local · Fatou Sarr (PIN 1234)',
  'auth.tech.byPhone': 'Connexion par téléphone',
  'auth.tech.byEmail': 'Compte e-mail (test)',
  'auth.tech.swipeActivate': 'Glissez pour activer',
  'auth.tech.swipeRegister': 'Glissez pour m’inscrire',
  'auth.tech.swipeLogin': 'Glissez pour vous connecter',
  'auth.tech.swipeOtp': 'Glissez pour recevoir le code',
  'auth.tech.hintRegister':
      'Choisissez un code à 5 chiffres. La coopérative valide avant la 1ʳᵉ connexion.',
  'auth.tech.hintLogin':
      'Téléphone + code à 5 chiffres (après validation de votre inscription).',

  // Auth producteur
  'auth.prod.title': 'Espace producteur',
  'auth.prod.lead':
      'Consultez vos parcelles, votre calendrier, et demandez une correction.',
  'auth.prod.preview': 'Aperçu design (sans compte)',
  'auth.prod.seed': 'Accès seed local · Aïssa Diop (77 000 00 00)',
  'auth.prod.phoneOnly': 'Connexion par numéro de téléphone — pas d’e-mail.',
  'auth.prod.login': 'Connexion',
  'auth.prod.register': 'Créer mon compte',
  'auth.prod.phone': 'Téléphone',
  'auth.prod.password': 'Code à 5 chiffres',
  'auth.prod.hintLogin':
      'Téléphone et code à 5 chiffres choisis à l’inscription.',

  // Shell technicien
  'shell.home': 'Accueil',
  'shell.producers': 'Producteurs',
  'shell.map': 'Carte',
  'shell.production': 'Production',
  'shell.todo': 'À compléter',
  'shell.profile': 'Profil',
  // shell.map conservé pour compat ; l’onglet 2 = Production

  // Producteurs (liste)
  'producers.title': 'Producteurs',
  'producers.search': 'Nom, village ou téléphone',
  'producers.count': '@count producteurs · SCOOP @scoop',
  'producers.countPaged': '@shown / @count producteurs · SCOOP @scoop',
  'producers.empty': 'Aucun producteur trouvé',
  'producers.emptyHint': 'Vérifiez l\'orthographe ou créez une fiche.',
  'producers.archived':
      'Fiches archivées · touchez une fiche pour la restaurer',
  'producers.noneArchived': 'Aucune fiche archivée',
  'producers.noneArchivedHint': 'Les fiches archivées apparaissent ici.',
  'producers.fix': '@count à corriger',
  'producers.backList': 'Retour aux fiches',
  'producers.archivedChip': 'Archivées · @count',
  'producers.chipArchived': 'Archivée',
  'producers.chipNew': 'Nouveau',

  // Accueil
  'home.hello': 'Bonjour',
  'home.offline': 'Hors ligne',
  'home.online': 'Réseau',
  'home.fix': 'éléments à corriger',
  'home.fixHint': 'Touchez pour voir et corriger.',
  'home.newProducer': 'Nouveau producteur',
  'home.survey': 'Relever une parcelle',
  'home.todo': 'À faire',
  'home.search': 'Chercher',
  'home.sale': 'Vente',
  'home.charge': 'Charge',
  'home.recent': 'Vus récemment',
  'home.seeAll': 'Tout voir',
  'home.producersList': 'Liste des producteurs',
  'home.todoList': 'Liste des tâches à effectuer',
  'home.quick': 'Saisies rapides',
  'home.autoSend': 'Envoi automatique en cours de route.',
  'home.registered': 'Producteurs enregistrés',
  'home.yesterday': 'Hier',
  'home.statProducers': 'Enregistrement des producteurs',
  'home.statPlots': 'Parcelles relevées',
  'home.statCrops': 'Cultures déclarées',

  // Shell producteur
  'prod.home.hello': 'Bonjour',
  'prod.home.online': 'En ligne',
  'prod.home.space': 'Votre espace',
  'prod.home.spaceSub':
      'Ici : vos parcelles, la campagne en cours, et ce que votre SCOOP attend de vous.',
  'prod.home.correction': 'Demander une correction',
  'prod.home.correctionSub': 'Signaler une erreur sur votre fiche',
  'prod.home.tilePlots': 'Mes parcelles',
  'prod.home.tileFix': 'Correction',
  'prod.home.tileFixSub': 'Signaler',
  'prod.home.tileRevenue': 'Chiffre d’affaires',
  'prod.home.tileRevenueSub': 'Ventes validées',
  'prod.home.tileArea': 'Superficie exploitée',
  'prod.home.tileAreaSub': 'Total en culture',
  'prod.home.cropsTitle': 'Cultures en cours',
  'prod.home.cropsEmpty':
      'Aucune culture en cours pour le moment. Elles apparaîtront après vos plans / le passage du technicien.',
  'prod.home.stats': 'En un coup d’œil',
  'prod.home.statPlots': 'Parcelles',
  'prod.home.statHa': 'Surface (ha)',
  'prod.home.statCrop': 'Culture principale',
  'prod.home.watch': 'À surveiller',
  'prod.home.watchAll': '@n alertes',
  'prod.home.myPlots': 'Mes parcelles',
  'prod.home.seeAll': 'Tout voir',
  'prod.home.next': 'Prochaines étapes',
  'prod.home.nextPlot': 'Voir vos parcelles',
  'prod.home.nextPlotSub': 'Surfaces et cultures déclarées',
  'prod.home.nextCal': 'Calendrier cultural',
  'prod.home.nextCalSub': 'Semis, traitements, récolte',
  'prod.home.nextAlerts': 'Voir les alertes',
  'prod.home.nextAlertsSub': 'Irrigation, récolte, réunions SCOOP',
  'prod.home.ctaFix': 'Glissez pour demander une correction',
  'prod.home.ctaCrops': 'Glissez pour voir les cultures en cours',
  'prod.home.ctaFinances': 'Glissez pour ouvrir mes finances',
  'prod.home.nextFinances': 'Mes finances',
  'prod.home.nextFinancesSub': 'Charges, ventes et CA par culture',
  'prod.home.nextMap': 'Carte des parcelles',
  'prod.home.nextMapSub': 'Points GPS de vos terrains',
  'prod.home.empty':
      'Pas encore de parcelles synchronisées. Après le passage du technicien, elles apparaîtront ici.',
  'prod.home.hint':
      'Les données ci-dessous sont un aperçu. Votre SCOOP les mettra à jour dès que le compte producteur sera branché au serveur.',
  'prod.plots': 'Parcelles',
  'prod.plotsLead': 'Vos terrains recensés avec la coopérative.',
  'prod.plotsLeadCount': '@n parcelle(s) · @ha ha au total',
  'prod.plotsEmpty':
      'Aucune parcelle pour l’instant. Après le passage du technicien, elles apparaîtront ici avec la surface et la culture.',
  'prod.plots.mapCta': 'Voir sur la carte',
  'prod.plot.measured': 'Mesurée',
  'prod.plot.declared': 'Déclarée',
  'prod.plot.openCal': 'Glissez pour le calendrier cultural',
  'prod.calendar': 'Calendrier',
  'prod.calendarLead': 'Repères de la campagne en cours.',
  'prod.calendar.campaign': 'Campagne 2025-2026',
  'prod.calendar.ops': 'Opérations',
  'prod.calendarEmpty':
      'Pas encore d’opérations planifiées. Elles arriveront avec le plan cultural de votre SCOOP.',
  'prod.cal.done': 'Fait',
  'prod.cal.soon': 'À venir',
  'prod.cal.now': 'En cours',
  'prod.alerts': 'Alertes',
  'prod.alertsLead': '@n point(s) à surveiller cette semaine',
  'prod.alertsEmptyLead': 'Rien à surveiller pour le moment',
  'prod.alertsEmpty':
      'Les alertes de votre SCOOP (irrigation, récolte, réunions) apparaîtront ici.',
  'prod.profile': 'Profil',
  'prod.role': 'Rôle · producteur',
  'prod.profile.phone': 'Téléphone',
  'prod.profile.scoop': 'Coopérative',
  'prod.profile.logout': 'Se déconnecter',
  'prod.profile.logoutSub': 'Efface la session et les données locales',
  'prod.profile.help':
      'Pour changer une info sur votre fiche, utilisez « Demander une correction ».',
  'prod.logout': 'Glissez pour vous déconnecter',
  'prod.logoutConfirm': 'Se déconnecter ?',
  'prod.logoutConfirmSub':
      'La session et les données enregistrées sur ce téléphone seront effacées. Vous pourrez vous reconnecter ensuite.',
  'prod.logoutConfirmCta': 'Se déconnecter',

  // PIN
  'pin.choose': 'Choisissez un code PIN',
  'pin.confirm': 'Confirmez le code PIN',
  'pin.current': 'Entrez votre code PIN actuel',
  'pin.wrong': 'Code PIN incorrect',
  'pin.changed': 'Code PIN modifié.',
  'pin.mismatch': 'Les deux codes ne correspondent pas.',

  // Profil
  'profile.language': 'Langue',
  'profile.languageSub': '@current',
  'profile.pin': 'Changer mon code PIN',
  'profile.network': 'Réseau (simulation)',
  'profile.networkOn': 'Connecté · touchez pour couper',
  'profile.networkOff': 'Coupé · touchez pour rétablir',
  'profile.producerPreview': 'Compte seed producteur',
  'profile.producerPreviewSub': 'Aïssa Diop · retour possible',
  'profile.changeRole': 'Changer de rôle',
  'profile.changeRoleSub': 'Technicien ou producteur au démarrage',

  // Offline / sync
  'offline.banner': 'Hors ligne · données locales',
  'offline.network': 'Hors ligne',
  'offline.networkOn': 'Réseau',
  'offline.toastOff': 'Mode hors ligne · aucune requête serveur',
  'offline.toastOn': 'Réseau rétabli',
  'sync.pending': 'En attente d\'envoi',

  // Cultures
  'crops.save': 'Glissez pour enregistrer',
};
