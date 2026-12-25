import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/road_incident.dart';
import '../utils/email_link.dart';
import '../utils/cloud_config.dart';
import 'incident_store.dart';
import 'push_channel.dart';

/// The real database. The rules that keep data safe are on the server, in
/// supabase/migrations; nothing here is relied on for security.
class SupabaseStore implements IncidentStore, PushServer {
  SupabaseStore._(this._client, this._captcha);

  final SupabaseClient _client;

  /// Shows the "are you a person" check, see captcha_dialog.dart.
  final Future<String?> Function() _captcha;
  bool _captchaCancelled = false;
  String? _previousToken;
  Future<void>? _signingIn;

  static const _storage = FlutterSecureStorage();
  static const _pendingKey = 'pending_changes';
  static const _timeout = Duration(seconds: 15);

  static Future<SupabaseStore> open(
      {required Future<String?> Function() captcha}) async {
    if (!CloudConfig.isUsable) {
      throw StateError('Use an https URL and the PUBLISHABLE key, '
          'never the secret or service_role key.');
    }
    await Supabase.initialize(
      url: CloudConfig.url,
      publishableKey: CloudConfig.publicKey,
      authOptions: const FlutterAuthClientOptions(
        localStorage: _SecureSessionStorage(_storage),
        // We have no login links, so don't accept a session from one.
        detectSessionInUri: false,
      ),
    );
    return SupabaseStore._(Supabase.instance.client, captcha);
  }

  /// Each phone gets an anonymous account: no email or name is collected.
  /// The shared Future stops two calls from creating two accounts.
  Future<void> _ensureSignedIn() {
    if (_client.auth.currentSession != null) return Future.value();
    return _signingIn ??=
        _signInAnonymously().whenComplete(() => _signingIn = null);
  }

  Future<void> _signInAnonymously() async {
    // After "Not now", don't ask again at every sync, only after a restart.
    if (_captchaCancelled) throw TimeoutException('No security check');
    final proof = await _captcha();
    if (proof == null && CloudConfig.captchaKey.isNotEmpty) {
      _captchaCancelled = true;
      throw TimeoutException('No security check');
    }
    await _client.auth.signInAnonymously(captchaToken: proof).timeout(_timeout);
  }

  @override
  String? get accountEmail {
    final email = _client.auth.currentUser?.email;
    return email == null || email.isEmpty ? null : email;
  }

  /// Where the link in the email leads: back to this page. Phones have no
  /// page, so there the link or code is pasted into the app.
  String? get _emailRedirect =>
      kIsWeb ? Uri.base.replace(query: '', fragment: '').toString() : null;

  @override
  Future<bool> sendEmailCode(String email) async {
    await _ensureSignedIn();
    try {
      await _client.auth
          .updateUser(UserAttributes(email: email),
              emailRedirectTo: _emailRedirect)
          .timeout(_timeout);
      return false;
    } on AuthException catch (e) {
      if (e.code != 'email_exists') rethrow;
    }
    await _client.auth
        .signInWithOtp(
            email: email,
            shouldCreateUser: false,
            emailRedirectTo: _emailRedirect,
            captchaToken: await _captcha())
        .timeout(_timeout);
    return true;
  }

  @override
  Future<void> verifyEmailCode(String email, String code,
      {required bool hasAccount}) async {
    final previous = _client.auth.currentSession;
    final type = hasAccount ? OtpType.email : OtpType.emailChange;
    final link = EmailLink.parse(code);
    if (link == null) {
      await _client.auth
          .verifyOTP(email: email, token: code, type: type)
          .timeout(_timeout);
    } else if (link.token != null) {
      await _client.auth
          .verifyOTP(tokenHash: link.token, type: type)
          .timeout(_timeout);
    } else if (link.loginCode != null) {
      await _client.auth
          .exchangeCodeForSession(link.loginCode!)
          .timeout(_timeout);
    } else {
      throw const FormatException('Not a login link');
    }
    _rememberPrevious(previous);
  }

  @override
  Future<bool> finishEmailLink(String loginCode) async {
    final previous = _client.auth.currentSession;
    await _client.auth.exchangeCodeForSession(loginCode).timeout(_timeout);
    return _rememberPrevious(previous);
  }

  /// Returns true when another account is signed in now than in [previous].
  bool _rememberPrevious(Session? previous) {
    if (previous == null || previous.user.id == userId) return false;
    if (previous.user.isAnonymous) _previousToken = previous.accessToken;
    return true;
  }

  @override
  Future<void> refreshAccount() =>
      _client.auth.refreshSession().timeout(_timeout);

  // ---- Notifications on the web ----

  @override
  String? get userId => _client.auth.currentUser?.id;

  @override
  Future<String> pushPublicKey() async {
    final response = await _client.functions
        .invoke('notify-traffic', method: HttpMethod.get)
        .timeout(_timeout);
    return (response.data as Map)['publicKey'] as String;
  }

  @override
  Future<void> savePush(
          {required String endpoint,
          required String p256dh,
          required String auth,
          required Set<String> topics}) =>
      _client.rpc<void>('save_web_push', params: {
        'p_endpoint': endpoint,
        'p_p256dh': p256dh,
        'p_auth': auth,
        'p_topics': topics.toList(),
      }).timeout(_timeout);

  @override
  Future<void> deletePush(String endpoint) async {
    if (_client.auth.currentSession == null) return; // Deleted with it.
    await _client.rpc<void>('delete_web_push',
        params: {'p_endpoint': endpoint}).timeout(_timeout);
  }

  @override
  Future<void> discardPreviousAccount() async {
    final token = _previousToken;
    if (token == null) return;
    _previousToken = null;
    // A separate client, because the main one is signed in as someone else.
    final client = SupabaseClient(CloudConfig.url, CloudConfig.publicKey,
        accessToken: () async => token);
    try {
      await client.rpc<void>('delete_my_account').timeout(_timeout);
    } finally {
      await client.dispose();
    }
  }

  @override
  Future<void> signOut() => _client.auth.signOut(scope: SignOutScope.local);

  @override
  Future<List<RoadIncident>> fetchMine() async {
    await _ensureSignedIn();
    // No user filter needed: the server only returns our own rows.
    final rows = await _client
        .from('incidents')
        .select()
        .order('recorded_at', ascending: false)
        .limit(1000)
        .timeout(_timeout);
    return rows.map(RoadIncident.fromRow).toList();
  }

  @override
  Future<List<RoadIncident>> fetchNearby(
      double latitude, double longitude) async {
    await _ensureSignedIn();
    final rows = await _client.rpc<List<dynamic>>('nearby_incidents', params: {
      // 3 decimals is about 100 m: enough to find reports, without telling
      // the server exactly where you are.
      'p_latitude': double.parse(latitude.toStringAsFixed(3)),
      'p_longitude': double.parse(longitude.toStringAsFixed(3)),
    }).timeout(_timeout);
    return rows
        .cast<Map<String, dynamic>>()
        .map(RoadIncident.fromNearbyRow)
        .toList();
  }

  @override
  Future<void> send(PendingChange change) async {
    await _ensureSignedIn();
    try {
      switch (change.kind) {
        case ChangeKind.insert:
          await _insert(change.incident);
        case ChangeKind.update:
          await _update(change.incident);
        case ChangeKind.delete:
          await _client
              .from('incidents')
              .delete()
              .eq('id', change.incident.id)
              .timeout(_timeout);
      }
    } on PostgrestException catch (e) {
      // Postgres error codes: 22xxx = bad value, 23514 = failed a check.
      final code = e.code ?? '';
      if (code.startsWith('22') || code == '23514') throw ChangeRejected();
      rethrow;
    }
  }

  Future<void> _insert(RoadIncident incident) async {
    try {
      await _client.from('incidents').insert(incident.toRow()).timeout(_timeout);
    } on PostgrestException catch (e) {
      // 23505 = this id exists: an earlier try worked but we never got the
      // answer. Just make sure later edits are saved too.
      if (e.code != '23505') rethrow;
      await _update(incident);
    }
  }

  Future<void> _update(RoadIncident incident) => _client
      .from('incidents')
      .update({'type': incident.type.name, 'place_name': incident.placeName})
      .eq('id', incident.id)
      .timeout(_timeout);

  @override
  Future<void> vote(String incidentId, bool stillThere) async {
    await _ensureSignedIn();
    await _client.rpc<void>('vote_on_incident', params: {
      'p_incident_id': incidentId,
      'p_still_there': stillThere,
    }).timeout(_timeout);
  }

  @override
  Future<void> deleteAccount() async {
    if (_client.auth.currentSession == null) return; // Nothing online yet.
    await _client.rpc<void>('delete_my_account').timeout(_timeout);
    try {
      // The account is gone: also forget its login on this phone. The next
      // sync creates a new, empty account.
      await _client.auth.signOut(scope: SignOutScope.local);
    } on AuthException {
      // The server no longer knows this login, which is what we want.
    }
  }

  @override
  Future<List<PendingChange>> loadPending() async {
    final text = await _storage.read(key: _pendingKey);
    if (text == null) return [];
    try {
      return [
        for (final json in jsonDecode(text) as List)
          PendingChange.fromJson(json as Map<String, dynamic>),
      ];
    } catch (_) {
      // Unreadable (e.g. written by another app version). Drop it, or the
      // database would stay off forever.
      await _storage.delete(key: _pendingKey);
      return [];
    }
  }

  @override
  Future<void> savePending(List<PendingChange> changes) => changes.isEmpty
      ? _storage.delete(key: _pendingKey)
      : _storage.write(
          key: _pendingKey,
          value: jsonEncode([for (final c in changes) c.toJson()]));
}

/// Keeps the login session encrypted (Android Keystore) instead of in the
/// plain-text preferences file Supabase uses by default.
class _SecureSessionStorage extends LocalStorage {
  const _SecureSessionStorage(this._storage);

  final FlutterSecureStorage _storage;
  static const _key = 'supabase_session';

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() => _storage.containsKey(key: _key);

  @override
  Future<String?> accessToken() => _storage.read(key: _key);

  @override
  Future<void> persistSession(String persistSessionString) =>
      _storage.write(key: _key, value: persistSessionString);

  @override
  Future<void> removePersistedSession() => _storage.delete(key: _key);
}
