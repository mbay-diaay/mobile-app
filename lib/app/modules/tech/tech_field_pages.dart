/// Outils de terrain du technicien, branchés sur l'API réelle :
/// prix du marché, opérations de culture, dossiers de recensement, suivi
/// agronomique, alertes, périmètre (coopératives et GIE), aide à la
/// planification. Chaque écran a ses états chargement / vide / erreur et se
/// rafraîchit en tirant vers le bas.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_colors.dart';
import '../../core/app_text.dart';
import '../../core/app_theme.dart';
import '../../data/mock_data.dart' show Producer;
import '../../routes/app_routes.dart';
import '../../services/api_client.dart';
import '../../services/dossier_put.dart';
import '../../services/offline.dart';
import '../../services/outbox_service.dart';
import '../../services/producer_repository.dart';
import '../../services/read_cache.dart';
import '../../services/session_service.dart';
import '../../data/local/app_database.dart';
import '../../io/local_fs.dart';
import '../../services/technician_api_service.dart';
import 'package:uuid/uuid.dart';
import '../../widgets/animations.dart';
import '../../widgets/buttons.dart';
import '../../widgets/confirm_sheet.dart';
import '../../widgets/filter_chips.dart';
import '../../widgets/layout.dart';
import '../../widgets/producer_avatar.dart';
import 'complete_record_sheet.dart';

part 'tech_kit.dart';
part 'tech_prices.dart';
part 'tech_operations.dart';
part 'tech_dossiers.dart';
part 'tech_agro.dart';
part 'tech_alerts.dart';
part 'tech_perimeter.dart';
part 'tech_assist.dart';
part 'tech_hub.dart';
