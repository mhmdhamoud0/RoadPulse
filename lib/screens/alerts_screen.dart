import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../models/road_incident.dart';
import '../services/incident_service.dart';
import '../services/location_service.dart';
import '../services/notification_service.dart';
import '../utils/app_constants.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/incident_card.dart';
import '../widgets/incident_details_sheet.dart';
import '../widgets/location_banner.dart';
import '../widgets/reusable_components.dart';

/// One incident plus its distance from you (null = unknown).
typedef _Alert = ({RoadIncident incident, double? meters});

/// Screen 4 — Alerts: road problems recorded by you and, when the database
/// is connected, by other drivers near you. Nearest first.
class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  static Future<void> _toggleNotifications(BuildContext context) async {
    final notifications = NotificationService.instance;
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      if (notifications.isEnabled) {
        await notifications.turnOff();
        message = 'Traffic notifications are off';
      } else if (await notifications.turnOn()) {
        message = LocationService.instance.lastPosition == null
            ? 'On. Allow location too, so RoadPulse knows your area'
            : 'You will hear about confirmed traffic near you';
      } else {
        message = kIsWeb
            ? 'Allow notifications next to the web address, then try again'
            : 'Allow notifications for RoadPulse in your phone settings';
      }
    } catch (_) {
      message = 'That did not work. Check your internet connection';
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final service = IncidentService.instance;
    final location = LocationService.instance;
    final notifications = NotificationService.instance;

    // Rebuild when records change or when you move.
    return ListenableBuilder(
      listenable: Listenable.merge([service, location, notifications]),
      builder: (context, _) {
        final position = location.lastPosition;
        final alerts = _withDistances(service.visible, position);

        final nearby = alerts
            .where((a) =>
                a.meters != null && a.meters! <= AppConstants.alertRadiusMeters)
            .toList();
        final farther = alerts
            .where((a) =>
                a.meters != null && a.meters! > AppConstants.alertRadiusMeters)
            .toList();
        final unplaced = alerts.where((a) => a.meters == null).toList();

        return PageScaffold(
          title: 'Alerts',
          actions: [
            if (notifications.isAvailable)
              HeaderIconButton(
                icon: notifications.isEnabled
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_off_outlined,
                tooltip: notifications.isEnabled
                    ? 'Turn off traffic notifications'
                    : 'Turn on traffic notifications',
                onPressed: () => _toggleNotifications(context),
              ),
          ],
          subtitle: service.isConnected
              ? 'Reported by you and drivers nearby'
              : 'Road problems you recorded, nearest first',
          body: alerts.isEmpty
              ? EmptyState(
                  icon: Icons.notifications_none_rounded,
                  title: 'All clear',
                  message: service.isConnected
                      ? 'Road problems near you will show up here, '
                          'sorted by how close they are.'
                      : 'Road problems you record will show up here, '
                          'sorted by how close they are to you.',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md,
                      AppSpacing.xs, AppSpacing.md, AppSpacing.navClearance),
                  children: [
                    const LocationBanner(),
                    if (position != null) ...[
                      _NearbySummary(nearby: nearby),
                      const SizedBox(height: AppSpacing.lg),
                    ] else if (location.status == LocationStatus.granted ||
                        location.status == LocationStatus.unknown) ...[
                      const _WaitingForGps(),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    ..._section(context, 'Within ${Formatters.distance(AppConstants.alertRadiusMeters)}', nearby),
                    ..._section(context, 'Farther away', farther),
                    ..._section(
                      context,
                      position == null ? 'All records' : 'No map position',
                      unplaced,
                    ),
                  ],
                ),
        );
      },
    );
  }

  /// Adds the distance to each incident and sorts nearest first.
  /// Incidents without a position (or when we don't know where you are)
  /// keep their newest-first order at the end.
  static List<_Alert> _withDistances(
      List<RoadIncident> incidents, Position? position) {
    final alerts = <_Alert>[
      for (final i in incidents)
        (
          incident: i,
          meters: (position != null && i.hasLocation)
              // Straight-line distance on the Earth's surface, in metres.
              ? Geolocator.distanceBetween(position.latitude,
                  position.longitude, i.latitude!, i.longitude!)
              : null,
        ),
    ];
    // Sort known distances ascending; unknown ones go last.
    alerts.sort((a, b) {
      if (a.meters == null && b.meters == null) return 0;
      if (a.meters == null) return 1;
      if (b.meters == null) return -1;
      return a.meters!.compareTo(b.meters!);
    });
    return alerts;
  }

  List<Widget> _section(BuildContext context, String title, List<_Alert> items) {
    if (items.isEmpty) return const [];
    return [
      SectionHeader(title: title),
      for (final alert in items)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm + 2),
          child: IncidentCard(
            incident: alert.incident,
            onTap: () => showIncidentDetails(context, alert.incident.id),
            trailing: alert.meters == null
                ? null
                : _DistanceChip(meters: alert.meters!),
          ),
        ),
      const SizedBox(height: AppSpacing.md),
    ];
  }
}

/// Headline card: how many problems are near you and the closest one.
class _NearbySummary extends StatelessWidget {
  const _NearbySummary({required this.nearby});

  final List<_Alert> nearby;

  @override
  Widget build(BuildContext context) {
    final clear = nearby.isEmpty;
    final color = clear ? AppColors.accent : AppColors.bump;
    final closest = clear ? null : nearby.first;

    return GlassCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      borderColor: color.withValues(alpha: 0.3),
      color: color.withValues(alpha: 0.05),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 0.4)),
            ),
            child: Icon(
              clear ? Icons.verified_rounded : Icons.near_me_rounded,
              color: color,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  clear
                      ? 'No problems nearby'
                      : '${nearby.length} problem${nearby.length == 1 ? '' : 's'} nearby',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  closest == null
                      ? 'Nothing reported within '
                          '${Formatters.distance(AppConstants.alertRadiusMeters)} of you.'
                      : 'Closest: ${_name(closest.incident)}, '
                          '${Formatters.distance(closest.meters!)} away',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _name(RoadIncident i) {
    final type = i.type.label.toLowerCase();
    return i.hasPlaceName ? '$type on ${i.placeName}' : type;
  }
}

class _WaitingForGps extends StatelessWidget {
  const _WaitingForGps();

  @override
  Widget build(BuildContext context) {
    return const GlassCard(
      child: Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Text('Finding your position to sort by distance…',
                style: TextStyle(color: AppColors.textSecondary)),
          ),
        ],
      ),
    );
  }
}

class _DistanceChip extends StatelessWidget {
  const _DistanceChip({required this.meters});

  final double meters;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.glass,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Text(
        Formatters.distance(meters),
        style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary),
      ),
    );
  }
}
