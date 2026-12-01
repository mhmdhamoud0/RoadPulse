import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'package:roadpulse_app/main.dart';

/// Tests run on the PC, with no GPS. This stand-in behaves like a phone
/// whose location is switched off, so we can test that path reliably.
class _LocationOffGeolocator extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => false;
}

void main() {
  setUp(() => GeolocatorPlatform.instance = _LocationOffGeolocator());

  testWidgets('App starts on the map tab and can switch tabs',
      (WidgetTester tester) async {
    await tester.pumpWidget(const RoadPulseApp());

    // All four tabs are visible in the bottom bar.
    for (final label in ['Map', 'Drive', 'Alerts', 'Log']) {
      expect(find.text(label), findsOneWidget);
    }

    // Switching to the Log tab shows its empty state.
    await tester.tap(find.text('Log'));
    await tester.pumpAndSettle();
    expect(find.text('No road problems yet'), findsOneWidget);
  });

  testWidgets('Reporting traffic adds it to the road log',
      (WidgetTester tester) async {
    await tester.pumpWidget(const RoadPulseApp());

    // Open Report Traffic from the map. GPS is "off" in this test, so the
    // report is saved without a map pin.
    await tester.tap(find.text("I'm stuck"));
    await tester.pumpAndSettle();
    expect(find.text('No GPS: saved without a map pin'), findsOneWidget);

    // Save stays disabled until both a place name and a severity are given.
    await tester.tap(find.text('Heavy'));
    await tester.pump();
    await tester.tap(find.text('Save report'));
    await tester.pump();
    expect(find.text('Report traffic'), findsOneWidget); // Still open.

    await tester.enterText(find.byType(TextField), 'Hamra Street');
    await tester.pump();
    await tester.tap(find.text('Save report'));
    await tester.pumpAndSettle();

    // Back on the map; the Log now shows the report with its place name.
    await tester.tap(find.text('Log'));
    await tester.pumpAndSettle();
    expect(find.text('Traffic · Heavy'), findsOneWidget);
    expect(find.text('Hamra Street'), findsOneWidget);
    expect(find.text('1 record'), findsOneWidget);
  });
}
