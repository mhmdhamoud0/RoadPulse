import 'package:flutter_test/flutter_test.dart';
import 'package:roadpulse_app/models/road_incident.dart';
import 'package:roadpulse_app/services/export_service.dart';

/// Unit tests for the report summary. The records below are test inputs
/// built in code; they never appear in the app.
void main() {
  var nextId = 0;
  RoadIncident record(IncidentType type,
      {String? place, TrafficSeverity? severity, double? lat, double? lng}) {
    return RoadIncident(
      id: '${nextId++}',
      type: type,
      timestamp: DateTime(2026, 12, 1, 8, nextId),
      source: type == IncidentType.bump
          ? IncidentSource.sensor
          : IncidentSource.manual,
      placeName: place,
      severity: severity,
      latitude: lat,
      longitude: lng,
    );
  }

  test('counts each type and severity', () {
    final summary = ExportService.summarize([
      record(IncidentType.pothole),
      record(IncidentType.bump),
      record(IncidentType.bump),
      record(IncidentType.traffic, severity: TrafficSeverity.heavy),
    ]);

    expect(summary.total, 4);
    expect(summary.counts[IncidentType.pothole], 1);
    expect(summary.counts[IncidentType.bump], 2);
    expect(summary.counts[IncidentType.traffic], 1);
    expect(summary.trafficBySeverity[TrafficSeverity.heavy], 1);
    expect(summary.sensorCount, 2);
  });

  test('worst places groups names ignoring case and spaces', () {
    final summary = ExportService.summarize([
      record(IncidentType.pothole, place: 'Hamra Street'),
      record(IncidentType.bump, place: 'hamra street '),
      record(IncidentType.traffic, place: 'Bliss St'),
      record(IncidentType.bump), // unnamed
    ]);

    expect(summary.hasWorstPlaces, isTrue);
    expect(summary.worstPlaces.first.name, 'Hamra Street');
    expect(summary.worstPlaces.first.total, 2);
    expect(summary.worstPlaces.first.potholes, 1);
    expect(summary.worstPlaces.first.bumps, 1);
    expect(summary.unnamedCount, 1);
  });

  test('no ranking until a place has at least 2 records', () {
    final summary = ExportService.summarize([
      record(IncidentType.pothole, place: 'A'),
      record(IncidentType.bump, place: 'B'),
    ]);

    expect(summary.hasWorstPlaces, isFalse);
  });

  test('report text contains totals, places and coordinates', () {
    final text = ExportService.buildReportText([
      record(IncidentType.pothole,
          place: 'Hamra Street', lat: 33.89612, lng: 35.47801),
      record(IncidentType.pothole, place: 'Hamra Street'),
      record(IncidentType.traffic,
          place: 'Bliss St', severity: TrafficSeverity.blocked),
    ]);

    expect(text, contains('Potholes: 2'));
    expect(text, contains('Traffic reports: 1'));
    expect(text, contains('1. Hamra Street: 2 records'));
    expect(text, contains('Traffic (Blocked)'));
    expect(text, contains('[33.89612, 35.47801]'));
  });
}
