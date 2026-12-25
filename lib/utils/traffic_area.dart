/// Notifications are sent per map square, so the phone only tells Firebase
/// which squares it wants, never its position. A square is 0.03 degrees,
/// about 3 km. The database calculates them in the same way (see
/// claim_push() in supabase/migrations).
const _squareSize = 0.03;

/// The topics for the square you are in and the 8 around it, so traffic just
/// across a border is not missed.
Set<String> trafficTopicsAround(double latitude, double longitude) {
  final row = (latitude / _squareSize).floor();
  final column = (longitude / _squareSize).floor();
  return {
    for (var r = row - 1; r <= row + 1; r++)
      for (var c = column - 1; c <= column + 1; c++) 'traffic_${r}_$c',
  };
}
