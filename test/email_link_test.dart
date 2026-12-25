import 'package:flutter_test/flutter_test.dart';
import 'package:roadpulse_app/utils/email_link.dart';

void main() {
  test('reads the link from the email', () {
    final link = EmailLink.parse(' https://x.supabase.co/auth/v1/verify'
        '?token=pkce_abc&type=magiclink&redirect_to=http://localhost ')!;
    expect(link.token, 'pkce_abc');
    expect(link.type, 'magiclink');
    expect(link.loginCode, isNull);
  });

  test('reads the address after opening the link', () {
    expect(EmailLink.parse('http://localhost:8081/?code=123')!.loginCode, '123');
  });

  test('a typed code is not a link', () {
    expect(EmailLink.parse('123456'), isNull);
    expect(EmailLink.parse('not a link'), isNull);
  });
}
