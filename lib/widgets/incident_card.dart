import 'package:flutter/material.dart';

import '../models/road_incident.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import 'reusable_components.dart';

/// One row in the Alerts and Road Log lists.
///
/// [trailing] lets each screen add its own detail on the right
/// (Alerts shows distance, the Log shows a chevron).
class IncidentCard extends StatelessWidget {
  const IncidentCard({
    super.key,
    required this.incident,
    this.onTap,
    this.trailing,
  });

  final RoadIncident incident;
  final VoidCallback? onTap;
  final Widget? trailing;

  String get _title {
    final severity = incident.severity;
    if (incident.type == IncidentType.traffic && severity != null) {
      return 'Traffic · ${severity.label}';
    }
    return incident.type.label;
  }

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          IncidentTypeBadge(type: incident.type),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.place_rounded,
                      size: 14,
                      color: incident.hasPlaceName
                          ? AppColors.textSecondary
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        incident.hasPlaceName
                            ? incident.placeName!
                            : 'Unnamed place',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: incident.hasPlaceName
                              ? AppColors.textSecondary
                              : AppColors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                incident.hasExactTime
                    ? Formatters.time(incident.timestamp)
                    : Formatters.dayMonth(incident.timestamp),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (trailing != null) ...[
                const SizedBox(height: 4),
                trailing!,
              ],
            ],
          ),
        ],
      ),
    );
  }
}
