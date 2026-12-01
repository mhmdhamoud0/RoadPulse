import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../models/road_incident.dart';
import '../utils/app_theme.dart';

/// Frosted-glass card: the main building block of the app's look.
///
/// - [blur] turns on a real background blur (`BackdropFilter`). Use it for
///   cards floating over the map; it's skipped elsewhere because blurring
///   costs performance.
/// - [glowColor] adds a soft colored glow, e.g. for a selected option.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.onTap,
    this.blur = false,
    this.borderColor,
    this.glowColor,
    this.color,
    this.radius = AppSpacing.radius,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool blur;
  final Color? borderColor;
  final Color? glowColor;
  final Color? color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);

    Widget content = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: borderRadius,
        child: Padding(padding: padding, child: child),
      ),
    );

    if (blur) {
      content = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: content,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: color ?? (blur ? AppColors.glassStrong : AppColors.glass),
        borderRadius: borderRadius,
        border: Border.all(color: borderColor ?? AppColors.glassBorder),
        boxShadow: glowColor == null ? null : glow(glowColor!, strength: 0.25),
      ),
      // Clip so the blur and the tap ripple stay inside the rounded corners.
      child: ClipRRect(borderRadius: borderRadius, child: content),
    );
  }
}

/// Standard page layout for the list-style screens: a soft accent glow in
/// the background, a large title, an optional subtitle and actions.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.actions = const [],
    this.bottomBar,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget body;
  final Widget? bottomBar;

  @override
  Widget build(BuildContext context) {
    // Show a back arrow only on pushed screens (Report Traffic, Export).
    final canGoBack = Navigator.of(context).canPop();

    return Scaffold(
      bottomNavigationBar: bottomBar,
      body: DecoratedBox(
        // One subtle glow in the top-left corner gives depth without
        // turning into a heavy gradient.
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-1.1, -1.2),
            radius: 1.3,
            colors: [
              AppColors.accent.withValues(alpha: 0.09),
              AppColors.background.withValues(alpha: 0),
            ],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
                child: Row(
                  children: [
                    if (canGoBack) ...[
                      _CircleIconButton(
                        icon: Icons.arrow_back_rounded,
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: AppSpacing.md),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: canGoBack
                                ? Theme.of(context).textTheme.headlineMedium
                                : Theme.of(context).textTheme.headlineLarge,
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 2),
                            Text(subtitle!,
                                style: const TextStyle(
                                    color: AppColors.textSecondary)),
                          ],
                        ],
                      ),
                    ),
                    ...actions,
                  ],
                ),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round glass icon button used in page headers and on the map.
class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    required this.icon,
    required this.onPressed,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? '',
      child: GlassCard(
        onTap: onPressed,
        padding: const EdgeInsets.all(10),
        radius: 14,
        child: Icon(icon, size: 22),
      ),
    );
  }
}

/// Public version of the round glass button (e.g. the Export action).
class HeaderIconButton extends StatelessWidget {
  const HeaderIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: AppSpacing.sm),
        child: _CircleIconButton(
            icon: icon, onPressed: onPressed, tooltip: tooltip),
      );
}

/// Colored rounded square with the incident's icon and a soft glow.
/// Used in cards and the details sheet so each type always looks the same.
class IncidentTypeBadge extends StatelessWidget {
  const IncidentTypeBadge({super.key, required this.type, this.size = 46});

  final IncidentType type;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: type.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(color: type.color.withValues(alpha: 0.35)),
        boxShadow: glow(type.color, strength: 0.18, blur: 16),
      ),
      child: Icon(type.icon, color: type.color, size: size * 0.5),
    );
  }
}

/// Small uppercase label above a group of content.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm + 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.6,
                color: AppColors.textMuted,
              ),
            ),
          ),
          // `?trailing` adds the widget only if it isn't null.
          ?trailing,
        ],
      ),
    );
  }
}

/// Big glowing number with a label, e.g. "23 / Bumps".
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.value,
    required this.label,
    this.color = AppColors.accent,
    this.icon,
  });

  final String value;
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, color: color, size: 20),
            const SizedBox(height: AppSpacing.md),
          ],
          Text(
            value,
            style: TextStyle(
              fontSize: 32,
              height: 1,
              fontWeight: FontWeight.w800,
              color: color,
              // Equal-width digits so numbers don't jump as they change.
              fontFeatures: const [FontFeature.tabularFigures()],
              shadows: [Shadow(color: color.withValues(alpha: 0.3), blurRadius: 16)],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(label,
              style: const TextStyle(
                  color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Rounded pill with a colored dot, e.g. "● GPS live".
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
                color: color, shape: BoxShape.circle, boxShadow: glow(color)),
          ),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  color: color, fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// Friendly message shown when a list is empty or a feature is unavailable,
/// instead of a blank screen.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.color = AppColors.accent,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, AppSpacing.navClearance),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Icon inside two soft rings, like a radar ping.
            Container(
              width: 112,
              height: 112,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.04),
                border: Border.all(color: color.withValues(alpha: 0.12)),
              ),
              alignment: Alignment.center,
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: 0.1),
                  border: Border.all(color: color.withValues(alpha: 0.35)),
                  boxShadow: glow(color, strength: 0.25, blur: 30),
                ),
                child: Icon(icon, size: 32, color: color),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary, height: 1.5),
            ),
            if (action != null) ...[
              const SizedBox(height: AppSpacing.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
