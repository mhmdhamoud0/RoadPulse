import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';

import '../models/road_incident.dart';
import '../utils/app_constants.dart';
import '../utils/place_name.dart';
import 'incident_store.dart';
import 'location_service.dart';

/// Holds every incident the screens show, and tells the UI when the list
/// changes.
///
/// - There is exactly one instance ([IncidentService.instance]), so every
///   screen sees the same data.
/// - It extends [ChangeNotifier]: calling `notifyListeners()` makes any
///   `ListenableBuilder` that listens to it rebuild.
/// - The list in memory changes immediately, so the app stays fast and works
///   offline. Each change also joins a queue that is sent to the database.
///   The queue is kept (encrypted) on the phone until the server confirms.
/// - Without a database ([connect] never called) it is memory only.
class IncidentService extends ChangeNotifier {
  IncidentService._(); // Private constructor: use `instance` instead.

  /// A separate, empty service for each test.
  @visibleForTesting
  IncidentService.forTest();

  static final IncidentService instance = IncidentService._();

  final List<RoadIncident> _incidents = [];
  List<RoadIncident> _nearby = [];
  List<RoadIncident>? _mergedCache; // See _merged.

  // ---- Database state ----
  IncidentStore? _store;
  final Map<String, PendingChange> _pending = {}; // At most one per incident.
  final Set<String> _deletedIds = {};
  final Set<String> _announcedIds = {};
  Future<void> _lastSave = Future.value();
  Timer? _timer;
  bool _uploading = false;
  bool _syncing = false;
  bool _changingAccount = false;
  bool _mineLoaded = false;
  bool _nearbyLoaded = false;

  /// The latest traffic report by another driver that we haven't shown yet.
  final ValueNotifier<RoadIncident?> newTraffic = ValueNotifier(null);

  bool get isConnected => _store != null;

  /// Changes not saved online yet.
  int get pendingCount => _pending.length;

  /// Your own incidents, newest first. Read-only so screens can't modify the
  /// list directly and forget to notify listeners.
  List<RoadIncident> get incidents =>
      List.unmodifiable(_incidents.reversed);

  /// What the map and alerts show: your incidents plus the ones other drivers
  /// reported near you.
  List<RoadIncident> get visible {
    // The server hides expired traffic, but we may be offline.
    final now = DateTime.now();
    return List.unmodifiable([
      ..._merged,
      ..._nearby.where((i) => i.expiresAt?.isAfter(now) ?? true),
    ]);
  }

  /// Your incidents, with only the newest of several bumps at one spot (you
  /// drive over the same one every day). The road log still lists them all.
  /// Kept until something changes, because the map asks at every GPS update.
  List<RoadIncident> get _merged => _mergedCache ??= _merge();

  List<RoadIncident> _merge() {
    final kept = <RoadIncident>[];
    for (final i in _incidents.reversed) {
      final isRepeat = i.hasLocation &&
          i.type != IncidentType.traffic &&
          kept.any((k) => k.type == i.type && _isSameSpot(k, i));
      if (!isRepeat) kept.add(i);
    }
    return kept;
  }

  static bool _isSameSpot(RoadIncident a, RoadIncident b) =>
      a.hasLocation &&
      // Quick check first: 0.0002 degrees is about 22 m.
      (a.latitude! - b.latitude!).abs() < 0.0002 &&
      Geolocator.distanceBetween(
              a.latitude!, a.longitude!, b.latitude!, b.longitude!) <=
          AppConstants.mergeRadiusMeters;

  @override
  void notifyListeners() {
    _mergedCache = null;
    super.notifyListeners();
  }

  bool get isEmpty => _incidents.isEmpty;

  /// Your incidents of one type, or all of them when [type] is null.
  List<RoadIncident> filtered(IncidentType? type) => type == null
      ? incidents
      : incidents.where((i) => i.type == type).toList();

  /// Finds one incident, or null if it was deleted.
  RoadIncident? byId(String id) {
    for (final incident in _incidents.followedBy(_nearby)) {
      if (incident.id == id) return incident;
    }
    return null;
  }

  int countOf(IncidentType type) =>
      _incidents.where((i) => i.type == type).length;

  /// A random id, so two phones can never create the same one.
  String newId() => const Uuid().v4();

  void add(RoadIncident incident) {
    final cleaned = incident.withPlaceName(cleanPlaceName(incident.placeName));
    _incidents.add(cleaned);
    notifyListeners();
    _queue(ChangeKind.insert, cleaned);
  }

  /// Lets the user relabel an incident, e.g. a detected bump that was
  /// really a pothole.
  void changeType(String id, IncidentType newType) =>
      _edit(id, (i) => i.copyWith(type: newType));

  /// Sets the road/place name, e.g. to name a detected bump later.
  void rename(String id, String placeName) {
    final cleaned = cleanPlaceName(placeName);
    if (cleaned == null) return;
    _edit(id, (i) => i.copyWith(placeName: cleaned));
  }

  void _edit(String id, RoadIncident Function(RoadIncident) change) {
    // Only searches your own incidents: others' reports are read-only.
    final index = _incidents.indexWhere((i) => i.id == id);
    if (index == -1) return;
    _incidents[index] = change(_incidents[index]);
    notifyListeners();
    _queue(ChangeKind.update, _incidents[index]);
  }

  void remove(String id) {
    final index = _incidents.indexWhere((i) => i.id == id);
    if (index == -1) return;
    final removed = _incidents.removeAt(index);
    notifyListeners();
    _queue(ChangeKind.delete, removed);
  }

  /// Says whether another driver's report is still there. Throws when it could
  /// not be sent, e.g. without internet.
  Future<void> vote(String id, {required bool stillThere}) async {
    await _store!.vote(id, stillThere);
    _nearby = [
      for (final i in _nearby) i.id == id ? i.withVote(stillThere) : i,
    ];
    notifyListeners();
  }

  /// Erases your records online and on this phone. Throws when the server
  /// can't be reached; then nothing is erased.
  Future<void> eraseMyData() => _whileNotSyncing(() async {
        await _store?.deleteAccount();
        await _forgetLocalRecords();
      });

  // ---- Account ----

  /// Your email address, or null while the account is anonymous.
  String? get accountEmail => _store?.accountEmail;

  /// See [IncidentStore.sendEmailCode].
  Future<bool> sendEmailCode(String email) => _store!.sendEmailCode(email);

  Future<void> verifyEmailCode(String email, String code,
      {required bool hasAccount}) async {
    await _whileNotSyncing(() async {
      // Signing in to another account: first make sure we have everything
      // that the current one saved online.
      if (hasAccount && !_mineLoaded) await _loadMine();
      await _store!.verifyEmailCode(email, code, hasAccount: hasAccount);
      if (hasAccount) await _moveRecordsToNewAccount();
    });
    notifyListeners();
    unawaited(sync());
  }

  /// After opening the link from the email in this browser.
  Future<void> finishEmailLink(String loginCode) async {
    await _whileNotSyncing(() async {
      if (!_mineLoaded) await _loadMine();
      if (await _store!.finishEmailLink(loginCode)) {
        await _moveRecordsToNewAccount();
      }
    });
    notifyListeners();
    unawaited(sync());
  }

  /// The link may have been opened in another tab or on another device.
  Future<void> refreshAccount() async {
    await _store!.refreshAccount();
    notifyListeners();
  }

  /// The records on this phone join the ones of the account you signed in to.
  Future<void> _moveRecordsToNewAccount() async {
    // New ids, because the old ones still exist in the previous account.
    final moved = [for (final i in _incidents) i.withId(newId())];
    _incidents
      ..clear()
      ..addAll(moved);
    _deletedIds.clear();
    _pending
      ..clear()
      ..addAll({
        for (final i in moved) i.id: PendingChange(ChangeKind.insert, i),
      });
    _nearby = [];
    _mineLoaded = false; // Load what the account already had.
    await _savePending(); // Only then can the originals be deleted.
    try {
      await _store!.discardPreviousAccount();
    } catch (e) {
      // Harmless: an unused anonymous account stays behind.
      debugPrint('Old account not deleted: ${e.runtimeType}');
    }
  }

  /// Leaves the account, which keeps its records online. Throws when some of
  /// them are not saved there yet.
  Future<void> signOut() async {
    await _upload();
    await _whileNotSyncing(() async {
      if (_pending.isNotEmpty) throw StateError('Not everything is saved');
      await _store!.signOut();
      await _forgetLocalRecords();
    });
  }

  Future<void> _forgetLocalRecords() async {
    _incidents.clear();
    _pending.clear();
    _deletedIds.clear();
    _nearby = [];
    notifyListeners();
    if (_store != null) await _savePending();
  }

  /// Runs [action] while nothing is uploaded, so that no record can end up in
  /// the wrong account or come back after it was erased.
  Future<void> _whileNotSyncing(Future<void> Function() action) async {
    if (_changingAccount) throw StateError('Already busy');
    _changingAccount = true;
    try {
      while (_uploading || _syncing) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await action();
    } finally {
      _changingAccount = false;
    }
  }

  // ---------------------------------------------------------------- Database

  /// Starts using a database. Changes left over from last time are restored
  /// first, so nothing recorded offline is lost.
  Future<void> connect(IncidentStore store) async {
    for (final change in await store.loadPending()) {
      _pending[change.incident.id] = change;
      if (change.kind == ChangeKind.delete) {
        _deletedIds.add(change.incident.id);
      } else {
        _incidents.add(change.incident);
      }
    }
    _sortByTime();
    _store = store;
    notifyListeners();
  }

  /// Syncs now and then regularly, while the app is on screen.
  void resume() {
    if (_store == null || _timer != null) return;
    _timer = Timer.periodic(AppConstants.syncInterval, (_) => sync());
    LocationService.instance.addListener(_onFirstPosition);
    sync();
  }

  /// Stops asking for nearby reports, so your position is not sent while the
  /// app is in the background.
  void pause() {
    _timer?.cancel();
    _timer = null;
    LocationService.instance.removeListener(_onFirstPosition);
  }

  /// Loads nearby reports as soon as GPS works, not at the next timer tick.
  void _onFirstPosition() {
    if (_nearbyLoaded) {
      LocationService.instance.removeListener(_onFirstPosition);
    } else if (LocationService.instance.lastPosition != null && !_syncing) {
      LocationService.instance.removeListener(_onFirstPosition);
      sync();
    }
  }

  Future<void> sync() async {
    if (_store == null || _syncing || _changingAccount) return;
    _syncing = true;
    try {
      await _upload();
      if (!_mineLoaded) await _loadMine();
      final position = LocationService.instance.lastPosition;
      if (position != null) {
        await loadNearby(position.latitude, position.longitude);
      }
    } catch (e) {
      // Usually no internet. The timer tries again. Only the kind of error is
      // printed, because messages can contain positions.
      debugPrint('Sync failed, will retry: ${e.runtimeType}');
    } finally {
      _syncing = false;
    }
  }

  void _queue(ChangeKind kind, RoadIncident incident) {
    if (_store == null) return;
    final id = incident.id;
    if (kind == ChangeKind.delete) _deletedIds.add(id);
    // Editing something not uploaded yet: still an insert, with new values.
    final stillNew = kind == ChangeKind.update &&
        _pending[id]?.kind == ChangeKind.insert;
    _pending[id] =
        PendingChange(stillNew ? ChangeKind.insert : kind, incident);
    unawaited(_savePending());
    unawaited(_upload());
  }

  /// Writes the queue to the phone. Saves run one after another so an older
  /// one can never overwrite a newer one.
  Future<void> _savePending() => _lastSave = _lastSave.then((_) async {
        try {
          await _store!.savePending(_pending.values.toList());
        } catch (e) {
          debugPrint('Could not store the queue: ${e.runtimeType}');
        }
      });

  Future<void> _upload() async {
    // The loop below picks up new changes itself.
    if (_uploading || _changingAccount) return;
    _uploading = true;
    try {
      while (_pending.isNotEmpty) {
        final change = _pending.values.first;
        final id = change.incident.id;
        try {
          await _store!.send(change);
        } on ChangeRejected {
          debugPrint('The database refused a ${change.kind.name}.');
        }
        // If the user edited it again meanwhile, keep that newer change.
        if (identical(_pending[id], change)) _pending.remove(id);
        await _savePending();
      }
    } catch (e) {
      debugPrint('Upload paused, will retry: ${e.runtimeType}');
    } finally {
      _uploading = false;
      notifyListeners(); // pendingCount changed.
    }
  }

  Future<void> _loadMine() async {
    final rows = await _store!.fetchMine();
    final known = {for (final i in _incidents) i.id};
    _incidents.addAll(rows.where(
        (i) => !known.contains(i.id) && !_deletedIds.contains(i.id)));
    _sortByTime();
    _mineLoaded = true;
    notifyListeners();
  }

  @visibleForTesting
  Future<void> loadNearby(double latitude, double longitude) async {
    _nearby = await _store!.fetchNearby(latitude, longitude);
    _nearbyLoaded = true;
    notifyListeners();

    // The list is nearest first: announce only the closest new jam.
    final unseen = _nearby
        .where((i) =>
            i.type == IncidentType.traffic && !_announcedIds.contains(i.id))
        .toList();
    if (unseen.isEmpty) return;
    _announcedIds.addAll(unseen.map((i) => i.id));
    newTraffic.value = unseen.first;
  }

  void _sortByTime() =>
      _incidents.sort((a, b) => a.timestamp.compareTo(b.timestamp));
}
