import 'package:flutter_test/flutter_test.dart';
import 'package:money_vibe/config/neon_config.dart';

void main() {
  const auth = 'https://ep-test.neonauth.aws.neon.tech/neondb/auth';
  const init = '$auth/sign-in/social/init?token=example';
  final config = NeonConfig.standalone(
    'https://ep-test.apirest.aws.neon.tech/neondb/rest/v1',
    auth,
    '',
  );

  test('accepts Google directly and the configured Neon OAuth initializer', () {
    expect(config.allowsGoogleRedirect(Uri.parse(init)), isTrue);
    expect(
      config.allowsGoogleRedirect(
        Uri.parse('https://accounts.google.com/o/oauth2/v2/auth'),
      ),
      isTrue,
    );
  });

  test('rejects unrelated origins, databases and invalid OAuth paths', () {
    for (final value in [
      init.replaceFirst('https:', 'http:'),
      init.replaceFirst('ep-test', 'ep-other'),
      init.replaceFirst('neondb', 'other'),
      init.replaceFirst('.tech/', '.tech:8443/'),
      init.replaceFirst('/init?', '/other?'),
      init.split('?').first,
      'https://accounts.google.com.evil.example/',
      'https://evil.example@accounts.google.com/',
      '/sign-in/social/init?token=example',
    ]) {
      expect(
        config.allowsGoogleRedirect(Uri.parse(value)),
        isFalse,
        reason: value,
      );
    }
  });
}
