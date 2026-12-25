import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../utils/app_theme.dart';
import '../utils/cloud_config.dart';

/// Lets Cloudflare Turnstile check that a person is using the app, before a
/// new account is created. Returns its proof, or null when the check is not
/// set up or was cancelled. The server decides whether the proof is valid.
Future<String?> showCaptcha(GlobalKey<NavigatorState> navigator) async {
  if (CloudConfig.captchaKey.isEmpty) return null;
  if (kIsWeb) return null; // Phones only: use the test project in a browser.
  if (navigator.currentState == null) {
    await WidgetsBinding.instance.endOfFrame; // The app is still starting.
  }
  final context = navigator.currentContext;
  if (context == null || !context.mounted) return null;
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _CaptchaDialog(),
  );
}

class _CaptchaDialog extends StatefulWidget {
  const _CaptchaDialog();

  @override
  State<_CaptchaDialog> createState() => _CaptchaDialogState();
}

class _CaptchaDialogState extends State<_CaptchaDialog> {
  late final WebViewController _controller;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setNavigationDelegate(NavigationDelegate(
        onWebResourceError: (error) {
          if (mounted && (error.isForMainFrame ?? false)) {
            setState(() => _failed = true);
          }
        },
        // Links (e.g. "Privacy") must not turn this into a web browser.
        onNavigationRequest: (request) =>
            request.isMainFrame && !request.url.startsWith(CloudConfig.url)
                ? NavigationDecision.prevent
                : NavigationDecision.navigate,
      ))
      ..addJavaScriptChannel('RoadPulse', onMessageReceived: (message) {
        if (!mounted) return;
        if (message.message.isEmpty) {
          setState(() => _failed = true);
        } else {
          Navigator.pop(context, message.message);
        }
      })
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
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Quick security check'),
      content: SizedBox(
        width: 300,
        height: 80,
        child: _failed
            ? const Text(
                'The check could not be loaded. Your records stay on this '
                'phone, and RoadPulse asks again the next time you open it.',
                style: TextStyle(color: AppColors.textSecondary),
              )
            : WebViewWidget(controller: _controller),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_failed ? 'Close' : 'Not now'),
        ),
      ],
    );
  }
}
