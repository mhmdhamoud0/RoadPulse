import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../models/road_incident.dart';
import '../services/export_service.dart';
import '../services/incident_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/reusable_components.dart';

/// Screen 6 — Export Report: a summary of everything you recorded, and a
/// button to share it as text (e.g. to send to the municipality).
/// Every number comes from your real records; nothing is invented.
class ExportReportScreen extends StatelessWidget {
  const ExportReportScreen({super.key});

  /// Opens Android's share menu with the text report. Where sharing isn't
  /// supported (e.g. a desktop browser), the report is copied instead.
  Future<void> _share(BuildContext context) async {
    final text = ExportService.buildReportText(IncidentService.instance.incidents);
    final messenger = ScaffoldMessenger.of(context);

    try {
      final result = await SharePlus.instance.share(
        ShareParams(text: text, subject: 'RoadPulse road report'),
      );
      if (result.status != ShareResultStatus.unavailable) return;
    } catch (_) {
      // Fall through to the clipboard below.
    }

    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(
      const SnackBar(content: Text('Sharing not available here: report copied')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = IncidentService.instance;

    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final summary = ExportService.summarize(service.incidents);
        final empty = summary.total == 0;

        return PageScaffold(
          title: 'Export report',
          subtitle: 'Summary of your recorded roads',
          body: empty
              ? const EmptyState(
                  icon: Icons.insights_rounded,
                  title: 'Nothing to report yet',
                  message: 'Your report will appear here once you record '
                      'bumps, potholes or traffic.',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md,
                      AppSpacing.sm, AppSpacing.md, AppSpacing.lg),
                  children: [
                    _TotalHero(summary: summary),
                    const SizedBox(height: AppSpacing.lg),
                    const SectionHeader(title: 'By type'),
                    Row(
                      children: [
                        for (final type in IncidentType.values) ...[
                          Expanded(
                            child: StatTile(
                              value: '${summary.counts[type]}',
                              label: type.pluralLabel,
                              color: type.color,
                              icon: type.icon,
                            ),
                          ),
                          if (type != IncidentType.values.last)
                            const SizedBox(width: AppSpacing.sm),
                        ],
                      ],
                    ),
                    if (summary.counts[IncidentType.traffic]! > 0) ...[
                      const SizedBox(height: AppSpacing.lg),
                      const SectionHeader(title: 'Traffic severity'),
                      _SeverityBreakdown(summary: summary),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    const SectionHeader(title: 'Worst places'),
                    _WorstPlaces(summary: summary),
                  ],
                ),
          bottomBar: empty
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: glow(AppColors.accent, strength: 0.3),
                      ),
                      child: FilledButton.icon(
                        onPressed: () => _share(context),
                        style: FilledButton.styleFrom(
                            minimumSize: const Size(double.infinity, 54)),
                        icon: const Icon(Icons.ios_share_rounded),
                        label: const Text('Share report'),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// Large headline card: total records, period, sensor vs manual split.
class _TotalHero extends StatelessWidget {
  const _TotalHero({required this.summary});

  final ReportSummary summary;

  @override
  Widget build(BuildContext context) {
    final manual = summary.total - summary.sensorCount;
    return GlassCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      borderColor: AppColors.accent.withValues(alpha: 0.3),
      color: AppColors.accent.withValues(alpha: 0.05),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('TOTAL RECORDS',
              style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 1.6,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textMuted)),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '${summary.total}',
            style: TextStyle(
              fontSize: 56,
              height: 1,
              fontWeight: FontWeight.w800,
              color: AppColors.accent,
              shadows: [
                Shadow(
                    color: AppColors.accent.withValues(alpha: 0.3),
                    blurRadius: 24),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          _InfoLine(
            icon: Icons.date_range_rounded,
            text: '${Formatters.dateTime(summary.firstRecord!)}  →  '
                '${Formatters.dateTime(summary.lastRecord!)}',
          ),
          const SizedBox(height: 6),
          _InfoLine(
            icon: Icons.sensors_rounded,
            text: '${summary.sensorCount} detected by sensor · '
                '$manual reported by you',
          ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: AppColors.textMuted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text,
              style:
                  const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        ),
      ],
    );
  }
}

/// One stacked bar: how traffic reports split into Slow / Heavy / Blocked.
class _SeverityBreakdown extends StatelessWidget {
  const _SeverityBreakdown({required this.summary});

  final ReportSummary summary;

  static Color _color(TrafficSeverity s) => switch (s) {
        TrafficSeverity.slow => AppColors.traffic,
        TrafficSeverity.heavy => AppColors.bump,
        TrafficSeverity.blocked => AppColors.pothole,
      };

  @override
  Widget build(BuildContext context) {
    final counts = summary.trafficBySeverity;
    return GlassCard(
      child: Column(
        children: [
          // Each segment's `flex` = its count, so widths are proportional.
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 10,
              child: Row(
                children: [
                  for (final s in TrafficSeverity.values)
                    if (counts[s]! > 0)
                      Expanded(
                        flex: counts[s]!,
                        child: Container(color: _color(s)),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final s in TrafficSeverity.values)
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                          color: _color(s), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Text('${s.label} ',
                        style: const TextStyle(color: AppColors.textSecondary)),
                    Text('${counts[s]}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ranking of places with the most records, or a hint when there isn't
/// enough named data yet.
class _WorstPlaces extends StatelessWidget {
  const _WorstPlaces({required this.summary});

  final ReportSummary summary;

  @override
  Widget build(BuildContext context) {
    if (!summary.hasWorstPlaces) {
      return GlassCard(
        child: Row(
          children: [
            const Icon(Icons.leaderboard_outlined, color: AppColors.textMuted),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'A ranking appears once a place has 2 or more records. '
                'Name your records in the road log to group them by place.'
                '${summary.unnamedCount > 0 ? ' (${summary.unnamedCount} unnamed)' : ''}',
                style: const TextStyle(
                    color: AppColors.textSecondary, fontSize: 13, height: 1.4),
              ),
            ),
          ],
        ),
      );
    }

    final top = summary.worstPlaces.first.total;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        children: [
          for (final (i, place) in summary.worstPlaces.indexed) ...[
            if (i > 0) const Divider(),
            _PlaceRow(rank: i + 1, place: place, maxTotal: top),
          ],
          if (summary.unnamedCount > 0) ...[
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                '${summary.unnamedCount} record(s) without a place name '
                'are not ranked.',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.rank,
    required this.place,
    required this.maxTotal,
  });

  final int rank;
  final PlaceStats place;
  final int maxTotal;

  @override
  Widget build(BuildContext context) {
    final segments = [
      (IncidentType.pothole, place.potholes),
      (IncidentType.bump, place.bumps),
      (IncidentType.traffic, place.traffic),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text('#$rank',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: rank == 1 ? AppColors.pothole : AppColors.textMuted,
                )),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(place.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    Text('${place.total}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 8),
                // Bar length relative to the #1 place, split by type.
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: place.total / maxTotal,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: SizedBox(
                      height: 6,
                      child: Row(
                        children: [
                          for (final (type, count) in segments)
                            if (count > 0)
                              Expanded(
                                flex: count,
                                child: Container(color: type.color),
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
