import '../models/road_incident.dart';

enum ChangeKind { insert, update, delete }

/// Something the user did that has not reached the database yet.
class PendingChange {
  const PendingChange(this.kind, this.incident);

  final ChangeKind kind;
  final RoadIncident incident;

  Map<String, dynamic> toJson() =>
      {'kind': kind.name, 'incident': incident.toRow()};

  factory PendingChange.fromJson(Map<String, dynamic> json) => PendingChange(
        ChangeKind.values.byName(json['kind'] as String),
        RoadIncident.fromRow(json['incident'] as Map<String, dynamic>),
      );
}

/// Thrown when the database refuses the data itself, so sending the same
/// thing again can never work. Any other error is worth retrying.
class ChangeRejected implements Exception {}

/// What [IncidentService] needs from a database. Keeping this separate means
/// the tests can use a fake one, without internet.
abstract class IncidentStore {
  Future<List<RoadIncident>> fetchMine();

  /// Other drivers' reports around a position.
  Future<List<RoadIncident>> fetchNearby(double latitude, double longitude);

  /// Sends one change. Sending the same change twice must be harmless,
  /// because an answer can get lost after the server already saved it.
  Future<void> send(PendingChange change);

  /// Says whether another driver's report is still there.
  Future<void> vote(String incidentId, bool stillThere);

  /// Erases your account and everything in the database that belongs to it.
  Future<void> deleteAccount();

  Future<List<PendingChange>> loadPending();
  Future<void> savePending(List<PendingChange> changes);
}
