import 'package:flutter_test/flutter_test.dart';
import 'package:roadpulse_app/services/sensor_service.dart';

/// Unit tests for the bump-detection maths. The numbers are hand-made test
/// inputs (a phone lying flat: gravity = 9.81 on the z axis); the app
/// itself only ever uses real sensor readings.
void main() {
  const g = 9.81;
  final start = DateTime(2026, 12, 1, 12);

  /// Feeds [count] still samples, 20 ms apart, so the detector learns where
  /// "down" is. Returns the time after the last sample.
  DateTime settle(BumpDetector detector, {int count = 50}) {
    var time = start;
    for (var i = 0; i < count; i++) {
      expect(detector.addSample(0, 0, g, time), isNull);
      time = time.add(const Duration(milliseconds: 20));
    }
    return time;
  }

  test('a strong up/down jolt is detected', () {
    final detector = BumpDetector(threshold: 6);
    final time = settle(detector);

    final result = detector.addSample(0, 0, g + 8, time);

    expect(result, isNotNull);
    expect(result!, greaterThan(6));
  });

  test('small road vibration is ignored', () {
    final detector = BumpDetector(threshold: 6);
    final time = settle(detector);

    expect(detector.addSample(0, 0, g + 3, time), isNull);
  });

  test('sideways movement (braking/turning) is ignored', () {
    final detector = BumpDetector(threshold: 6);
    final time = settle(detector);

    // A big jolt along x is horizontal, because gravity is along z.
    expect(detector.addSample(8, 0, g, time), isNull);
  });

  test('works with the phone tilted (gravity split across axes)', () {
    final detector = BumpDetector(threshold: 6);
    // Phone mounted at 45°: gravity shared between y and z.
    final gy = g * 0.7071, gz = g * 0.7071;
    var time = start;
    for (var i = 0; i < 50; i++) {
      detector.addSample(0, gy, gz, time);
      time = time.add(const Duration(milliseconds: 20));
    }

    // An 8 m/s² jolt along the (tilted) vertical direction.
    final result = detector.addSample(0, gy + 8 * 0.7071, gz + 8 * 0.7071, time);
    expect(result, isNotNull);
  });

  test('cooldown prevents counting one bump twice', () {
    final detector = BumpDetector(
      threshold: 6,
      cooldown: const Duration(seconds: 2),
    );
    var time = settle(detector);

    expect(detector.addSample(0, 0, g + 8, time), isNotNull);

    // Another spike 0.5 s later: same bump, ignored.
    time = time.add(const Duration(milliseconds: 500));
    expect(detector.addSample(0, 0, g + 8, time), isNull);

    // After the cooldown, a new spike counts again.
    time = time.add(const Duration(seconds: 2));
    expect(detector.addSample(0, 0, g + 8, time), isNotNull);
  });
}
