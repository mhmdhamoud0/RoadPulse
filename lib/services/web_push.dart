import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'push_channel.dart';

PushChannel createWebPush(PushServer server) => _WebPush(server);

/// Web: the browser gives us an address ("endpoint") for this browser, and
/// our server sends notifications to it. web/push_sw.js shows them.
class _WebPush implements PushChannel {
  _WebPush(this._server);

  final PushServer _server;
  web.ServiceWorkerRegistration? _worker;

  @override
  String? get owner => _server.userId;

  @override
  Future<bool> init() async =>
      web.window.has('PushManager') &&
      web.window.has('Notification') &&
      web.window.navigator.has('serviceWorker');

  @override
  Future<bool> askPermission() async {
    final answer = await web.Notification.requestPermission().toDart;
    if (answer.toDart != 'granted') return false;
    await _subscription(); // Fails here if this browser can't do it.
    return true;
  }

  @override
  bool get isAllowed => web.Notification.permission == 'granted';

  @override
  Future<void> follow(Set<String> old, Set<String> wanted) async {
    final subscription = await _subscription();
    await _server.savePush(
      endpoint: subscription.endpoint,
      p256dh: _base64(subscription.getKey('p256dh')),
      auth: _base64(subscription.getKey('auth')),
      topics: wanted,
    );
  }

  @override
  Future<void> stop(Set<String> topics) async {
    final worker = await _register();
    final subscription = await worker.pushManager.getSubscription().toDart;
    if (subscription == null) return;
    await _server.deletePush(subscription.endpoint);
    await subscription.unsubscribe().toDart;
  }

  Future<web.PushSubscription> _subscription() async {
    final manager = (await _register()).pushManager;
    final key = await _server.pushPublicKey();
    final existing = await manager.getSubscription().toDart;
    if (existing != null) {
      if (_base64(existing.options.applicationServerKey) == key) return existing;
      await existing.unsubscribe().toDart; // Made for another server.
    }
    return manager
        .subscribe(web.PushSubscriptionOptionsInit(
            userVisibleOnly: true, applicationServerKey: key.toJS))
        .toDart;
  }

  /// Its own scope keeps it apart from anything else on this address.
  Future<web.ServiceWorkerRegistration> _register() async {
    final worker = _worker ??= await web.window.navigator.serviceWorker
        .register('push_sw.js'.toJS,
            web.RegistrationOptions(scope: 'push-notifications/'))
        .toDart;
    for (var i = 0; worker.active == null && i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return worker;
  }

  String _base64(JSArrayBuffer? buffer) => buffer == null
      ? ''
      : base64Url.encode(buffer.toDart.asUint8List()).replaceAll('=', '');
}
