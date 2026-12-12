import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../core/app_colors.dart';
import '../core/app_text.dart';
import '../data/mock_data.dart';
import '../services/api_client.dart';
import '../services/api_config.dart';
import '../services/session_service.dart';
import '../services/tenant_service.dart';

/// Photo du producteur si elle existe, à défaut ses initiales sur sa teinte.
class ProducerAvatar extends StatelessWidget {
  const ProducerAvatar(this.producer,
      {super.key, this.size = 48, this.radius = 16});
  final Producer producer;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final initials = Center(
      child: Text(producer.initials,
          style: jakarta(size * .31,
              weight: FontWeight.w800, color: AppColors.forest)),
    );
    final url = producer.photoUrl;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
          color: producer.tint, borderRadius: BorderRadius.circular(radius)),
      child: url == null || url.isEmpty
          ? initials
          : Image.network(ApiConfig.absolute(url),
              fit: BoxFit.cover,
              // Image réduite à la taille affichée : la liste reste légère.
              cacheWidth:
                  (size * MediaQuery.devicePixelRatioOf(context)).round(),
              errorBuilder: (_, __, ___) => initials),
    );
  }
}

/// Coopérative du producteur : celle de sa fiche, à défaut la coopérative active.
String producerCooperative(Producer producer) {
  if (producer.scoop != null) return producer.scoop!;
  final tenantId =
      Get.isRegistered<ApiClient>() ? Get.find<ApiClient>().tenantId : null;
  final tenant = Get.isRegistered<TenantService>()
      ? Get.find<TenantService>()
          .tenants
          .firstWhereOrNull((t) => t.id == tenantId)
      : null;
  return tenant?.name ??
      (Get.isRegistered<SessionService>()
          ? Get.find<SessionService>().scoop
          : '');
}
