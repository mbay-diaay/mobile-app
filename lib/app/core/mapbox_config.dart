/// Configuration Mapbox — **token fourni hors git** (Aldrich / CI).
///
/// ```bash
/// flutter run --dart-define=MAPBOX_TOKEN=pk.eyJ...
/// flutter run --dart-define=MAPBOX_STYLE=mapbox/satellite-streets-v12
/// ```
///
/// Sans token : la carte mobile reste en mode GPS + plots session
/// (voir `docs/STORE_ET_ALDRICH.md` §4).
abstract final class MapboxConfig {
  static const token = String.fromEnvironment('MAPBOX_TOKEN');
  static const styleId = String.fromEnvironment(
    'MAPBOX_STYLE',
    defaultValue: 'mapbox/satellite-streets-v12',
  );

  static bool get enabled => token.isNotEmpty;

  /// URL tuiles raster Mapbox (utilisable avec un client tuiles).
  static String? rasterTileUrlTemplate() {
    if (!enabled) return null;
    return 'https://api.mapbox.com/styles/v1/$styleId/tiles/256/{z}/{x}/{y}@2x'
        '?access_token=$token';
  }
}
