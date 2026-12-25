import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/road_incident.dart';
import '../services/incident_service.dart';
import '../services/location_service.dart';
import '../utils/app_constants.dart';
import '../utils/app_theme.dart';
import '../widgets/incident_details_sheet.dart';
import '../widgets/location_banner.dart';
import '../widgets/reusable_components.dart';
import 'report_traffic_screen.dart';

/// Screen 1 — Home Map: every recorded incident as a pin, plus a dot for
/// your current position.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

// `TickerProviderStateMixin` gives this State a "ticker" (a callback on
// every screen frame), which AnimationControllers need to run.
class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  // Lets us move the map from code (zoom buttons, "my location").
  final _mapController = MapController();
  final _location = LocationService.instance;
  bool _centeredOnUser = false;

  /// Which map look is showing; the layers button switches it.
  _MapStyle _style = _MapStyle.color;

  /// Drives the current glide animation (null when none is running).
  AnimationController? _moveAnimation;

  @override
  void initState() {
    super.initState();
    // Ask for permission and start following the GPS once, when the app
    // opens. Drive Mode reuses the same position stream.
    _location.startTracking();
    _location.addListener(_centerOnFirstFix);
  }

  @override
  void dispose() {
    _location.removeListener(_centerOnFirstFix);
    _moveAnimation?.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Map movement
  // ---------------------------------------------------------------------

  /// Glides the map from where it is now to [target] at [zoom].
  ///
  /// An AnimationController counts from 0 to 1 over 500 ms. On every frame
  /// we compute the in-between position with Tweens ("begin → end" ranges)
  /// and move the map there, which looks like a smooth flight.
  void _animateTo(LatLng target, double zoom) {
    final camera = _mapController.camera;
    final endZoom = zoom.clamp(AppConstants.minMapZoom, AppConstants.maxMapZoom);

    final latTween = Tween(begin: camera.center.latitude, end: target.latitude);
    final lngTween = Tween(begin: camera.center.longitude, end: target.longitude);
    final zoomTween = Tween(begin: camera.zoom, end: endZoom);

    _moveAnimation?.dispose(); // Stop any glide already in progress.
    final controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _moveAnimation = controller;

    // easeInOutCubic: starts slow, speeds up, then settles gently.
    final curve =
        CurvedAnimation(parent: controller, curve: Curves.easeInOutCubic);
    controller.addListener(() {
      _mapController.move(
        LatLng(latTween.evaluate(curve), lngTween.evaluate(curve)),
        zoomTween.evaluate(curve),
      );
    });
    controller.forward();
  }

  void _zoomBy(double delta) {
    final camera = _mapController.camera;
    _animateTo(camera.center, camera.zoom + delta);
  }

  /// Jump to the user the first time we get a real GPS fix.
  void _centerOnFirstFix() {
    if (_centeredOnUser || _location.lastPosition == null) return;
    _centeredOnUser = true;
    _recenter();
  }

  void _recenter() {
    final position = _location.lastPosition;
    if (position == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Waiting for a GPS fix…')),
      );
      return;
    }
    _animateTo(
      LatLng(position.latitude, position.longitude),
      AppConstants.userMapZoom,
    );
  }

  void _setStyle(_MapStyle style) => setState(() => _style = style);

  void _openReportTraffic() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ReportTrafficScreen()),
    );
  }

  // ---------------------------------------------------------------------
  // Layout
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final isSatellite = _style == _MapStyle.satellite;

    return Scaffold(
      body: Stack(
        children: [
          // ---- The map itself ----
          FlutterMap(
            mapController: _mapController,
            options: const MapOptions(
              initialCenter: LatLng(
                AppConstants.defaultMapLatitude,
                AppConstants.defaultMapLongitude,
              ),
              initialZoom: AppConstants.defaultMapZoom,
              minZoom: AppConstants.minMapZoom,
              maxZoom: AppConstants.maxMapZoom,
              backgroundColor: AppColors.background,
              // Allow drag, pinch and double-tap, but not rotation:
              // `&` with `~rotate` removes that one gesture from "all".
              interactionOptions: InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
            ),
            children: [
              TileLayer(
                // A new key forces the tiles to redraw when the style changes.
                key: ValueKey(_style),
                urlTemplate: isSatellite
                    // MapTiler "hybrid": satellite photos + road names.
                    // `256` asks for standard-size tiles.
                    ? 'https://api.maptiler.com/maps/hybrid/256/{z}/{x}/{y}.jpg'
                        '?key=${AppConstants.mapTilerKey}'
                    : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: AppConstants.mapUserAgent,
                tileBuilder: switch (_style) {
                  _MapStyle.color => _softColorTileBuilder,
                  _MapStyle.dark => _navyTileBuilder,
                  _MapStyle.satellite => null, // Real photos: no filter.
                },
              ),
              // Rebuild only the markers when data or position changes.
              ListenableBuilder(
                listenable:
                    Listenable.merge([IncidentService.instance, _location]),
                builder: (context, _) => MarkerLayer(markers: _buildMarkers()),
              ),
            ],
          ),

          // ---- Soft fades so the map blends into the header and nav bar.
          // IgnorePointer lets touches pass through to the map. ----
          IgnorePointer(
            child: _EdgeFades(strength: switch (_style) {
              _MapStyle.color => 0.45,
              _MapStyle.dark => 0.85,
              _MapStyle.satellite => 0.6,
            }),
          ),

          // ---- Style, zoom and my-location controls, right side ----
          Align(
            alignment: const Alignment(1, 0.1),
            child: Padding(
              padding: const EdgeInsets.only(right: AppSpacing.md),
              child: _MapControls(
                style: _style,
                onStyleSelected: _setStyle,
                onZoomIn: () => _zoomBy(1),
                onZoomOut: () => _zoomBy(-1),
                onRecenter: _recenter,
              ),
            ),
          ),

          // ---- Header + warnings on top of the map ----
          const SafeArea(
            child: Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _MapHeader(),
                  SizedBox(height: AppSpacing.sm),
                  LocationBanner(),
                ],
              ),
            ),
          ),

          // ---- Bottom row, above the floating navigation bar ----
          Positioned(
            right: AppSpacing.md,
            left: AppSpacing.md,
            bottom: AppSpacing.navClearance - 8,
            child: SafeArea(
              top: false,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _Attribution(
                    text: isSatellite
                        ? '© MapTiler © OpenStreetMap contributors'
                        : '© OpenStreetMap contributors',
                  ),
                  const Spacer(),
                  _StuckButton(onPressed: _openReportTraffic),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Marker> _buildMarkers() {
    final incidents =
        IncidentService.instance.visible.where((i) => i.hasLocation).toList();
    // Yours come first, newest first, so the first one gets the pulse.
    final newestId = incidents.isEmpty ? null : incidents.first.id;

    final markers = <Marker>[
      // Draw oldest first so newer pins sit on top when they overlap.
      for (final incident in incidents.reversed)
        Marker(
          point: LatLng(incident.latitude!, incident.longitude!),
          width: 56,
          height: 64,
          // The pin's tip (bottom center of the widget) touches the spot.
          alignment: Alignment.topCenter,
          child: GestureDetector(
            onTap: () => showIncidentDetails(context, incident.id),
            child: _IncidentPin(
              type: incident.type,
              pulse: incident.id == newestId,
            ),
          ),
        ),
    ];

    final position = _location.lastPosition;
    if (position != null) {
      markers.add(Marker(
        point: LatLng(position.latitude, position.longitude),
        width: 36,
        height: 36,
        child: const _UserDot(),
      ));
    }
    return markers;
  }
}

// =======================================================================
// Map styles
// =======================================================================

/// The map looks. An "enhanced enum": each value carries its own label
/// and icon, used by the layers menu.
enum _MapStyle {
  color('Color', Icons.palette_outlined),
  dark('Dark', Icons.dark_mode_outlined),
  satellite('Satellite', Icons.satellite_alt_outlined);

  const _MapStyle(this.label, this.icon);

  final String label;
  final IconData icon;

  /// Satellite only appears when a MapTiler key was provided.
  static List<_MapStyle> get available => [
        color,
        dark,
        if (AppConstants.hasSatellite) satellite,
      ];
}

/// How a ColorFilter.matrix works: each row computes one output channel,
///   out = r*R + g*G + b*B + a*A + offset   (rows: red, green, blue, alpha)

/// Color style: keeps the map colorful but ~15% dimmer and slightly less
/// saturated, so it doesn't glare next to the dark UI.
/// Raise the diagonal numbers (0.78 / 0.83 / 0.77) for a brighter map.
const _softColorMatrix = <double>[
  0.78, 0.06, 0.01, 0, 4, // red   (+4: a hint of warmth)
  0.02, 0.83, 0.01, 0, 0, // green
  0.02, 0.06, 0.77, 0, 0, // blue
  0, 0, 0, 1, 0, // alpha unchanged
];

/// Dark style: takes each pixel's brightness, flips it (light land → dark,
/// black labels → light) and adds a slight blue tint.
/// Tweak the last number of each row to change the tint.
const _navyMapMatrix = <double>[
  -0.13, -0.43, -0.04, 0, 172, // red
  -0.13, -0.43, -0.04, 0, 178, // green
  -0.12, -0.40, -0.04, 0, 190, // blue (a little brighter → navy)
  0, 0, 0, 1, 0, // alpha unchanged
];

Widget _softColorTileBuilder(
        BuildContext context, Widget tileWidget, TileImage tile) =>
    ColorFiltered(
      colorFilter: const ColorFilter.matrix(_softColorMatrix),
      child: tileWidget,
    );

Widget _navyTileBuilder(BuildContext context, Widget tileWidget, TileImage tile) =>
    ColorFiltered(
      colorFilter: const ColorFilter.matrix(_navyMapMatrix),
      child: tileWidget,
    );

// =======================================================================
// Overlays
// =======================================================================

/// Dark gradients at the top and bottom edges of the map.
class _EdgeFades extends StatelessWidget {
  const _EdgeFades({required this.strength});

  /// How dark the edge is (0 = invisible, 1 = solid).
  final double strength;

  @override
  Widget build(BuildContext context) {
    Widget fade(Alignment from) => Container(
          height: 150,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: from,
              end: -from, // The opposite edge.
              colors: [
                AppColors.background.withValues(alpha: strength),
                AppColors.background.withValues(alpha: 0),
              ],
            ),
          ),
        );

    return Column(
      children: [
        fade(Alignment.topCenter),
        const Spacer(),
        fade(Alignment.bottomCenter),
      ],
    );
  }
}

/// Slim one-line header: logo · count per type · GPS status.
/// The colored icons + numbers double as the map legend.
class _MapHeader extends StatelessWidget {
  const _MapHeader();

  @override
  Widget build(BuildContext context) {
    final service = IncidentService.instance;
    final location = LocationService.instance;

    return GlassCard(
      blur: true,
      radius: 18,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: ListenableBuilder(
        listenable: Listenable.merge([service, location]),
        builder: (context, _) => Row(
          children: [
            Icon(Icons.graphic_eq_rounded,
                size: 22,
                color: AppColors.accent,
                shadows: [
                  Shadow(
                      color: AppColors.accent.withValues(alpha: 0.45),
                      blurRadius: 12),
                ]),
            const SizedBox(width: 6),
            const Text(
              AppConstants.appName,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const Spacer(),
            for (final type in IncidentType.values)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Tooltip(
                  message: type.pluralLabel,
                  child: Row(
                    children: [
                      Icon(type.icon, size: 15, color: type.color),
                      const SizedBox(width: 3),
                      Text(
                        '${service.countOf(type)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            _gpsPill(location),
          ],
        ),
      ),
    );
  }

  Widget _gpsPill(LocationService location) {
    if (location.lastPosition != null) {
      return const StatusPill(label: 'GPS', color: AppColors.accent);
    }
    if (location.status == LocationStatus.granted ||
        location.status == LocationStatus.unknown) {
      return const StatusPill(label: 'GPS', color: AppColors.bump);
    }
    return const StatusPill(label: 'GPS', color: AppColors.danger);
  }
}

/// Glass column: map style, zoom in, zoom out, my location.
class _MapControls extends StatelessWidget {
  const _MapControls({
    required this.style,
    required this.onStyleSelected,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onRecenter,
  });

  final _MapStyle style;
  final ValueChanged<_MapStyle> onStyleSelected;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onRecenter;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      blur: true,
      radius: 18,
      padding: const EdgeInsets.all(4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StyleMenu(current: style, onSelected: onStyleSelected),
          const SizedBox(height: 6),
          _ControlButton(icon: Icons.add_rounded, tooltip: 'Zoom in', onTap: onZoomIn),
          const _ControlDivider(),
          _ControlButton(
              icon: Icons.remove_rounded, tooltip: 'Zoom out', onTap: onZoomOut),
          const SizedBox(height: 6),
          _ControlButton(
            icon: Icons.my_location_rounded,
            tooltip: 'My location',
            onTap: onRecenter,
            highlighted: true,
          ),
        ],
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: highlighted
            ? AppColors.accent.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            width: 46,
            height: 46,
            child: Icon(icon,
                size: highlighted ? 22 : 24,
                color: highlighted ? AppColors.accent : AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

/// Layers button that opens a small menu of map styles (with a check on
/// the current one).
class _StyleMenu extends StatelessWidget {
  const _StyleMenu({required this.current, required this.onSelected});

  final _MapStyle current;
  final ValueChanged<_MapStyle> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_MapStyle>(
      tooltip: 'Map style',
      onSelected: onSelected,
      // Open to the left of the button, not on top of it.
      offset: const Offset(-150, 0),
      itemBuilder: (_) => [
        for (final style in _MapStyle.available)
          PopupMenuItem(
            value: style,
            child: Row(
              children: [
                Icon(style.icon,
                    size: 20,
                    color: style == current
                        ? AppColors.accent
                        : AppColors.textSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(style.label,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: style == current ? AppColors.accent : null,
                      )),
                ),
                if (style == current)
                  const Icon(Icons.check_rounded,
                      size: 18, color: AppColors.accent),
              ],
            ),
          ),
      ],
      child: const SizedBox(
        width: 46,
        height: 46,
        child: Icon(Icons.layers_outlined, color: AppColors.textPrimary),
      ),
    );
  }
}

class _ControlDivider extends StatelessWidget {
  const _ControlDivider();

  @override
  Widget build(BuildContext context) =>
      Container(width: 24, height: 1, color: AppColors.glassBorder);
}

/// The main call to action: a glowing neon pill.
class _StuckButton extends StatelessWidget {
  const _StuckButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: glow(AppColors.accent, strength: 0.35, blur: 24),
      ),
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
        icon: const Icon(Icons.traffic_rounded),
        label: const Text("I'm stuck"),
      ),
    );
  }
}

/// Map credit, required by OpenStreetMap's and MapTiler's terms.
class _Attribution extends StatelessWidget {
  const _Attribution({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.glassStrong,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text,
          style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
    );
  }
}

// =======================================================================
// Markers
// =======================================================================

/// Teardrop pin with the type's icon. The newest pin also pulses.
class _IncidentPin extends StatelessWidget {
  const _IncidentPin({required this.type, required this.pulse});

  final IncidentType type;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [
        // Expanding ring at the pin's tip (newest incident only).
        // A fixed-size box keeps the growing ring centered on the tip.
        if (pulse)
          Positioned(
            bottom: -10,
            child: SizedBox(
              width: 52,
              height: 24,
              child: Center(child: _PulseRing(color: type.color)),
            ),
          ),
        // Small shadow "on the ground" under the tip.
        Positioned(
          bottom: 0,
          child: Container(
            width: 14,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        // The teardrop: Material's map-pin icon in the type color...
        // (Its tip sits at 22/24 of the icon's height, so bottom: -2 puts
        // the tip right on the bottom edge of the marker.)
        Positioned(
          bottom: -2,
          child: Icon(
            Icons.location_on,
            size: 54,
            color: type.color,
            shadows: [
              Shadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 8),
            ],
          ),
        ),
        // ...with a white circle and the type icon centered on the round
        // head (head center = 9/24 of the icon's height).
        Positioned(
          top: 20,
          child: Container(
            width: 24,
            height: 24,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: Icon(type.icon, size: 16, color: type.color),
          ),
        ),
      ],
    );
  }
}

/// A ring that grows and fades out, forever.
class _PulseRing extends StatefulWidget {
  const _PulseRing({required this.color});

  final Color color;

  @override
  State<_PulseRing> createState() => _PulseRingState();
}

class _PulseRingState extends State<_PulseRing>
    with SingleTickerProviderStateMixin {
  // `..repeat()` starts the animation and loops it (0 → 1, 0 → 1, ...).
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value; // 0 → 1
        return Container(
          width: 12 + 40 * t, // grows from 12 to 52 px
          height: (12 + 40 * t) * 0.45, // flattened: lies "on the road"
          decoration: BoxDecoration(
            shape: BoxShape.rectangle,
            borderRadius: BorderRadius.circular(40),
            border: Border.all(
              color: widget.color.withValues(alpha: 1 - t), // fades out
              width: 2,
            ),
          ),
        );
      },
    );
  }
}

/// "You are here" dot with a glowing halo.
class _UserDot extends StatelessWidget {
  const _UserDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.18),
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.4)),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: AppColors.accent,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: glow(AppColors.accent, strength: 0.6, blur: 14),
        ),
      ),
    );
  }
}
