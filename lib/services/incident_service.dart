import 'package:flutter/foundation.dart';

import '../models/road_incident.dart';

/// Holds every recorded incident **in memory** and tells the UI when the
/// list changes.
///
/// - There is exactly one instance ([IncidentService.instance]), so every
///   screen sees the same data.
/// - It extends [ChangeNotifier]: calling `notifyListeners()` makes any
///   `ListenableBuilder` that listens to it rebuild.
/// - Nothing is saved to disk (the assignment forbids databases), so the
///   list is empty again when the app restarts.
class IncidentService extends ChangeNotifier {
  IncidentService._(); // Private constructor: use `instance` instead.

  static final IncidentService instance = IncidentService._();

  final List<RoadIncident> _incidents = [];

  /// All incidents, newest first. Read-only so screens can't modify the
  /// list directly and forget to notify listeners.
  List<RoadIncident> get incidents =>
      List.unmodifiable(_incidents.reversed);

  bool get isEmpty => _incidents.isEmpty;

  /// Incidents of one type, or all of them when [type] is null.
  List<RoadIncident> filtered(IncidentType? type) => type == null
      ? incidents
      : incidents.where((i) => i.type == type).toList();

  /// Finds one incident, or null if it was deleted.
  RoadIncident? byId(String id) {
    for (final incident in _incidents) {
      if (incident.id == id) return incident;
    }
    return null;
  }

  int countOf(IncidentType type) =>
      _incidents.where((i) => i.type == type).length;

  /// Creates a simple unique id from the current time.
  String newId() => DateTime.now().microsecondsSinceEpoch.toString();

  void add(RoadIncident incident) {
    _incidents.add(incident);
    notifyListeners();
  }

  /// Lets the user relabel an incident, e.g. a detected bump that was
  /// really a pothole.
  void changeType(String id, IncidentType newType) {
    final index = _incidents.indexWhere((i) => i.id == id);
    if (index == -1) return;
    _incidents[index] = _incidents[index].copyWith(type: newType);
    notifyListeners();
  }

  /// Sets the road/place name, e.g. to name a detected bump later.
  void rename(String id, String placeName) {
    final index = _incidents.indexWhere((i) => i.id == id);
    if (index == -1) return;
    _incidents[index] = _incidents[index].copyWith(placeName: placeName.trim());
    notifyListeners();
  }

  void remove(String id) {
    _incidents.removeWhere((i) => i.id == id);
    notifyListeners();
  }
}
