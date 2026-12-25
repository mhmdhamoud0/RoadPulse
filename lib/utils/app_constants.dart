import 'package:flutter/foundation.dart' show kIsWeb;

/// Tunable values in one place. Changing a number here changes the
/// behaviour everywhere, which makes it easy to adjust after road testing.
class AppConstants {
  AppConstants._();

  static const appName = 'RoadPulse';

  // ---- Map ----

  /// Where the map opens before we have a GPS fix (Beirut).
  static const defaultMapLatitude = 33.8938;
  static const defaultMapLongitude = 35.5018;
  static const defaultMapZoom = 13.0;
  static const userMapZoom = 16.0;

  /// Zoom limits: 5 ≈ whole country, 19 = most detailed OpenStreetMap level.
  static const minMapZoom = 5.0;
  static const maxMapZoom = 19.0;

  /// OpenStreetMap's tile policy requires an identifying app id.
  /// Must match `applicationId` in android/app/build.gradle.kts.
  static const mapUserAgent = 'com.mhmdhamoud0.roadpulse';

  /// MapTiler key for the satellite map. It is NOT written in the code:
  /// `String.fromEnvironment` reads it at build time from
  ///   flutter run --dart-define-from-file=keys.json
  /// (keys.json is git-ignored). Without it, the value is '' and the
  /// Satellite option is simply hidden.
  /// `.trim()` removes stray spaces picked up when copy-pasting the key.
  static final mapTilerKey =
      const String.fromEnvironment('MAPTILER_KEY').trim();

  static bool get hasSatellite => mapTilerKey.isNotEmpty;

  // ---- GPS ----

  /// A GPS position older than this is treated as "no current position"
  /// (e.g. signal lost in a tunnel), so we never show a stale speed or pin.
  /// Phones send a GPS update every second, so 5 s is plenty. Browsers on a
  /// laptop only send a new position when it changes, which is rare when
  /// the laptop sits on a desk, so allow 2 minutes there.
  static const gpsFreshness =
      kIsWeb ? Duration(minutes: 2) : Duration(seconds: 5);

  /// A report can reuse a position the map received this recently instead
  /// of waiting for a brand-new fix.
  static const reusePositionFor = Duration(seconds: 30);

  // ---- Bump detection (used by sensor_service.dart) ----

  /// Up/down jolt (m/s², gravity removed) needed to count as a bump.
  /// For reference, gravity is 9.8 m/s². Normal road vibration on a phone
  /// mount stays around 1–3; a speed bump or pothole at city speed is
  /// usually 5–10+. Raise this if you get false detections.
  static const bumpThreshold = 6.0;

  /// How slowly the gravity estimate adapts (0–1). Closer to 1 = slower,
  /// so a short bump barely changes our idea of where "down" is.
  static const gravityFilter = 0.95;

  /// After a detection, ignore new spikes for this long so one bump
  /// is not recorded several times.
  static const detectionCooldown = Duration(seconds: 2);

  /// Ignore spikes below this speed (km/h) so shaking the phone while
  /// parked does not create incidents.
  static const minDetectionSpeedKmh = 10.0;

  // ---- Alerts ----

  /// Incidents within this distance of the user are shown as "nearby".
  static const alertRadiusMeters = 2000.0;

  // ---- Database ----

  /// How often to look for new reports nearby. The server allows at most 10
  /// requests per minute (see supabase/migrations).
  static const syncInterval = Duration(seconds: 45);

  /// Bumps or potholes closer together than this are shown as one pin. The
  /// server uses the same value for other drivers' reports.
  static const mergeRadiusMeters = 15.0;
}
