import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../utils/traffic_area.dart';
import 'firebase_push.dart';
import 'incident_service.dart';
import 'location_service.dart';
import 'push_channel.dart';
// dart:js_interop only exists in a browser, so other platforms get the stub.
import 'web_push_stub.dart' if (dart.library.js_interop) 'web_push.dart';

/// Notifications about confirmed traffic, also when the app is closed.
/// Off until the user turns it on.
class NotificationService extends ChangeNotifier {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const _storage = FlutterSecureStorage();
  static const _key = 'traffic_topics';

  PushChannel? _channel;
  bool _enabled = false;
  bool _updating = false;

  /// What this device is subscribed to. Kept on the device, so the old squares
  /// can be left again after a restart.
  Set<String> _topics = {};

  /// The account that [_topics] were saved for (see [PushChannel.owner]).
  String? _owner;

  bool get isAvailable => _channel != null;
  bool get isEnabled => _enabled;

  /// [server] is null when the app runs without a database.
  Future<void> init(PushServer? server) async {
    if (kIsWeb && server == null) return;
    try {
      final channel = kIsWeb ? createWebPush(server!) : FirebasePush();
      if (!await channel.init()) return;
      // Null means off. An empty text means on, but no position known yet.
      final saved = await _storage.read(key: _key);
      _enabled = saved != null && channel.isAllowed;
      _topics = {...?saved?.split(',').where((t) => t.isNotEmpty)};
      // The web server forgets browsers after a while, so there we save the
      // squares again at every start.
      _owner = kIsWeb ? null : channel.owner;
      _channel = channel;
    } catch (e) {
      debugPrint('Notifications are not set up: ${e.runtimeType}');
      return;
    }
    if (_enabled) _follow();
    notifyListeners();
  }

  /// Returns false when the user (or the device) doesn't allow notifications.
  Future<bool> turnOn() async {
    if (!await _channel!.askPermission()) return false;
    await _storage.write(key: _key, value: '');
    _enabled = true;
    notifyListeners();
    _follow();
    return true;
  }

  /// Throws without internet; then notifications simply stay on.
  Future<void> turnOff() async {
    if (!_enabled) return;
    _unfollow();
    while (_updating) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    try {
      // The saved list also has squares from an update that was interrupted.
      final saved = await _storage.read(key: _key) ?? '';
      await _channel!
          .stop({...saved.split(',').where((t) => t.isNotEmpty)});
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
    // Also tells us when another account signs in.
    IncidentService.instance.addListener(_updateTopics);
    _updateTopics();
  }

  void _unfollow() {
    LocationService.instance.removeListener(_updateTopics);
    IncidentService.instance.removeListener(_updateTopics);
  }

  /// Called at every GPS update, but only does something in a new square.
  Future<void> _updateTopics() async {
    final position = LocationService.instance.lastPosition;
    final owner = _channel?.owner;
    if (position == null || owner == null || _updating || !_enabled) return;
    final wanted = trafficTopicsAround(position.latitude, position.longitude);
    if (owner == _owner && setEquals(wanted, _topics)) return;

    _updating = true;
    try {
      // Saved first: leaving a square we never joined is harmless, but one we
      // forgot about would keep sending notifications.
      await _storage.write(key: _key, value: _topics.union(wanted).join(','));
      await _channel!.follow(_topics, wanted);
      _topics = wanted;
      _owner = owner;
      await _storage.write(key: _key, value: wanted.join(','));
    } catch (e) {
      // Usually no internet. The next GPS update tries again.
      debugPrint('Could not change the area: ${e.runtimeType}');
    } finally {
      _updating = false;
    }
  }
}
