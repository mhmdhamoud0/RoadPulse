import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../services/location_service.dart';
import '../utils/app_theme.dart';
import 'reusable_components.dart';

/// Glass card explaining why location isn't available, with a button that
/// fixes it (ask again, or open settings). Shows nothing when location works.
class LocationBanner extends StatelessWidget {
  const LocationBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final location = LocationService.instance;

    return ListenableBuilder(
      listenable: location,
      builder: (context, _) {
        final status = location.status;
        if (status == LocationStatus.granted ||
            status == LocationStatus.unknown) {
          return const SizedBox.shrink(); // Takes no space.
        }

        final canAskAgain = status == LocationStatus.denied;
        return GlassCard(
          blur: true,
          borderColor: AppColors.bump.withValues(alpha: 0.4),
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(
            children: [
              const Icon(Icons.location_off_rounded, color: AppColors.bump),
              const SizedBox(width: 12),
              Expanded(
                child: Text(location.statusMessage,
                    style: const TextStyle(fontSize: 13)),
              ),
              TextButton(
                onPressed: canAskAgain
                    ? location.startTracking
                    // A website can't open the browser's settings, so on the
                    // web we explain the steps instead.
                    : kIsWeb
                        ? () => _showBrowserHelp(context)
                        : location.openSettings,
                child: Text(canAskAgain
                    ? 'Allow'
                    : kIsWeb
                        ? 'How to fix'
                        : 'Settings'),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Web only: how to allow location in the browser, with a retry button.
  void _showBrowserHelp(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Allow location'),
        content: const Text(
          '1. Click the icon to the left of the web address.\n'
          '2. Set Location to Allow.\n'
          '3. Come back here and press Try again.\n\n'
          'Still blocked? Check that location is on in your device settings, '
          'then reload the page.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              LocationService.instance.startTracking();
            },
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}
