/// The three kinds of road problems RoadPulse records.
enum IncidentType { pothole, bump, traffic }

/// How bad a manually reported traffic jam is.
enum TrafficSeverity { slow, heavy, blocked }

/// Where an incident came from: the accelerometer or the user's own report.
enum IncidentSource { sensor, manual }

/// One recorded road problem.
///
/// Fields are `final` (immutable): to change an incident we create a new
/// copy with [copyWith]. This avoids bugs where one screen changes an object
/// another screen is still showing.
class RoadIncident {
  const RoadIncident({
    required this.id,
    required this.type,
    required this.timestamp,
    required this.source,
    this.placeName,
    this.latitude,
    this.longitude,
    this.intensity,
    this.speedKmh,
    this.severity,
  });

  final String id;
  final IncidentType type;
  final DateTime timestamp;
  final IncidentSource source;

  /// Road or place name typed by the user, e.g. "Hamra Street".
  /// Null for sensor detections until the user names them.
  final String? placeName;

  /// Map position. Null when GPS was unavailable at the time of recording.
  final double? latitude;
  final double? longitude;

  /// Peak vertical acceleration in m/s² (sensor detections only).
  final double? intensity;

  /// Vehicle speed when recorded, if GPS provided it.
  final double? speedKmh;

  /// Only set for traffic reports.
  final TrafficSeverity? severity;

  bool get hasLocation => latitude != null && longitude != null;

  bool get hasPlaceName => placeName != null && placeName!.isNotEmpty;

  RoadIncident copyWith({IncidentType? type, String? placeName}) {
    return RoadIncident(
      id: id,
      type: type ?? this.type,
      timestamp: timestamp,
      source: source,
      placeName: placeName ?? this.placeName,
      latitude: latitude,
      longitude: longitude,
      intensity: intensity,
      speedKmh: speedKmh,
      severity: severity,
    );
  }
}
