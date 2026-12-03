import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/incident_service.dart';
import '../services/location_service.dart';
import '../services/sensor_service.dart';
import '../utils/app_constants.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/incident_card.dart';
import '../widgets/incident_details_sheet.dart';
import '../widgets/location_banner.dart';
import '../widgets/reusable_components.dart';
import 'report_traffic_screen.dart';

/// Screen 2 — Drive Mode: live speed, live road-shock meter and automatic
/// bump detection from the phone's real accelerometer + GPS.
class DriveModeScreen extends StatefulWidget {
  const DriveModeScreen({super.key});

  @override
  State<DriveModeScreen> createState() => _DriveModeScreenState();
}

class _DriveModeScreenState extends State<DriveModeScreen> {
  final _sensor = SensorService.instance;

  /// Ticks once per second while driving so the drive timer updates.
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _sensor.addListener(_syncClock);
  }

  @override
  void dispose() {
    _sensor.removeListener(_syncClock);
    _clock?.cancel();
    super.dispose();
  }

  /// Start the 1-second clock when a drive starts, stop it when it ends.
  void _syncClock() {
    if (_sensor.isRunning && _clock == null) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!_sensor.isRunning && _clock != null) {
      _clock!.cancel();
      _clock = null;
    }
  }

  void _markPothole() {
    _sensor.markPothole();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Pothole saved. Add the place name later in the log.')),
    );
  }

  void _openReportTraffic() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ReportTrafficScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_sensor, LocationService.instance]),
      builder: (context, _) {
        final running = _sensor.isRunning;
        final detecting = running && _sensor.sensorAvailable;
        return PageScaffold(
          title: 'Drive mode',
          subtitle: !running
              ? 'Start a drive to detect bumps'
              : detecting
                  ? 'Detecting bumps automatically'
                  : 'Drive on · no motion sensor on this device',
          body: ListView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs,
                AppSpacing.md, AppSpacing.navClearance),
            children: [
              const LocationBanner(),
              if (!_sensor.sensorAvailable) ...[
                const _SensorUnavailableCard(),
                const SizedBox(height: AppSpacing.md),
              ],
              _SpeedCard(
                speedKmh: LocationService.instance.speedKmh,
                running: running,
                detecting: detecting,
              ),
              const SizedBox(height: AppSpacing.md),
              _StartStopButton(
                running: running,
                onPressed: running ? _sensor.stop : _sensor.start,
              ),
              const SizedBox(height: AppSpacing.sm + 2),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _markPothole,
                      icon: const Icon(Icons.warning_amber_rounded,
                          color: AppColors.pothole),
                      label: const Text('Mark pothole'),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm + 2),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _openReportTraffic,
                      icon: const Icon(Icons.traffic_rounded,
                          color: AppColors.traffic),
                      label: const Text('Traffic'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              const SectionHeader(title: 'This drive'),
              Row(
                children: [
                  Expanded(
                    child: StatTile(
                      value: '${_sensor.sessionBumps}',
                      label: 'Bumps detected',
                      color: AppColors.bump,
                      icon: Icons.vibration_rounded,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm + 2),
                  Expanded(
                    child: StatTile(
                      value: _driveTime(),
                      label: 'Drive time',
                      icon: Icons.timer_outlined,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              _ShockMeter(
                shock: _sensor.liveShock,
                active: detecting,
                ignoredWhileSlow: _sensor.ignoredWhileSlow,
              ),
              const SizedBox(height: AppSpacing.lg),
              const SectionHeader(title: 'Last recorded'),
              _LastDetection(incidentId: _sensor.lastIncidentId),
              const SizedBox(height: AppSpacing.lg),
              _TestModeTile(
                enabled: !_sensor.requireMovement,
                onChanged: (testMode) => _sensor.setRequireMovement(!testMode),
              ),
            ],
          ),
        );
      },
    );
  }

  String _driveTime() {
    final start = _sensor.sessionStart;
    if (!_sensor.isRunning || start == null) return '00:00';
    return Formatters.duration(DateTime.now().difference(start));
  }
}

// =======================================================================
// Speed gauge
// =======================================================================

class _SpeedCard extends StatelessWidget {
  const _SpeedCard({
    required this.speedKmh,
    required this.running,
    required this.detecting,
  });

  final double? speedKmh;
  final bool running;

  /// Running *and* the motion sensor is sending data.
  final bool detecting;

  @override
  Widget build(BuildContext context) {
    final speed = speedKmh;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.md),
      child: Column(
        children: [
          SizedBox(
            height: 200,
            width: 240,
            // TweenAnimationBuilder animates the needle smoothly from the
            // old speed to the new one whenever `speed` changes.
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: speed ?? 0),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              builder: (context, animatedSpeed, _) => CustomPaint(
                painter: _GaugePainter(
                  fraction: (animatedSpeed / _GaugePainter.maxSpeed).clamp(0, 1),
                  active: speed != null,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 18),
                      Text(
                        speed == null ? '—' : '${animatedSpeed.round()}',
                        style: const TextStyle(
                          fontSize: 64,
                          height: 1,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -2,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const Text('km/h',
                          style: TextStyle(
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          StatusPill(
            label: detecting
                ? 'Detection on'
                : running
                    ? 'Drive on · no motion sensor'
                    : (speed == null ? 'Waiting for GPS speed' : 'Detection off'),
            color: detecting
                ? AppColors.accent
                : running
                    ? AppColors.bump
                    : AppColors.textSecondary,
          ),
        ],
      ),
    );
  }
}

/// Draws the speedometer arc by hand on a Canvas.
///
/// The arc spans 240°: it starts at the bottom-left (150°) and sweeps
/// clockwise to the bottom-right. Angles in Flutter are in radians,
/// measured clockwise from the 3 o'clock position.
class _GaugePainter extends CustomPainter {
  _GaugePainter({required this.fraction, required this.active});

  static const maxSpeed = 140.0;
  static const _startAngle = 150 * math.pi / 180;
  static const _sweepAngle = 240 * math.pi / 180;

  /// How much of the arc to fill (0 → 1).
  final double fraction;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.56);
    final radius = math.min(size.width, size.height * 1.15) / 2 - 10;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Background track.
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round
      ..color = AppColors.glassBorder;
    canvas.drawArc(rect, _startAngle, _sweepAngle, false, track);

    // Small tick marks every 20 km/h.
    final tick = Paint()
      ..color = AppColors.textMuted
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var kmh = 0; kmh <= maxSpeed; kmh += 20) {
      final angle = _startAngle + _sweepAngle * (kmh / maxSpeed);
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(center + direction * (radius - 22),
          center + direction * (radius - 16), tick);
    }

    if (!active || fraction <= 0) return;

    // Soft glow under the value arc (a blurred copy of it).
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round
      ..color = AppColors.accent.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    canvas.drawArc(rect, _startAngle, _sweepAngle * fraction, false, glowPaint);

    // The value arc itself.
    final value = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round
      ..color = AppColors.accent;
    canvas.drawArc(rect, _startAngle, _sweepAngle * fraction, false, value);
  }

  // Only repaint when the numbers actually changed.
  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.fraction != fraction || old.active != active;
}

// =======================================================================
// Controls
// =======================================================================

class _StartStopButton extends StatelessWidget {
  const _StartStopButton({required this.running, required this.onPressed});

  final bool running;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = running ? AppColors.danger : AppColors.accent;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: glow(color, strength: 0.3, blur: 24),
      ),
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: running ? Colors.white : AppColors.onAccent,
          minimumSize: const Size(double.infinity, 56),
        ),
        icon: Icon(running ? Icons.stop_rounded : Icons.play_arrow_rounded),
        label: Text(running ? 'Stop drive' : 'Start drive'),
      ),
    );
  }
}

class _TestModeTile extends StatelessWidget {
  const _TestModeTile({required this.enabled, required this.onChanged});

  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          const Icon(Icons.science_outlined, color: AppColors.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Detect while stopped',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  'For testing: counts real jolts below '
                  '${AppConstants.minDetectionSpeedKmh.round()} km/h too.',
                  style: const TextStyle(
                      color: AppColors.textSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
          Switch(value: enabled, onChanged: onChanged),
        ],
      ),
    );
  }
}

// =======================================================================
// Live data
// =======================================================================

/// Horizontal bar showing the current up/down jolt from the real sensor,
/// with a marker at the detection threshold.
class _ShockMeter extends StatelessWidget {
  const _ShockMeter({
    required this.shock,
    required this.active,
    required this.ignoredWhileSlow,
  });

  final double shock;
  final bool active;
  final int ignoredWhileSlow;

  // The bar's full width represents 1.6 × the threshold.
  static const _scale = AppConstants.bumpThreshold * 1.6;

  @override
  Widget build(BuildContext context) {
    final fraction = active ? (shock / _scale).clamp(0.0, 1.0) : 0.0;
    const thresholdAt = AppConstants.bumpThreshold / _scale;
    final color = shock >= AppConstants.bumpThreshold
        ? AppColors.pothole
        : shock >= AppConstants.bumpThreshold * 0.6
            ? AppColors.bump
            : AppColors.accent;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Road shock', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              Text(
                active ? '${shock.toStringAsFixed(1)} m/s²' : 'Off',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // LayoutBuilder tells us the available width, so we can place
          // the fill and the threshold marker as fractions of it.
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return SizedBox(
                height: 18,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 8,
                      decoration: BoxDecoration(
                        color: AppColors.glassBorder,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 100),
                      height: 8,
                      width: width * fraction,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(99),
                        boxShadow: glow(color, strength: 0.4, blur: 10),
                      ),
                    ),
                    Positioned(
                      left: width * thresholdAt - 1,
                      child: Container(
                        width: 2,
                        height: 18,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            ignoredWhileSlow > 0
                ? 'Line = bump threshold. $ignoredWhileSlow jolt(s) ignored '
                    'below ${AppConstants.minDetectionSpeedKmh.round()} km/h.'
                : 'Line = bump threshold. Live data from the motion sensor.',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// The latest incident recorded in this drive, with a smooth swap
/// animation when a new one arrives.
class _LastDetection extends StatelessWidget {
  const _LastDetection({required this.incidentId});

  final String? incidentId;

  @override
  Widget build(BuildContext context) {
    final id = incidentId;
    final incident = id == null ? null : IncidentService.instance.byId(id);

    // AnimatedSwitcher cross-fades + scales between children whenever the
    // child's key changes (here: a new incident id).
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.0).animate(animation),
          child: child,
        ),
      ),
      child: incident == null
          ? GlassCard(
              key: const ValueKey('none'),
              child: Row(
                children: const [
                  Icon(Icons.hourglass_empty_rounded,
                      color: AppColors.textMuted),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text('Nothing recorded yet in this drive.',
                        style: TextStyle(color: AppColors.textSecondary)),
                  ),
                ],
              ),
            )
          : IncidentCard(
              key: ValueKey(incident.id),
              incident: incident,
              onTap: () => showIncidentDetails(context, incident.id),
            ),
    );
  }
}

class _SensorUnavailableCard extends StatelessWidget {
  const _SensorUnavailableCard();

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      borderColor: AppColors.bump.withValues(alpha: 0.4),
      child: const Row(
        children: [
          Icon(Icons.sensors_off_rounded, color: AppColors.bump),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'This device has no motion sensor (e.g. a laptop), so bumps '
              'cannot be detected automatically here; use an Android phone '
              'for that. The drive keeps running: you can still mark '
              'potholes and report traffic.',
              style: TextStyle(fontSize: 13, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
