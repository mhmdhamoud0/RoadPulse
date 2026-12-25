/// One way to receive notifications: Firebase on phones, or the browser's own
/// push system on the web. See [NotificationService].
abstract class PushChannel {
  /// Prepares the channel. Returns false when it can't work here.
  Future<bool> init();

  /// Who the subscriptions belong to. When it changes, they must be saved
  /// again. Null when nobody is signed in yet.
  String? get owner;

  /// Asks the user. Returns false when they (or the device) don't allow it.
  Future<bool> askPermission();

  /// False when the user blocked notifications after turning them on here.
  bool get isAllowed;

  /// Changes the map squares from [old] to [wanted].
  Future<void> follow(Set<String> old, Set<String> wanted);

  Future<void> stop(Set<String> topics);
}

/// What the web version needs from our server.
abstract class PushServer {
  String? get userId;
  Future<String> pushPublicKey();
  Future<void> savePush(
      {required String endpoint,
      required String p256dh,
      required String auth,
      required Set<String> topics});
  Future<void> deletePush(String endpoint);
}
