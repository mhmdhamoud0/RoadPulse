import 'package:flutter/material.dart';

import 'services/incident_service.dart';
import 'services/notification_service.dart';
import 'services/supabase_store.dart';
import 'utils/app_constants.dart';
import 'utils/app_theme.dart';
import 'utils/cloud_config.dart';
import 'widgets/app_navigation.dart';
import 'widgets/captcha_dialog.dart';

/// Lets code without a BuildContext open a dialog (the security check).
final _navigator = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _connectDatabase();
  await NotificationService.instance.init();
  runApp(const RoadPulseApp());
}

/// If this fails, the app still opens and works on this phone only.
Future<void> _connectDatabase() async {
  if (CloudConfig.url.isEmpty) return; // No keys.json: nothing to connect to.
  try {
    await IncidentService.instance.connect(
        await SupabaseStore.open(captcha: () => showCaptcha(_navigator)));
  } on StateError catch (e) {
    debugPrint('Database is off. ${e.message}');
  } catch (e) {
    debugPrint('Database is off: ${e.runtimeType}');
  }
}

/// Root widget: applies the theme, shows the main navigation frame, and
/// announces new traffic reports from any screen.
class RoadPulseApp extends StatefulWidget {
  const RoadPulseApp({super.key});

  @override
  State<RoadPulseApp> createState() => _RoadPulseAppState();
}

class _RoadPulseAppState extends State<RoadPulseApp> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _service = IncidentService.instance;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _service.newTraffic.addListener(_announceTraffic);
    _lifecycle =
        AppLifecycleListener(onShow: _service.resume, onHide: _service.pause);
    _service.resume();
  }

  @override
  void dispose() {
    _service.pause();
    _lifecycle.dispose();
    _service.newTraffic.removeListener(_announceTraffic);
    super.dispose();
  }

  void _announceTraffic() {
    final incident = _service.newTraffic.value;
    if (incident == null) return;
    final level = incident.severity?.label ?? 'New';
    final place = incident.hasPlaceName ? 'on ${incident.placeName}' : 'near you';
    _messenger.currentState?.showSnackBar(
      SnackBar(content: Text('$level traffic $place')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messenger,
      navigatorKey: _navigator,
      theme: AppTheme.dark(),
      home: const AppNavigation(),
    );
  }
}
