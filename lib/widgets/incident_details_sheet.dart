import 'package:flutter/material.dart';

import '../models/road_incident.dart';
import '../services/incident_service.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/place_name.dart';
import 'reusable_components.dart';

/// Opens a bottom sheet with every detail of one incident.
/// Used when tapping a map marker or a row in the Road Log.
void showIncidentDetails(BuildContext context, String incidentId) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _IncidentDetailsSheet(incidentId: incidentId),
  );
}

/// Dialog with a text field for the road/place name.
/// Returns the typed name, or null if the user cancelled.
Future<String?> showPlaceNameDialog(BuildContext context, {String? initial}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _PlaceNameDialog(initial: initial),
  );
}

class _IncidentDetailsSheet extends StatelessWidget {
  const _IncidentDetailsSheet({required this.incidentId});

  // We keep the id, not the object: after an edit the service holds a *new*
  // RoadIncident, so we look it up again on every rebuild.
  final String incidentId;

  Future<void> _editPlaceName(BuildContext context, RoadIncident incident) async {
    final name =
        await showPlaceNameDialog(context, initial: incident.placeName);
    if (name != null && name.trim().isNotEmpty) {
      IncidentService.instance.rename(incident.id, name);
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this record?'),
        content: const Text('It will be removed from your map and road log.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    Navigator.pop(context); // Close the sheet first...
    IncidentService.instance.remove(incidentId); // ...then remove the data.
  }

  @override
  Widget build(BuildContext context) {
    final service = IncidentService.instance;

    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final incident = service.byId(incidentId);
        if (incident == null) return const SizedBox(height: 120);

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(incident: incident),
                const SizedBox(height: AppSpacing.lg),
                GlassCard(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                  child: Column(children: _detailRows(context, incident)),
                ),
                if (incident.isMine &&
                    incident.type != IncidentType.traffic) ...[
                  const SizedBox(height: AppSpacing.lg),
                  const SectionHeader(title: 'What was it?'),
                  _TypeSelector(incident: incident),
                ],
                if (!incident.isMine) ...[
                  const SizedBox(height: AppSpacing.lg),
                  const SectionHeader(title: 'Still there?'),
                  _VoteButtons(incident: incident),
                ],
                if (incident.isMine) ...[
                  const SizedBox(height: AppSpacing.lg),
                  OutlinedButton.icon(
                    onPressed: () => _confirmDelete(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: BorderSide(
                          color: AppColors.danger.withValues(alpha: 0.4)),
                    ),
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Delete record'),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  /// Builds only the rows we actually have data for.
  List<Widget> _detailRows(BuildContext context, RoadIncident incident) {
    final severity = incident.severity;
    final intensity = incident.intensity;
    final speed = incident.speedKmh;
    return [
      _DetailRow(
        icon: Icons.place_rounded,
        label: 'Place',
        value: incident.hasPlaceName
            ? incident.placeName!
            : (incident.isMine ? 'Add a name' : 'Unnamed place'),
        valueColor: incident.hasPlaceName || !incident.isMine
            ? null
            : AppColors.accent,
        onTap: incident.isMine
            ? () => _editPlaceName(context, incident)
            : null,
      ),
      _DetailRow(
        icon: Icons.schedule_rounded,
        label: 'Time',
        value: incident.hasExactTime
            ? Formatters.dateTime(incident.timestamp)
            : Formatters.dayMonth(incident.timestamp),
      ),
      _DetailRow(
        icon: Icons.push_pin_outlined,
        label: 'Map pin',
        value: incident.hasLocation ? 'On the map' : 'No GPS at the time',
      ),
      if (severity != null)
        _DetailRow(
            icon: Icons.traffic_rounded, label: 'Severity', value: severity.label),
      if (intensity != null)
        _DetailRow(
          icon: Icons.vibration_rounded,
          label: 'Impact',
          value: '${intensity.toStringAsFixed(1)} m/s²',
        ),
      if (speed != null)
        _DetailRow(
          icon: Icons.speed_rounded,
          label: 'Speed',
          value: '${speed.round()} km/h',
        ),
    ];
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.incident});

  final RoadIncident incident;

  @override
  Widget build(BuildContext context) {
    final severity = incident.severity;
    return Row(
      children: [
        IncidentTypeBadge(type: incident.type, size: 58),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                severity != null
                    ? '${severity.label} traffic'
                    : incident.type.label,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 2),
              Text(
                !incident.isMine
                    ? 'Reported by another driver'
                    : incident.source == IncidentSource.sensor
                        ? 'Detected by motion sensor'
                        : 'Reported by you',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.textMuted),
            const SizedBox(width: 12),
            Text(label, style: const TextStyle(color: AppColors.textSecondary)),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w700, color: valueColor),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 6),
              const Icon(Icons.edit_rounded, size: 16, color: AppColors.textMuted),
            ],
          ],
        ),
      ),
    );
  }
}

/// Asks whether another driver's report is still there. Enough "gone" answers
/// hide it for everyone; "still there" keeps traffic visible longer.
class _VoteButtons extends StatefulWidget {
  const _VoteButtons({required this.incident});

  final RoadIncident incident;

  @override
  State<_VoteButtons> createState() => _VoteButtonsState();
}

class _VoteButtonsState extends State<_VoteButtons> {
  bool _sending = false;
  bool _failed = false;

  Future<void> _vote(bool stillThere) async {
    setState(() {
      _sending = true;
      _failed = false;
    });
    var failed = false;
    try {
      await IncidentService.instance
          .vote(widget.incident.id, stillThere: stillThere);
    } catch (_) {
      failed = true;
    }
    if (!mounted) return; // The sheet was closed meanwhile.
    setState(() {
      _sending = false;
      _failed = failed;
    });
  }

  @override
  Widget build(BuildContext context) {
    final incident = widget.incident;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
                value: true,
                label: Text('Still there'),
                icon: Icon(Icons.check_rounded)),
            ButtonSegment(
                value: false,
                label: Text('Gone'),
                icon: Icon(Icons.close_rounded)),
          ],
          selected: {?incident.myVote},
          emptySelectionAllowed: true,
          onSelectionChanged: _sending
              ? null
              // Tapping your current answer again gives an empty set.
              : (choice) {
                  if (choice.isNotEmpty) _vote(choice.first);
                },
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          _failed
              ? 'Your answer could not be sent. Please try again.'
              : '${incident.yesVotes} still there · ${incident.noVotes} gone',
          textAlign: TextAlign.center,
          style: TextStyle(
              fontSize: 13,
              color: _failed ? AppColors.danger : AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// Lets the user correct a sensor guess: Bump ↔ Pothole.
class _TypeSelector extends StatelessWidget {
  const _TypeSelector({required this.incident});

  final RoadIncident incident;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<IncidentType>(
      segments: [
        for (final type in [IncidentType.bump, IncidentType.pothole])
          ButtonSegment(value: type, label: Text(type.label), icon: Icon(type.icon)),
      ],
      selected: {incident.type},
      onSelectionChanged: (selection) => IncidentService.instance
          .changeType(incident.id, selection.first),
    );
  }
}

/// Stateful because it owns a TextEditingController, which must be
/// disposed when the dialog closes.
class _PlaceNameDialog extends StatefulWidget {
  const _PlaceNameDialog({this.initial});

  final String? initial;

  @override
  State<_PlaceNameDialog> createState() => _PlaceNameDialogState();
}

class _PlaceNameDialogState extends State<_PlaceNameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _controller.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Place name'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: maxPlaceNameLength,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
            hintText: 'e.g. Hamra Street', counterText: ''),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
