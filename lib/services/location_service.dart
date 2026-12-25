import 'dart:async';

import 'package:flutter/foundation.dart'; // ChangeNotifier, kIsWeb
import 'package:geolocator/geolocator.dart';

import '../utils/app_constants.dart';

/// Every situation the GPS can be in. Screens use this to decide what to
/// show (the map, a "turn on location" banner, a settings button...).
enum LocationStatus {
  /// We haven't asked yet.
  unknown,

  /// Location (GPS) is switched off in the phone's quick settings.
  serviceDisabled,

  /// The user tapped "Don't allow" — we can ask again.
  denied,

  /// The user chose "Don't ask again" — only the app settings can fix it.
  deniedForever,

  /// Permission granted; positions are available.
  granted,
}

/// Wraps the `geolocator` package: permissions, the current position and
/// a live stream of positions (for the map dot and Drive Mode speed).
///
/// Like [IncidentService], there is one shared instance that screens
/// listen to with `ListenableBuilder`.
class LocationService extends ChangeNotifier {
  LocationService._();

  static final LocationService instance = LocationService._();

  LocationStatus _status = LocationStatus.unknown;
  Position? _lastPosition;
  StreamSubscription<Position>? _subscription;

  LocationStatus get status => _status;

  /// Most recent real GPS fix, or null if we never got one.
  Position? get lastPosition => _lastPosition;

  bool get isTracking => _subscription != null;

  /// The last fix, but only if it is recent (see AppConstants.gpsFreshness).
  /// Use this when recording an incident, so a pin is never placed at an
  /// old position.
  Position? get freshPosition {
    final position = _lastPosition;
    if (position == null) return null;
    final age = DateTime.now().difference(position.timestamp);
    return age <= AppConstants.gpsFreshness ? position : null;
  }

  /// Current speed in km/h, or null when GPS has no recent reading.
  /// (geolocator gives m/s; a negative value means "unknown".)
  double? get speedKmh {
    final speed = freshPosition?.speed;
    if (speed == null || speed < 0) return null;
    return speed * 3.6;
  }

  /// Checks that location is on and permission is granted, asking the user
  /// if needed. Returns true only when we can actually read the GPS.
  Future<bool> ensurePermission() async {
    try {
      return await _checkAndRequest();
    } catch (_) {
      // The plugin failed (no GPS hardware, or running in a test).
      _setStatus(LocationStatus.serviceDisabled);
      return false;
    }
  }

  Future<bool> _checkAndRequest() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      _setStatus(LocationStatus.serviceDisabled);
      return false;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission(); // Shows the dialog.
    }

    switch (permission) {
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        _setStatus(LocationStatus.granted);
        return true;
      case LocationPermission.deniedForever:
        _setStatus(LocationStatus.deniedForever);
        return false;
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        _setStatus(LocationStatus.denied);
        return false;
    }
  }

  /// Location settings for the platform we run on.
  ///
  /// - **Phone:** real GPS, so ask for high accuracy.
  /// - **Browser (kIsWeb):** a laptop has no GPS chip; Chrome estimates the
  ///   position from nearby Wi-Fi. "High accuracy" only makes it slower
  ///   there, and the web default `maximumAge = 0` forbids reusing a recent
  ///   position, so every request waited for a brand-new fix. We allow a
  ///   position up to 1 minute old instead.
  LocationSettings _settings({Duration? timeLimit}) {
    if (kIsWeb) {
      return WebSettings(
        accuracy: LocationAccuracy.medium,
        maximumAge: const Duration(minutes: 1),
        timeLimit: timeLimit,
      );
    }
    return LocationSettings(
      accuracy: LocationAccuracy.high,
      // 0 = send every GPS update (about once per second), even when
      // standing still, so the speed shown in Drive Mode stays current.
      distanceFilter: 0,
      timeLimit: timeLimit,
    );
  }

  /// One-off position, e.g. for a traffic report. Returns null (instead of
  /// crashing) if permission is missing or no fix arrives in time.
  Future<Position?> getCurrentPosition() async {
    if (!await ensurePermission()) return null;

    // If the map already got a position recently, use it right away
    // instead of waiting for a new fix.
    final recent = _lastPosition;
    if (recent != null &&
        DateTime.now().difference(recent.timestamp) <
            AppConstants.reusePositionFor) {
      return recent;
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: _settings(timeLimit: const Duration(seconds: 20)),
      );
      _updatePosition(position);
      return position;
    } catch (_) {
      // Timeout or GPS error: fall back to the last fix we already had.
      return _lastPosition;
    }
  }

  /// Starts listening for position updates. Safe to call more than once.
  Future<void> startTracking() async {
    if (isTracking) return;
    if (!await ensurePermission()) return;

    // Ask for one position straight away so the map can show you quickly;
    // a position stream can take longer to deliver its first update.
    if (_lastPosition == null) getCurrentPosition();

    _subscription = Geolocator.getPositionStream(
      locationSettings: _settings(),
    ).listen(
      _updatePosition,
      onError: (_) {
        // Happens e.g. if the user turns GPS off while tracking.
        stopTracking();
        _setStatus(LocationStatus.serviceDisabled);
      },
    );
  }

  void stopTracking() {
    _subscription?.cancel();
    _subscription = null;
  }

  /// Opens the right settings page for the current problem. Phones only:
  /// browsers don't support this (LocationBanner shows help there instead).
  Future<void> openSettings() async {
    if (_status == LocationStatus.serviceDisabled) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  /// Short, user-facing explanation of the current status.
  String get statusMessage => switch (_status) {
        LocationStatus.unknown => 'Checking location…',
        LocationStatus.serviceDisabled => kIsWeb
            ? 'Location is unavailable in this browser.'
            : 'Location is turned off on this device.',
        LocationStatus.denied => 'RoadPulse needs location access to place incidents on the map.',
        LocationStatus.deniedForever => kIsWeb
            ? 'Location access was blocked in this browser.'
            : 'Location access was blocked. Enable it in app settings.',
        LocationStatus.granted => 'Location active',
      };

  void _updatePosition(Position position) {
    _lastPosition = position;
    notifyListeners();
  }

  void _setStatus(LocationStatus status) {
    if (_status == status) return;
    _status = status;
    notifyListeners();
  }
}
