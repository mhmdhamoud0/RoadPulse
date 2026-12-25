import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../utils/traffic_area.dart';
import 'location_service.dart';

/// Notifications about confirmed traffic, also when the app is closed.
///
/// Off until the user turns it on. Android only, and only in builds that
/// include android/app/google-services.json (see docs/RELEASE.md).
class NotificationService extends ChangeNotifier {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const _storage = FlutterSecureStorage();
  static const _key = 'traffic_topics';

  bool _available = false;
  bool _enabled = false;
  bool _updating = false;

  /// What this phone is subscribed to. Kept on the phone, so the old squares
  /// can be left again after a restart.
  Set<String> _topics = {};

  bool get isAvailable => _available;
  bool get isEnabled => _enabled;

  Future<void> init() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await Firebase.initializeApp();
      // Null means off. An empty text means on, but no position known yet.
      final saved = await _storage.read(key: _key);
      _enabled = saved != null;
      _topics = {...?saved?.split(',').where((t) => t.isNotEmpty)};
      _available = true;
    } catch (e) {
      debugPrint('Notifications are not set up: ${e.runtimeType}');
      return;
    }
    if (_enabled) _follow();
    notifyListeners();
  }

  /// Returns false when the user (or Android) doesn't allow notifications.
  Future<bool> turnOn() async {
    final settings = await FirebaseMessaging.instance.requestPermission();
    if (settings.authorizationStatus != AuthorizationStatus.authorized) {
      return false;
    }
    await _storage.write(key: _key, value: '');
    _enabled = true;
    notifyListeners();
    _follow();
    return true;
  }

  /// Throws without internet; then notifications simply stay on.
  Future<void> turnOff() async {
    if (!_enabled) return;
    LocationService.instance.removeListener(_updateTopics);
    while (_updating) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    try {
      // The saved list also has squares from an update that was interrupted.
      final saved = await _storage.read(key: _key) ?? '';
      for (final topic in saved.split(',').where((t) => t.isNotEmpty)) {
        await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
      }
      await _storage.delete(key: _key);
    } catch (_) {
      _topics = {}; // Join every square again.
      _follow();
      rethrow;
    }
    _topics = {};
    _enabled = false;
    notifyListeners();
  }

  void _follow() {
    LocationService.instance.addListener(_updateTopics);
    _updateTopics();
  }

  /// Called at every GPS update, but only does something in a new square.
  Future<void> _updateTopics() async {
    final position = LocationService.instance.lastPosition;
    if (position == null || _updating || !_enabled) return;
    final wanted = trafficTopicsAround(position.latitude, position.longitude);
    if (setEquals(wanted, _topics)) return;

    _updating = true;
    try {
      // Saved first: leaving a square we never joined is harmless, but one we
      // forgot about would keep sending notifications.
      final old = _topics;
      await _storage.write(key: _key, value: old.union(wanted).join(','));
      for (final topic in wanted.difference(old)) {
        await FirebaseMessaging.instance.subscribeToTopic(topic);
      }
      for (final topic in old.difference(wanted)) {
        await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
      }
      _topics = wanted;
      await _storage.write(key: _key, value: wanted.join(','));
    } catch (e) {
      // Usually no internet. The next GPS update tries again.
      debugPrint('Could not change the area: ${e.runtimeType}');
    } finally {
      _updating = false;
    }
  }
}
