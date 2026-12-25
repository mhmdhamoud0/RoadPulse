import 'package:flutter/material.dart';

import '../services/incident_service.dart';
import '../utils/app_theme.dart';

/// Adds an email address to the anonymous account, so the records can be
/// opened again after a reinstall or on another phone. There is no password:
/// signing in uses a code sent by email.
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
        'The code could not be sent. Check the address and your internet '
        'connection, or try again in an hour.',
      );

  void _verify() => _run(() async {
        await _service.verifyEmailCode(_email.text.trim(), _code.text.trim(),
            hasAccount: _hasAccount!);
        _hasAccount = null;
        _code.clear();
      }, 'That did not work. Check the code, or ask for a new one.');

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
              'or to open them on another phone.'),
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
            child: const Text('Email me a code'),
          ),
        ] else ...[
          Text('Enter the code we sent to ${_email.text.trim()}.'),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            decoration: const InputDecoration(hintText: 'Code'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.sm),
          FilledButton(
            onPressed: _busy || _code.text.trim().isEmpty ? null : _verify,
            child: const Text('Confirm'),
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
