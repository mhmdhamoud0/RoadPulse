/// What a login email contains: a code to type, or a link. Links carry either
/// a token, or (after opening them) a one-time login code.
class EmailLink {
  const EmailLink({this.token, this.type, this.loginCode});

  final String? token;

  /// "magiclink" or "email_change".
  final String? type;
  final String? loginCode;

  /// Null when [text] is not a link, so probably a typed code.
  static EmailLink? parse(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null || !uri.isScheme('http') && !uri.isScheme('https')) {
      return null;
    }
    final query = uri.queryParameters;
    return EmailLink(
      token: query['token_hash'] ?? query['token'],
      type: query['type'],
      loginCode: query['code'],
    );
  }
}
