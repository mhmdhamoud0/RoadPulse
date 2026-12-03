import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../models/road_incident.dart';
import '../utils/app_constants.dart';
import 'incident_service.dart';
import 'location_service.dart';

/// Pure detection logic: give it accelerometer samples, it tells you when
/// a bump happened. It knows nothing about sensors, GPS or the UI, which
/// makes it easy to understand and to unit-test with made-up numbers.
///
/// How it works, per sample (x, y, z in m/s²):
/// 1. **Find "down".** The raw reading = gravity + the car's movement.
///    Gravity changes slowly, so a *low-pass filter* (keep 95% of the old
///    estimate, mix in 5% of the new reading) tracks it. This works no
///    matter how the phone is mounted.
/// 2. **Remove gravity.** movement = reading − gravity.
/// 3. **Keep only up/down.** Project the movement onto the gravity
///    direction (a dot product). Bumps and potholes jolt the car up/down;
///    braking and turning are mostly sideways, so they are ignored.
/// 4. **Threshold + cooldown.** A jolt bigger than [threshold] counts as a
///    bump, unless we already detected one within [cooldown].
class BumpDetector {
  BumpDetector({
    this.threshold = AppConstants.bumpThreshold,
    this.cooldown = AppConstants.detectionCooldown,
    this.gravityFilter = AppConstants.gravityFilter,
  });

  final double threshold;
  final Duration cooldown;
  final double gravityFilter;

  // Current gravity estimate (the "down" direction and strength).
  double _gx = 0, _gy = 0, _gz = 0;
  bool _hasGravity = false;
  DateTime? _lastDetection;

  /// Up/down jolt of the most recent sample (signed, m/s²).
  double lastVertical = 0;

  /// Returns the jolt size (m/s²) if this sample is a new bump, else null.
  double? addSample(double x, double y, double z, DateTime time) {
    if (!_hasGravity) {
      // First sample: assume the phone is still, so it's all gravity.
      _gx = x;
      _gy = y;
      _gz = z;
      _hasGravity = true;
      return null;
    }

    // 1. Low-pass filter: slowly follow gravity.
    final f = gravityFilter;
    _gx = f * _gx + (1 - f) * x;
    _gy = f * _gy + (1 - f) * y;
    _gz = f * _gz + (1 - f) * z;

    final gravityStrength = math.sqrt(_gx * _gx + _gy * _gy + _gz * _gz);
    if (gravityStrength < 1) return null; // Phone falling / bad data.

    // 2. Movement without gravity.
    final mx = x - _gx, my = y - _gy, mz = z - _gz;

    // 3. Up/down part = dot product with the unit gravity vector.
    lastVertical = (mx * _gx + my * _gy + mz * _gz) / gravityStrength;

    // 4. Threshold + cooldown.
    final size = lastVertical.abs();
    if (size < threshold) return null;
    final last = _lastDetection;
    if (last != null && time.difference(last) < cooldown) return null;
    _lastDetection = time;
    return size;
  }

  void reset() {
    _hasGravity = false;
    _lastDetection = null;
    lastVertical = 0;
  }
}

enum DriveStatus {
  /// Not driving.
  idle,

  /// A drive is in progress (timer, speed, manual reports). Bump detection
  /// also runs if the device has a motion sensor (see `sensorAvailable`).
  running,
}

/// Runs a "drive": listens to the real accelerometer, feeds [BumpDetector],
/// and records each detected bump with the current GPS position.
class SensorService extends ChangeNotifier {
  SensorService._();

  static final SensorService instance = SensorService._();

  final _detector = BumpDetector();
  StreamSubscription<AccelerometerEvent>? _subscription;
  Timer? _sensorCheck;
  bool _gotSample = false;
  DateTime _lastUiUpdate = DateTime.fromMillisecondsSinceEpoch(0);

  DriveStatus _status = DriveStatus.idle;
  DriveStatus get status => _status;
  bool get isRunning => _status == DriveStatus.running;

  /// False when the device sent no motion data (e.g. Chrome on a laptop).
  /// The drive keeps running; only automatic bump detection is off.
  bool sensorAvailable = true;

  /// When true (default), bumps only count above the minimum speed.
  /// Turning it off lets you demo detection while standing still; the
  /// readings are still 100% real sensor data.
  bool requireMovement = true;

  DateTime? sessionStart;
  int sessionBumps = 0;

  /// Real jolts that were ignored because the car wasn't moving fast enough.
  int ignoredWhileSlow = 0;

  /// Id of the latest incident recorded during this drive.
  String? lastIncidentId;

  /// Size of the current up/down jolt, for the live meter (m/s²).
  double liveShock = 0;

  Future<void> start() async {
    if (isRunning) return;
    _detector.reset();
    sessionStart = DateTime.now();
    sessionBumps = 0;
    ignoredWhileSlow = 0;
    lastIncidentId = null;
    liveShock = 0;
    _gotSample = false;
    sensorAvailable = true;
    _status = DriveStatus.running;
    notifyListeners();

    // Make sure GPS is running for speed and positions.
    LocationService.instance.startTracking();

    try {
      // gameInterval ≈ 50 readings per second: fast enough to catch a
      // short jolt, without wasting battery.
      _subscription = accelerometerEventStream(
        samplingPeriod: SensorInterval.gameInterval,
      ).listen(_onSample, onError: (_) => _markUnavailable());
    } catch (_) {
      _markUnavailable();
      return;
    }

    // If no reading arrives within 3 s, this device has no usable sensor.
    _sensorCheck = Timer(const Duration(seconds: 3), () {
      if (!_gotSample) _markUnavailable();
    });
  }

  void stop() {
    _cancel();
    _status = DriveStatus.idle;
    liveShock = 0;
    notifyListeners();
  }

  void setRequireMovement(bool value) {
    requireMovement = value;
    notifyListeners();
  }

  /// Manual "that was a pothole!" button. Uses the current position.
  void markPothole() {
    final location = LocationService.instance;
    final position = location.freshPosition;
    final incidents = IncidentService.instance;
    final incident = RoadIncident(
      id: incidents.newId(),
      type: IncidentType.pothole,
      timestamp: DateTime.now(),
      source: IncidentSource.manual,
      latitude: position?.latitude,
      longitude: position?.longitude,
      speedKmh: location.speedKmh,
    );
    incidents.add(incident);
    lastIncidentId = incident.id;
    notifyListeners();
  }

  void _onSample(AccelerometerEvent event) {
    _gotSample = true;
    final now = DateTime.now();
    final bump = _detector.addSample(event.x, event.y, event.z, now);
    liveShock = _detector.lastVertical.abs();

    if (bump != null) _handleBump(bump);

    // ~50 samples/s arrive, but the screen only needs ~10 updates/s.
    if (now.difference(_lastUiUpdate) > const Duration(milliseconds: 100)) {
      _lastUiUpdate = now;
      notifyListeners();
    }
  }

  void _handleBump(double intensity) {
    final location = LocationService.instance;
    final speed = location.speedKmh;

    if (requireMovement &&
        (speed == null || speed < AppConstants.minDetectionSpeedKmh)) {
      ignoredWhileSlow++;
      notifyListeners();
      return;
    }

    final position = location.freshPosition;
    final incidents = IncidentService.instance;
    final incident = RoadIncident(
      id: incidents.newId(),
      type: IncidentType.bump,
      timestamp: DateTime.now(),
      source: IncidentSource.sensor,
      intensity: intensity,
      speedKmh: speed,
      latitude: position?.latitude,
      longitude: position?.longitude,
    );
    incidents.add(incident);
    sessionBumps++;
    lastIncidentId = incident.id;
    HapticFeedback.mediumImpact(); // Short vibration: "bump recorded".
    notifyListeners();
  }

  /// No motion data: stop listening to the sensor, but keep the drive
  /// itself running (timer, speed, Mark pothole, Traffic still work).
  void _markUnavailable() {
    _cancel();
    sensorAvailable = false;
    liveShock = 0;
    notifyListeners();
  }

  void _cancel() {
    _subscription?.cancel();
    _subscription = null;
    _sensorCheck?.cancel();
    _sensorCheck = null;
  }
}
