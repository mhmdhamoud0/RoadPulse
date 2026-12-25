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
    this.isMine = true,
    this.expiresAt,
    this.yesVotes = 0,
    this.noVotes = 0,
    this.myVote,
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

  /// False for reports by other drivers, which are read-only.
  final bool isMine;

  // ---- Only for other drivers' reports ----

  /// When a traffic report stops being shown. "Still there" votes extend it.
  final DateTime? expiresAt;

  /// How many people say it is still there, or gone.
  final int yesVotes;
  final int noVotes;

  /// Your own answer: still there (true), gone (false) or none yet (null).
  final bool? myVote;

  /// For other drivers' bumps and potholes the server only tells us the day,
  /// so that nobody's route can be rebuilt from the times.
  bool get hasExactTime => isMine || type == IncidentType.traffic;

  bool get hasLocation => latitude != null && longitude != null;

  bool get hasPlaceName => placeName != null && placeName!.isNotEmpty;

  RoadIncident copyWith({IncidentType? type, String? placeName}) =>
      _copy(type ?? this.type, placeName ?? this.placeName);

  /// Unlike [copyWith], this can also clear the name (null).
  RoadIncident withPlaceName(String? placeName) => _copy(type, placeName);

  /// The same report with your vote added, or changed if you voted before.
  RoadIncident withVote(bool stillThere) => _copy(
        type,
        placeName,
        yesVotes: yesVotes - (myVote == true ? 1 : 0) + (stillThere ? 1 : 0),
        noVotes: noVotes - (myVote == false ? 1 : 0) + (stillThere ? 0 : 1),
        myVote: stillThere,
      );

  RoadIncident withId(String id) => _copy(type, placeName, id: id);

  RoadIncident _copy(IncidentType type, String? placeName,
      {String? id, int? yesVotes, int? noVotes, bool? myVote}) {
    return RoadIncident(
      id: id ?? this.id,
      type: type,
      timestamp: timestamp,
      source: source,
      placeName: placeName,
      latitude: latitude,
      longitude: longitude,
      intensity: intensity,
      speedKmh: speedKmh,
      severity: severity,
      isMine: isMine,
      expiresAt: expiresAt,
      yesVotes: yesVotes ?? this.yesVotes,
      noVotes: noVotes ?? this.noVotes,
      myVote: myVote ?? this.myVote,
    );
  }

  /// Converts to a database row. The owner is not included: the server fills
  /// it in from the signed-in user, so it cannot be faked.
  Map<String, dynamic> toRow() => {
        'id': id,
        'type': type.name,
        'source': source.name,
        'severity': severity?.name,
        'place_name': placeName,
        'latitude': latitude,
        'longitude': longitude,
        'intensity': intensity,
        'speed_kmh': speedKmh,
        'recorded_at': timestamp.toUtc().toIso8601String(),
      };

  /// Reads one of your own rows.
  factory RoadIncident.fromRow(Map<String, dynamic> row) =>
      RoadIncident._parse(row, isMine: true);

  /// Reads a report by another driver (see nearby_incidents() in
  /// supabase/migrations).
  factory RoadIncident.fromNearbyRow(Map<String, dynamic> row) =>
      RoadIncident._parse(row, isMine: false);

  factory RoadIncident._parse(Map<String, dynamic> row, {required bool isMine}) {
    final type = IncidentType.values.byName(row['type'] as String);
    final source = row['source'] as String?;
    final severity = row['severity'] as String?;
    final time = DateTime.parse(row['recorded_at'] as String);
    final expires = row['expires_at'] as String?;
    return RoadIncident(
      id: row['id'] as String,
      type: type,
      // A day without a time must not be shifted by the time zone.
      timestamp:
          isMine || type == IncidentType.traffic ? time.toLocal() : time,
      source: source == null
          ? IncidentSource.manual
          : IncidentSource.values.byName(source),
      placeName: row['place_name'] as String?,
      latitude: (row['latitude'] as num?)?.toDouble(),
      longitude: (row['longitude'] as num?)?.toDouble(),
      intensity: (row['intensity'] as num?)?.toDouble(),
      speedKmh: (row['speed_kmh'] as num?)?.toDouble(),
      severity:
          severity == null ? null : TrafficSeverity.values.byName(severity),
      isMine: isMine,
      expiresAt: expires == null ? null : DateTime.parse(expires).toLocal(),
      yesVotes: row['yes_votes'] as int? ?? 0,
      noVotes: row['no_votes'] as int? ?? 0,
      myVote: row['my_vote'] as bool?,
    );
  }
}
