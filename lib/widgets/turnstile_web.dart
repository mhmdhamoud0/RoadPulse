import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../utils/cloud_config.dart';

/// The Cloudflare check on the web. [onToken] gets the proof, or null when
/// the check failed.
class TurnstileView extends StatelessWidget {
  const TurnstileView({super.key, required this.onToken});

  final ValueChanged<String?> onToken;

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
        tagName: 'div',
        onElementCreated: (element) => _show(element as web.HTMLElement),
      );

  Future<void> _show(web.HTMLElement box) async {
    try {
      await _loadScript();
      while (!box.isConnected) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final options = {
        'sitekey': CloudConfig.captchaKey,
        'theme': 'dark',
        'callback': ((JSString token) => onToken(token.toDart)).toJS,
        'error-callback': (() => onToken(null)).toJS,
      }.jsify();
      globalContext
          .getProperty<JSObject>('turnstile'.toJS)
          .callMethod<JSAny?>('render'.toJS, box, options);
    } catch (_) {
      onToken(null);
    }
  }

  /// Only loaded when it is needed, and only once.
  static Future<void> _loadScript() {
    if (globalContext.has('turnstile')) return Future.value();
    final done = Completer<void>();
    final script = web.HTMLScriptElement()
      ..src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit'
      ..onload = ((web.Event _) => done.complete()).toJS
      ..onerror = ((JSAny? _) => done.completeError('blocked')).toJS;
    web.document.head!.append(script);
    return done.future.timeout(const Duration(seconds: 15));
  }
}
