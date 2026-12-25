import 'dart:convert';

/// Where the online database is. Like the MapTiler key, the values come from
///   flutter run --dart-define-from-file=keys.json
/// Without them the app still works, but only on this phone.
class CloudConfig {
  CloudConfig._();

  static final url = const String.fromEnvironment('SUPABASE_URL').trim();
  static final publicKey =
      const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY').trim();

  /// Optional: the site key of a Cloudflare Turnstile widget (not secret).
  static final captchaKey = _onlyKeyCharacters(
      const String.fromEnvironment('TURNSTILE_SITE_KEY').trim());

  /// Optional: "on" once the project can send login codes by email.
  static const emailLogin = String.fromEnvironment('EMAIL_LOGIN') == 'on';

  /// The key is placed inside a web page, so refuse anything unexpected.
  static String _onlyKeyCharacters(String key) =>
      RegExp(r'^[0-9A-Za-z_-]+$').hasMatch(key) ? key : '';

  static bool get isUsable => isHttps(url) && isPublicKey(publicKey);

  /// Reports contain positions, so never send them over plain http.
  static bool isHttps(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.isScheme('https') && uri.host.isNotEmpty;
  }

  /// Supabase has two kinds of key. The *publishable* one is made to be inside
  /// apps. The *secret* one ignores every security rule, and anything inside
  /// an app can be extracted, so we refuse to start with it.
  static bool isPublicKey(String key) {
    if (key.startsWith('sb_publishable_')) return true;

    // Older projects use a JWT: three base64 parts separated by dots, whose
    // middle part says which role the key has.
    final parts = key.split('.');
    if (parts.length != 3) return false;
    try {
      final json = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      final payload = jsonDecode(json);
      return payload is Map && payload['role'] == 'anon';
    } on FormatException {
      return false;
    }
  }
}
