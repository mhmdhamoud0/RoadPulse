import 'package:web/web.dart' as web;

/// After opening the link in a login email, the browser comes back here with
/// a one-time code (or an error) in the address. This reads it and removes it
/// from the address bar, so that reloading doesn't use it twice.
({String? code, bool failed}) takeEmailLinkResult() {
  final address = Uri.base;
  final code = address.queryParameters['code'];
  final failed = address.fragment.contains('error_code=') ||
      address.queryParameters.containsKey('error_code');
  if (code != null || failed) {
    web.window.history.replaceState(null, '', address.path);
  }
  return (code: code, failed: failed);
}
