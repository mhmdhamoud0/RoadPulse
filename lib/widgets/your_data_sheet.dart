import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../services/incident_service.dart';
import '../services/notification_service.dart';
import '../utils/app_theme.dart';
import '../utils/cloud_config.dart';
import 'account_section.dart';

/// Explains what is stored online, and lets the user erase all of it.
void showYourData(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const _YourDataSheet(),
  );
}

class _YourDataSheet extends StatefulWidget {
  const _YourDataSheet();

  @override
  State<_YourDataSheet> createState() => _YourDataSheetState();
}

class _YourDataSheetState extends State<_YourDataSheet> {
  bool _erasing = false;
  bool _failed = false;

  Future<void> _erase() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete all your data?'),
        content: const Text('Your account, records and votes will be erased '
            'from this device and the online database. This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Delete everything'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _erasing = true;
      _failed = false;
    });
    try {
      await IncidentService.instance.eraseMyData();
      _stopNotifications();
    } catch (_) {
      if (mounted) {
        setState(() {
          _erasing = false;
          _failed = true;
        });
      }
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('All your data was deleted')));
    Navigator.pop(context);
  }

  /// Best effort: the data is already gone, so a failure here (no internet)
  /// must not say that nothing was deleted.
  Future<void> _stopNotifications() async {
    try {
      await NotificationService.instance.turnOff();
    } catch (e) {
      debugPrint('Notifications not fully stopped: ${e.runtimeType}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg,
            // Stay above the keyboard while typing.
            AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Your data', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Your records are stored online, in an account without your '
              'name. Nearby drivers see the place, type and '
              'day of a report (the exact time for traffic), but never who '
              'sent it or your speed.\n\n'
              'Traffic reports are deleted after 30 days. Bumps and potholes '
              'stay until you delete them.'
              '${kIsWeb ? '\n\nWhile traffic notifications are on, the server '
                  'also keeps which area of a few km this browser is in.' : ''}',
              style: const TextStyle(
                  color: AppColors.textSecondary, height: 1.4),
            ),
            if (CloudConfig.emailLogin) ...[
              const SizedBox(height: AppSpacing.lg),
              const AccountSection(),
            ],
            if (_failed) ...[
              const SizedBox(height: AppSpacing.md),
              const Text(
                'Nothing was deleted: the database could not be reached. '
                'Check your internet connection and try again.',
                style: TextStyle(color: AppColors.danger),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton.icon(
              onPressed: _erasing ? null : _erase,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
                side: BorderSide(color: AppColors.danger.withValues(alpha: 0.4)),
              ),
              icon: const Icon(Icons.delete_forever_rounded),
              label: Text(_erasing ? 'Deleting…' : 'Delete my data'),
            ),
          ],
        ),
      ),
    );
  }
}
