import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../models/road_incident.dart';
import '../services/incident_service.dart';
import '../services/location_service.dart';
import '../utils/app_theme.dart';
import '../utils/place_name.dart';
import '../widgets/reusable_components.dart';

/// Screen 3 — Report Traffic: name the place, pick how bad it is, save.
/// Shared with nearby drivers, without your identity, when the database is
/// connected. Otherwise it stays on this phone.
class ReportTrafficScreen extends StatefulWidget {
  const ReportTrafficScreen({super.key});

  @override
  State<ReportTrafficScreen> createState() => _ReportTrafficScreenState();
}

class _ReportTrafficScreenState extends State<ReportTrafficScreen> {
  final _placeController = TextEditingController();
  Position? _position;
  bool _locating = true;
  TrafficSeverity? _severity;

  bool get _canSubmit =>
      _severity != null && cleanPlaceName(_placeController.text) != null;

  @override
  void initState() {
    super.initState();
    _findLocation();
  }

  @override
  void dispose() {
    _placeController.dispose(); // Controllers must be released.
    super.dispose();
  }

  /// Grabs the GPS position silently; it is only used to pin the report on
  /// the map. The user sees the place name they typed, not coordinates.
  Future<void> _findLocation() async {
    setState(() => _locating = true);
    final position = await LocationService.instance.getCurrentPosition();
    // The user may have left the screen while we waited for the GPS.
    if (!mounted) return;
    setState(() {
      _position = position;
      _locating = false;
    });
  }

  void _submit() {
    final service = IncidentService.instance;
    final position = _position;
    final speed = position?.speed;
    final place = cleanPlaceName(_placeController.text) ?? '';

    service.add(RoadIncident(
      id: service.newId(),
      type: IncidentType.traffic,
      timestamp: DateTime.now(),
      source: IncidentSource.manual,
      severity: _severity,
      placeName: place,
      latitude: position?.latitude,
      longitude: position?.longitude,
      speedKmh: (speed != null && speed >= 0) ? speed * 3.6 : null,
    ));

    // The SnackBar belongs to the app-wide messenger, so it stays visible
    // after this screen closes.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${_severity!.label} traffic on $place saved')),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      title: 'Report traffic',
      subtitle: IncidentService.instance.isConnected
          ? 'Nearby drivers will see it, but not who sent it'
          : 'Saved on this device only',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.lg),
        children: [
          const SectionHeader(title: 'Where are you?'),
          TextField(
            controller: _placeController,
            maxLength: maxPlaceNameLength,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            decoration: const InputDecoration(
              hintText: 'Road or place name, e.g. Hamra Street',
              counterText: '', // Hide the "0/80" counter.
              prefixIcon: Icon(Icons.place_rounded, color: AppColors.accent),
            ),
            // Rebuild so the Save button enables/disables as you type.
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.sm + 2),
          _MapPinStatus(
            locating: _locating,
            hasPosition: _position != null,
            onRetry: _findLocation,
          ),
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader(title: 'How bad is it?'),
          for (final severity in TrafficSeverity.values) ...[
            _SeverityOption(
              severity: severity,
              selected: _severity == severity,
              onTap: () => setState(() => _severity = severity),
            ),
            const SizedBox(height: AppSpacing.sm + 2),
          ],
        ],
      ),
      bottomBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: _canSubmit
                  ? glow(AppColors.accent, strength: 0.35, blur: 26)
                  : null,
            ),
            child: FilledButton(
              // null onPressed = disabled until name + severity are given.
              onPressed: _canSubmit ? _submit : null,
              child: const Text('Save report'),
            ),
          ),
        ),
      ),
    );
  }
}

/// One line under the name field saying whether a map pin will be added.
class _MapPinStatus extends StatelessWidget {
  const _MapPinStatus({
    required this.locating,
    required this.hasPosition,
    required this.onRetry,
  });

  final bool locating;
  final bool hasPosition;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final Widget icon;
    final String text;
    if (locating) {
      icon = const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2));
      text = 'Finding your position for the map pin…';
    } else if (hasPosition) {
      icon = const Icon(Icons.check_circle_rounded,
          size: 16, color: AppColors.accent);
      text = 'Map pin will be added at your position';
    } else {
      icon =
          const Icon(Icons.location_off_rounded, size: 16, color: AppColors.bump);
      text = 'No GPS: saved without a map pin';
    }

    return Row(
      children: [
        const SizedBox(width: 4),
        icon,
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(text,
              style:
                  const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        ),
        if (!locating && !hasPosition)
          TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    );
  }
}

/// One selectable severity card with level bars.
class _SeverityOption extends StatelessWidget {
  const _SeverityOption({
    required this.severity,
    required this.selected,
    required this.onTap,
  });

  final TrafficSeverity severity;
  final bool selected;
  final VoidCallback onTap;

  String get _description => switch (severity) {
        TrafficSeverity.slow => 'Moving, but well below normal speed',
        TrafficSeverity.heavy => 'Stop-and-go traffic',
        TrafficSeverity.blocked => 'Not moving at all',
      };

  // Each level gets warmer: blue → amber → red.
  Color get _color => switch (severity) {
        TrafficSeverity.slow => AppColors.traffic,
        TrafficSeverity.heavy => AppColors.bump,
        TrafficSeverity.blocked => AppColors.pothole,
      };

  // More filled bars = worse traffic.
  int get _level => severity.index + 1;

  @override
  Widget build(BuildContext context) {
    final color = _color;
    return GlassCard(
      onTap: onTap,
      borderColor: selected ? color : null,
      glowColor: selected ? color : null,
      color: selected ? color.withValues(alpha: 0.08) : null,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          // Three bars showing the severity level.
          SizedBox(
            width: 30,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 1; i <= 3; i++)
                  Container(
                    width: 6,
                    height: 8.0 + i * 7,
                    margin: const EdgeInsets.only(right: 3),
                    decoration: BoxDecoration(
                      color: i <= _level ? color : AppColors.glassBorder,
                      borderRadius: BorderRadius.circular(3),
                      boxShadow: i <= _level && selected
                          ? glow(color, strength: 0.4, blur: 8)
                          : null,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(severity.label,
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 2),
                Text(_description,
                    style: const TextStyle(color: AppColors.textSecondary)),
              ],
            ),
          ),
          AnimatedScale(
            scale: selected ? 1 : 0.85,
            duration: const Duration(milliseconds: 150),
            child: Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_off_rounded,
              color: selected ? color : AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
