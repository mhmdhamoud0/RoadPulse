import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../screens/alerts_screen.dart';
import '../screens/drive_mode_screen.dart';
import '../screens/home_screen.dart';
import '../screens/road_log_screen.dart';
import '../utils/app_theme.dart';

/// The main frame of the app: four tabs with a floating glass navigation
/// bar on top.
///
/// Report Traffic and Export Report are not tabs; they open on top of a
/// tab with `Navigator.push` because they are short, focused tasks.
class AppNavigation extends StatefulWidget {
  const AppNavigation({super.key});

  @override
  State<AppNavigation> createState() => _AppNavigationState();
}

class _AppNavigationState extends State<AppNavigation>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;

  /// Replays from 0 → 1 each time you switch tabs, making the new tab fade
  /// in and rise a few pixels. Starts at 1 so the first tab shows at once.
  late final _tabAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );

  late final _fade = _tabAnimation.drive(CurveTween(curve: Curves.easeOut));
  late final _rise = _tabAnimation.drive(
    Tween(begin: const Offset(0, 0.015), end: Offset.zero)
        .chain(CurveTween(curve: Curves.easeOutCubic)),
  );

  @override
  void dispose() {
    _tabAnimation.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    if (index == _currentIndex) return;
    setState(() => _currentIndex = index);
    _tabAnimation.forward(from: 0);
  }

  // `IndexedStack` keeps every tab alive while it is hidden. That matters
  // for Drive Mode: detection keeps running when you switch to the map.
  static const _tabs = <Widget>[
    HomeScreen(),
    DriveModeScreen(),
    AlertsScreen(),
    RoadLogScreen(),
  ];

  static const _items = [
    (icon: Icons.map_outlined, activeIcon: Icons.map_rounded, label: 'Map'),
    (icon: Icons.speed_outlined, activeIcon: Icons.speed_rounded, label: 'Drive'),
    (
      icon: Icons.notifications_none_rounded,
      activeIcon: Icons.notifications_rounded,
      label: 'Alerts'
    ),
    (icon: Icons.list_alt_outlined, activeIcon: Icons.list_alt_rounded, label: 'Log'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // The bar floats *over* the pages (a Stack), so the map runs all the
      // way to the bottom of the screen behind it.
      body: Stack(
        children: [
          FadeTransition(
            opacity: _fade,
            child: SlideTransition(
              position: _rise,
              child: IndexedStack(index: _currentIndex, children: _tabs),
            ),
          ),
          Positioned(
            left: AppSpacing.md,
            right: AppSpacing.md,
            bottom: AppSpacing.md,
            child: SafeArea(top: false, child: _buildBar()),
          ),
        ],
      ),
    );
  }

  Widget _buildBar() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: 68,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: AppColors.glassStrong,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: AppColors.glassBorder),
          ),
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: _NavItem(
                    icon: _items[i].icon,
                    activeIcon: _items[i].activeIcon,
                    label: _items[i].label,
                    selected: i == _currentIndex,
                    onTap: () => _selectTab(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.accent : AppColors.textSecondary;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // AnimatedContainer smoothly animates the highlight when you switch.
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? activeIcon : icon,
                color: color,
                size: 24,
                shadows: selected
                    ? [Shadow(color: AppColors.accent.withValues(alpha: 0.4), blurRadius: 12)]
                    : null,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                    color: color, fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
