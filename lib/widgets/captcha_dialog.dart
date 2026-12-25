import 'package:flutter/material.dart';

import '../utils/app_theme.dart';
import '../utils/cloud_config.dart';
// A web page inside a web page works differently than inside an app.
import 'turnstile_app.dart' if (dart.library.js_interop) 'turnstile_web.dart';

/// Lets Cloudflare Turnstile check that a person is using the app, before a
/// new account is created. Returns its proof, or null when the check is not
/// set up or was cancelled. The server decides whether the proof is valid.
Future<String?> showCaptcha(GlobalKey<NavigatorState> navigator) async {
  if (CloudConfig.captchaKey.isEmpty) return null;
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
  bool _failed = false;

  void _onToken(String? token) {
    if (!mounted) return;
    if (token == null) {
      setState(() => _failed = true);
    } else {
      Navigator.pop(context, token);
    }
  }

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
                'device, and RoadPulse asks again the next time you open it.',
                style: TextStyle(color: AppColors.textSecondary),
              )
            : TurnstileView(onToken: _onToken),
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
