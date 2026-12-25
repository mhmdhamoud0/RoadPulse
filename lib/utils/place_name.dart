/// Longest place name the database accepts (see supabase/migrations).
const maxPlaceNameLength = 80;

// Control characters, and invisible ones that hide or reorder text.
final _unsafe = RegExp(
    r'[\u0001-\u001F\u007F-\u009F\u200B\u200E\u200F\u202A-\u202E\u2066-\u2069\uFEFF\u0000]');

/// Tidies a typed name so that it is safe to show to other drivers and the
/// database accepts it. Returns null when nothing is left.
String? cleanPlaceName(String? name) {
  if (name == null) return null;
  final text = name
      .replaceAll(RegExp(r'\s+'), ' ') // New lines and tabs become spaces.
      .replaceAll(_unsafe, '')
      .trim();
  // Count whole characters ("runes") like the database does, so an emoji is
  // never cut in half.
  final cut = String.fromCharCodes(text.runes.take(maxPlaceNameLength)).trim();
  return cut.isEmpty ? null : cut;
}
