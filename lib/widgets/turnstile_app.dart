import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../utils/cloud_config.dart';

/// The Cloudflare check on phones, inside a small web page. [onToken] gets
/// the proof, or null when the check failed.
class TurnstileView extends StatefulWidget {
  const TurnstileView({super.key, required this.onToken});

  final ValueChanged<String?> onToken;

  @override
  State<TurnstileView> createState() => _TurnstileViewState();
}

class _TurnstileViewState extends State<TurnstileView> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setNavigationDelegate(NavigationDelegate(
        onWebResourceError: (error) {
          if (error.isForMainFrame ?? false) widget.onToken(null);
        },
        // Links (e.g. "Privacy") must not turn this into a web browser.
        onNavigationRequest: (request) =>
            request.isMainFrame && !request.url.startsWith(CloudConfig.url)
                ? NavigationDecision.prevent
                : NavigationDecision.navigate,
      ))
      ..addJavaScriptChannel('RoadPulse',
          onMessageReceived: (message) => widget
              .onToken(message.message.isEmpty ? null : message.message))
      // Turnstile checks the web address, so the host of the Supabase project
      // must be in the widget's list of hostnames.
      ..loadHtmlString(_page, baseUrl: CloudConfig.url);
  }

  static final _page = '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>body { margin: 0; display: flex; justify-content: center; }</style>
<script>
  function send(text) { RoadPulse.postMessage(text); }
  function ready() {
    turnstile.render('#box', {
      sitekey: '${CloudConfig.captchaKey}',
      theme: 'dark',
      callback: send,
      'error-callback': function () { send(''); }
    });
  }
</script>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js?onload=ready&render=explicit"
  onerror="send('')"></script>
</head>
<body><div id="box"></div></body>
</html>''';

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _controller);
}
