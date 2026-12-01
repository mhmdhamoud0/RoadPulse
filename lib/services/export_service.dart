import '../models/road_incident.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';

/// Totals for one named place, used for the "worst places" ranking.
class PlaceStats {
  PlaceStats(this.name);

  final String name;
  int potholes = 0;
  int bumps = 0;
  int traffic = 0;

  int get total => potholes + bumps + traffic;

  void add(IncidentType type) {
    switch (type) {
      case IncidentType.pothole:
        potholes++;
      case IncidentType.bump:
        bumps++;
      case IncidentType.traffic:
        traffic++;
    }
  }
}

/// Everything the Export screen shows, computed from the real records.
class ReportSummary {
  ReportSummary({
    required this.total,
    required this.counts,
    required this.trafficBySeverity,
    required this.worstPlaces,
    required this.unnamedCount,
    required this.sensorCount,
    required this.firstRecord,
    required this.lastRecord,
  });

  final int total;
  final Map<IncidentType, int> counts;
  final Map<TrafficSeverity, int> trafficBySeverity;

  /// Places sorted from most to fewest records (at most 5).
  final List<PlaceStats> worstPlaces;

  /// Records with no place name (they can't be grouped by place).
  final int unnamedCount;

  /// How many records came from the motion sensor (the rest are manual).
  final int sensorCount;

  final DateTime? firstRecord;
  final DateTime? lastRecord;

  /// A ranking only makes sense once at least one place has 2+ records.
  bool get hasWorstPlaces =>
      worstPlaces.isNotEmpty && worstPlaces.first.total >= 2;
}

/// Turns the in-memory records into a summary and a shareable text report.
/// Pure functions only (no UI, no sensors), so it is easy to unit-test.
class ExportService {
  ExportService._();

  static const maxWorstPlaces = 5;

  static ReportSummary summarize(List<RoadIncident> incidents) {
    final counts = {for (final t in IncidentType.values) t: 0};
    final severity = {for (final s in TrafficSeverity.values) s: 0};
    // Group by name, ignoring upper/lower case and extra spaces, so
    // "Hamra St" and "hamra st " count as the same place.
    final places = <String, PlaceStats>{};
    var unnamed = 0;
    var sensor = 0;
    DateTime? first, last;

    for (final incident in incidents) {
      counts[incident.type] = counts[incident.type]! + 1;
      final s = incident.severity;
      if (s != null) severity[s] = severity[s]! + 1;
      if (incident.source == IncidentSource.sensor) sensor++;

      if (incident.hasPlaceName) {
        final name = incident.placeName!.trim();
        places.putIfAbsent(name.toLowerCase(), () => PlaceStats(name))
            .add(incident.type);
      } else {
        unnamed++;
      }

      final t = incident.timestamp;
      if (first == null || t.isBefore(first)) first = t;
      if (last == null || t.isAfter(last)) last = t;
    }

    final ranked = places.values.toList()
      ..sort((a, b) => b.total.compareTo(a.total));

    return ReportSummary(
      total: incidents.length,
      counts: counts,
      trafficBySeverity: severity,
      worstPlaces: ranked.take(maxWorstPlaces).toList(),
      unnamedCount: unnamed,
      sensorCount: sensor,
      firstRecord: first,
      lastRecord: last,
    );
  }

  /// Plain-text report, readable in any messaging or email app.
  /// Includes coordinates so someone (e.g. the municipality) can find
  /// each problem on a map.
  static String buildReportText(List<RoadIncident> incidents) {
    final summary = summarize(incidents);
    final b = StringBuffer()
      ..writeln('RoadPulse road report')
      ..writeln('Generated ${Formatters.dateTime(DateTime.now())}');

    if (summary.firstRecord != null) {
      b.writeln('Period: ${Formatters.dateTime(summary.firstRecord!)} '
          '- ${Formatters.dateTime(summary.lastRecord!)}');
    }

    b
      ..writeln()
      ..writeln('TOTALS')
      ..writeln('Potholes: ${summary.counts[IncidentType.pothole]}')
      ..writeln('Bumps: ${summary.counts[IncidentType.bump]}')
      ..writeln('Traffic reports: ${summary.counts[IncidentType.traffic]}');

    if (summary.hasWorstPlaces) {
      b
        ..writeln()
        ..writeln('WORST PLACES');
      for (final (i, place) in summary.worstPlaces.indexed) {
        b.writeln('${i + 1}. ${place.name}: ${place.total} records '
            '(${place.potholes} potholes, ${place.bumps} bumps, '
            '${place.traffic} traffic)');
      }
    }

    b
      ..writeln()
      ..writeln('ALL RECORDS (newest first)');
    for (final incident in incidents) {
      final type = incident.severity != null
          ? 'Traffic (${incident.severity!.label})'
          : incident.type.label;
      final place = incident.hasPlaceName ? incident.placeName! : 'Unnamed place';
      final coords = incident.hasLocation
          ? ' [${incident.latitude!.toStringAsFixed(5)}, '
              '${incident.longitude!.toStringAsFixed(5)}]'
          : '';
      b.writeln('- ${Formatters.dateTime(incident.timestamp)} | $type | '
          '$place$coords');
    }

    return b.toString();
  }
}
