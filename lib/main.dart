import 'package:flutter/material.dart';

import 'utils/app_constants.dart';
import 'utils/app_theme.dart';
import 'widgets/app_navigation.dart';

void main() {
  runApp(const RoadPulseApp());
}

/// Root widget: applies the theme and shows the main navigation frame.
class RoadPulseApp extends StatelessWidget {
  const RoadPulseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: const AppNavigation(),
    );
  }
}
