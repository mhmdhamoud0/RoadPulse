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

  /// The address of your account, or null while it is anonymous.
  String? get accountEmail;

  /// Emails a login code or link. Returns true when the address already has an
  /// account, and false when it will be added to the current one.
  Future<bool> sendEmailCode(String email);

  /// Finishes adding the address, or signs in to the account it already has.
  /// [code] can also be the whole link from the email.
  Future<void> verifyEmailCode(String email, String code,
      {required bool hasAccount});

  /// Finishes after the link was opened in this browser. Returns true when it
  /// signed in to another account than before.
  Future<bool> finishEmailLink(String loginCode);

  /// Asks the server for the current state of your account.
  Future<void> refreshAccount();

  /// Deletes the anonymous account that this phone used before signing in to
  /// an existing one.
  Future<void> discardPreviousAccount();

  Future<void> signOut();

  /// Erases your account and everything in the database that belongs to it.
  Future<void> deleteAccount();

  Future<List<PendingChange>> loadPending();
  Future<void> savePending(List<PendingChange> changes);
}
