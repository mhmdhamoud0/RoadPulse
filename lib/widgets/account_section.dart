import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../services/incident_service.dart';
import '../utils/app_theme.dart';

/// Adds an email address to the anonymous account, so the records can be
/// opened again after a reinstall or on another phone. There is no password:
/// signing in uses a link or code sent by email.
class AccountSection extends StatefulWidget {
  const AccountSection({super.key});

  @override
  State<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<AccountSection> {
  final _service = IncidentService.instance;
  final _email = TextEditingController();
  final _code = TextEditingController();

  /// Null until a code was sent. True when the address already has an account.
  bool? _hasAccount;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String error) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? problem;
    try {
      await action();
    } catch (_) {
      problem = error;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = problem;
    });
  }

  void _sendCode() => _run(
        () async =>
            _hasAccount = await _service.sendEmailCode(_email.text.trim()),
        'The email could not be sent. Check the address and your internet '
        'connection, or try again in an hour.',
      );

  void _verify() => _run(() async {
        final code = _code.text.trim();
        if (code.isEmpty) {
          // Did they open the link, maybe in another tab?
          await _service.refreshAccount();
          if (_service.accountEmail == null) throw StateError('Not opened');
        } else {
          await _service.verifyEmailCode(_email.text.trim(), code,
              hasAccount: _hasAccount!);
        }
        _hasAccount = null;
        _code.clear();
      }, 'Not confirmed yet. Open the link in the newest email, or paste the '
          'link or code here.');

  void _signOut() => _run(
        _service.signOut,
        'Some records are not saved online yet. Connect to the internet and '
        'try again.',
      );

  @override
  Widget build(BuildContext context) {
    final email = _service.accountEmail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (email != null) ...[
          Text('Signed in as $email'),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
              onPressed: _busy ? null : _signOut,
              child: const Text('Sign out')),
        ] else if (_hasAccount == null) ...[
          const Text('Add your email to keep your records after a reinstall, '
              'or to open them on another device.'),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(hintText: 'you@example.com'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.sm),
          FilledButton(
            onPressed: _busy || !_email.text.contains('@') ? null : _sendCode,
            child: const Text('Send me an email'),
          ),
        ] else ...[
          Text(kIsWeb
              ? 'We sent an email to ${_email.text.trim()}. Open the link in '
                  'it, in this browser. Or paste the link or code here:'
              : 'We sent an email to ${_email.text.trim()}. Copy the link or '
                  'code in it, and paste it here:'),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _code,
            autofillHints: const [AutofillHints.oneTimeCode],
            decoration: const InputDecoration(hintText: 'Link or code'),
          ),
          const SizedBox(height: AppSpacing.sm),
          FilledButton(
            onPressed: _busy ? null : _verify,
            child: const Text('Continue'),
          ),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _hasAccount = null),
            child: const Text('Use another address'),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(_error!, style: const TextStyle(color: AppColors.danger)),
        ],
      ],
    );
  }
}
