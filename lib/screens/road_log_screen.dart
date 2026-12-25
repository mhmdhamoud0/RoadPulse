import 'package:flutter/material.dart';

import '../models/road_incident.dart';
import '../services/incident_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/incident_card.dart';
import '../widgets/incident_details_sheet.dart';
import '../widgets/reusable_components.dart';
import '../widgets/your_data_sheet.dart';
import 'export_report_screen.dart';

/// Screen 5 — My Road Log: every recorded incident, filterable by type.
class RoadLogScreen extends StatefulWidget {
  const RoadLogScreen({super.key});

  @override
  State<RoadLogScreen> createState() => _RoadLogScreenState();
}

class _RoadLogScreenState extends State<RoadLogScreen> {
  /// null means "All".
  IncidentType? _filter;

  void _openExport() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ExportReportScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = IncidentService.instance;

    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final total = service.incidents.length;
        return PageScaffold(
          title: 'Road log',
          subtitle: total == 1 ? '1 record' : '$total records',
          actions: [
            if (service.isConnected)
              HeaderIconButton(
                icon: Icons.shield_outlined,
                tooltip: 'Your data',
                onPressed: () => showYourData(context),
              ),
            HeaderIconButton(
              icon: Icons.ios_share_rounded,
              tooltip: 'Export report',
              onPressed: _openExport,
            ),
          ],
          body: service.isEmpty
              ? const EmptyState(
                  icon: Icons.route_rounded,
                  title: 'No road problems yet',
                  message: 'Start Drive Mode or report traffic to build '
                      'your road log.',
                )
              : Column(
                  children: [
                    _FilterBar(
                      selected: _filter,
                      onChanged: (type) => setState(() => _filter = type),
                    ),
                    Expanded(child: _buildList(service.filtered(_filter))),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildList(List<RoadIncident> incidents) {
    if (incidents.isEmpty) {
      return EmptyState(
        icon: _filter!.icon,
        color: _filter!.color,
        title: 'No ${_filter!.pluralLabel.toLowerCase()} logged',
        message: 'Try another filter.',
      );
    }

    // Group rows under day headings ("Today", "Yesterday", ...).
    final rows = <Widget>[];
    String? lastDay;
    for (final incident in incidents) {
      final day = Formatters.dateTime(incident.timestamp).split(',').first;
      if (day != lastDay) {
        rows.add(Padding(
          padding: EdgeInsets.only(
              top: lastDay == null ? 0 : AppSpacing.md),
          child: SectionHeader(title: day),
        ));
        lastDay = day;
      }
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm + 2),
        child: IncidentCard(
          incident: incident,
          onTap: () => showIncidentDetails(context, incident.id),
          trailing: const Icon(Icons.chevron_right_rounded,
              size: 20, color: AppColors.textMuted),
        ),
      ));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.navClearance),
      children: rows,
    );
  }
}

/// Horizontal row of filter pills: All · Potholes · Bumps · Traffic,
/// each with its count.
class _FilterBar extends StatelessWidget {
  const _FilterBar({required this.selected, required this.onChanged});

  final IncidentType? selected;
  final ValueChanged<IncidentType?> onChanged;

  @override
  Widget build(BuildContext context) {
    final service = IncidentService.instance;
    // `IncidentType?` list: null stands for "All".
    final options = <IncidentType?>[null, ...IncidentType.values];

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        itemCount: options.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (_, i) {
          final type = options[i];
          final count =
              type == null ? service.incidents.length : service.countOf(type);
          return _FilterPill(
            label: type?.pluralLabel ?? 'All',
            count: count,
            color: type?.color ?? AppColors.accent,
            selected: selected == type,
            onTap: () => onChanged(type),
          );
        },
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.count,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.14) : AppColors.glass,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: selected ? color : AppColors.glassBorder),
          boxShadow: selected ? glow(color, strength: 0.25, blur: 14) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected ? color : AppColors.textPrimary,
                )),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? color.withValues(alpha: 0.25)
                    : AppColors.glassBorder,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text('$count',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: selected ? color : AppColors.textSecondary,
                  )),
            ),
          ],
        ),
      ),
    );
  }
}
