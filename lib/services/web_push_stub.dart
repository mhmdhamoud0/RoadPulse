import 'push_channel.dart';

/// Phones and tests: there is no browser (see web_push.dart).
PushChannel createWebPush(PushServer server) => throw UnsupportedError('Web only');
