import 'package:flutter/material.dart';

import '../core/app_colors.dart';

/// Repère des dates relatives (« il y a 2 h ») quand la fiche n'a pas de date.
final _launchedAt = DateTime.now();

class Producer {
  const Producer({
    required this.initials,
    required this.name,
    required this.village,
    required this.age,
    required this.tint,
    this.code = 'PR-00000',
    this.phone = '+221 76 777 10 66',
    this.sex = 'Femme',
    this.org = 'GIE Bokk Jom Mboro',
    this.isNew = false,
    this.registeredAgo = Duration.zero,
    this.createdAt,
    this.archived = false,
    this.remoteId,
    this.dossierId,
    this.status,
    this.scoop,
    this.updatedAt,
    this.missing = const [],
    this.photoUrl,
  });

  final String initials;
  final String name;
  final String village;
  final int age;
  final Color tint;
  final String code;
  final String phone;
  final String sex;
  final String org;

  /// Fiche créée pendant la session (pas encore envoyée).
  final bool isNew;

  /// Fiches de test : ancienneté de l'enregistrement par rapport au lancement de l'app.
  final Duration registeredAgo;

  /// Fiches créées pendant la session : date réelle de création.
  final DateTime? createdAt;

  /// Fiche archivée : masquée des listes, restaurable.
  final bool archived;

  /// Identifiant côté API (null tant que la fiche n'a pas été envoyée).
  final String? remoteId;

  /// Dossier d'origine, seulement si le serveur l'indique sur la fiche.
  final String? dossierId;

  /// Statut (« recensé », « membre »…), SCOOP de rattachement et date de
  /// dernière modification (renseignés quand la fiche vient de l'API).
  final String? status;
  final String? scoop;
  final DateTime? updatedAt;

  /// Informations du dossier non renseignées (« CNI », « téléphone »…).
  final List<String> missing;

  /// Photo du producteur (envoyée sur la plateforme, à défaut portrait Kobo).
  final String? photoUrl;

  Producer copyWith({
    String? initials,
    String? name,
    String? village,
    int? age,
    String? phone,
    String? sex,
    String? org,
    bool? archived,
    String? code,
    bool? isNew,
    String? remoteId,
    String? dossierId,
    DateTime? createdAt,
    String? status,
    String? scoop,
    DateTime? updatedAt,
    List<String>? missing,
    String? photoUrl,
  }) =>
      Producer(
        initials: initials ??
            (name == null || name == this.name || this.initials == 'MOI'
                ? this.initials
                : initialsOf(name, fallback: this.initials)),
        name: name ?? this.name,
        village: village ?? this.village,
        age: age ?? this.age,
        tint: tint,
        code: code ?? this.code,
        phone: phone ?? this.phone,
        sex: sex ?? this.sex,
        org: org ?? this.org,
        isNew: isNew ?? this.isNew,
        registeredAgo: registeredAgo,
        createdAt: createdAt ?? this.createdAt,
        archived: archived ?? this.archived,
        remoteId: remoteId ?? this.remoteId,
        dossierId: dossierId ?? this.dossierId,
        status: status ?? this.status,
        scoop: scoop ?? this.scoop,
        updatedAt: updatedAt ?? this.updatedAt,
        missing: missing ?? this.missing,
        photoUrl: photoUrl ?? this.photoUrl,
      );

  /// Initiales d'un nom complet : premier et dernier mot (« Modou Fall » → MF).
  static String initialsOf(String name, {String fallback = '?'}) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (parts.isEmpty) return fallback;
    final first = parts.first[0];
    return (parts.length == 1 ? first : '$first${parts.last[0]}').toUpperCase();
  }

  /// Date d'enregistrement de la fiche.
  DateTime get registeredAt =>
      createdAt ?? _launchedAt.subtract(registeredAgo);

  String get subtitle => age > 0 ? '$village · $age ans' : village;
}

class TodoItem {
  const TodoItem(this.icon, this.bg, this.ink, this.title, this.subtitle,
      {this.isPlot = false, this.producer, this.plot});
  final IconData icon;
  final Color bg;
  final Color ink;
  final String title;
  final String subtitle;
  final bool isPlot;

  /// Fiche à ouvrir pour compléter.
  final Producer? producer;

  /// Parcelle sans culture : la tâche ouvre directement ses cultures.
  final Plot? plot;

  /// Clé de regroupement : la personne, ou la tâche seule (sans fiche).
  String get groupKey => producer?.code ?? '$title·$subtitle';
}

class SyncIssue {
  const SyncIssue(this.icon, this.title, this.owner, this.detail,
      {this.field = 'Téléphone', this.value = '+221 77 123 456'});
  final IconData icon;
  final String title;
  final String owner;
  final String detail;
  final String field;
  final String value;
}

class PendingItem {
  const PendingItem(
    this.icon,
    this.label, {
    this.mutationId,
    this.unsure = false,
    this.photoIssue = false,
    this.dossierConfirm = false,
    this.clientCode,
    this.refusedEdit = false,
    this.fixTarget,
  });
  final IconData icon;
  final String label;
  final String? mutationId;
  final bool unsure;
  final bool photoIssue;
  final bool dossierConfirm;
  final String? clientCode;

  /// Saisie refusée par le serveur : « Corriger » ou « Abandonner ».
  final bool refusedEdit;

  /// Écran où corriger la saisie refusée (`producer:<code>`, `prices`, …).
  final String? fixTarget;
}

class Plot {
  const Plot(this.code, this.area, this.crops, this.status, this.statusBg,
      this.statusInk,
      {this.remoteId,
      this.clientId,
      this.areaHa = 0,
      this.lat,
      this.lng,
      this.label,
      this.origin = 'local'});
  final String code;
  final String area;
  final String crops;
  final String status;
  final Color statusBg;
  final Color statusInk;

  /// Identifiant côté API (null tant que la parcelle n'est pas envoyée).
  final String? remoteId;

  /// Identifiant local Drift (défaut = [code]) pour survive kill + reconcile.
  final String? clientId;
  String get localId => clientId ?? code;

  /// Surface en hectares et point central (l'API ne garde pas le contour).
  final double areaHa;
  final double? lat;
  final double? lng;

  /// Nom affiché (celui du serveur) ; à défaut, le code.
  final String? label;
  String get title => label ?? code;

  /// `local` : relevée ici. `server` : déjà enregistrée à la coopérative.
  final String origin;
  bool get surveyedHere => origin != 'server';

  Plot withRemoteId(String id) =>
      Plot(code, area, crops, status, statusBg, statusInk,
          remoteId: id,
          clientId: clientId,
          areaHa: areaHa,
          lat: lat,
          lng: lng,
          label: label,
          origin: origin);

  Plot copyWith({
    String? area,
    String? crops,
    String? status,
    Color? statusBg,
    Color? statusInk,
    String? remoteId,
    String? clientId,
    double? areaHa,
    double? lat,
    double? lng,
    String? label,
    String? origin,
  }) =>
      Plot(
        code,
        area ?? this.area,
        crops ?? this.crops,
        status ?? this.status,
        statusBg ?? this.statusBg,
        statusInk ?? this.statusInk,
        remoteId: remoteId ?? this.remoteId,
        clientId: clientId ?? this.clientId,
        areaHa: areaHa ?? this.areaHa,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        label: label ?? this.label,
        origin: origin ?? this.origin,
      );
}

class Crop {
  Crop(this.short, this.name, this.variety, this.tint, this.ink, this.bar,
      this.share,
      {this.quantity = 0, this.unit = 'kg'});
  String short;
  String name;
  String variety;
  Color tint;
  Color ink;
  Color bar;

  /// Part de la parcelle, en %.
  int share;

  /// Quantité estimée / récoltée (0 = non renseignée).
  double quantity;

  /// Unité de la quantité (kg, sac, botte, L…).
  String unit;

  /// Identifiant côté API (null tant que la culture n'est pas envoyée).
  String? remoteId;

  /// Année de la saison déclarée (ne suit pas le 1er janvier).
  int? seasonYear;

  Crop copy() => Crop(short, name, variety, tint, ink, bar, share,
      quantity: quantity, unit: unit)
    ..remoteId = remoteId
    ..seasonYear = seasonYear;

  static const quantityUnits = ['kg', 'sac', 'botte', 'caisse', 'L', 't'];
}

/// Teintes des pastilles producteurs (avatar), attribuées en rotation.
abstract final class ProducerTints {
  static const all = [
    AppColors.lime,
    AppColors.amberSoft,
    AppColors.blueSoft,
    AppColors.purpleSoft
  ];

  static Color of(int i) => all[i.abs() % all.length];
}
