import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'push_channel.dart';

/// Android: every map square is a Firebase topic. Only works in builds that
/// include android/app/google-services.json (see docs/RELEASE.md).
class FirebasePush implements PushChannel {
  @override
  String get owner => 'this phone';

  @override
  Future<bool> init() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    await Firebase.initializeApp();
    return true;
  }

  @override
  Future<bool> askPermission() async {
    final settings = await FirebaseMessaging.instance.requestPermission();
    return settings.authorizationStatus == AuthorizationStatus.authorized;
  }

  /// Android simply hides them; nothing for us to clean up.
  @override
  bool get isAllowed => true;

  @override
  Future<void> follow(Set<String> old, Set<String> wanted) async {
    for (final topic in wanted.difference(old)) {
      await FirebaseMessaging.instance.subscribeToTopic(topic);
    }
    await stop(old.difference(wanted));
  }

  @override
  Future<void> stop(Set<String> topics) async {
    for (final topic in topics) {
      await FirebaseMessaging.instance.unsubscribeFromTopic(topic);
    }
  }
}
