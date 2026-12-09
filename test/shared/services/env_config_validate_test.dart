import 'package:al_batal_elite/shared/services/env_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('validate reports both missing compile-time Supabase values', () {
    final missing = EnvConfig.validate();

    expect(EnvConfig.supabaseUrl, isEmpty);
    expect(EnvConfig.supabaseAnonKey, isEmpty);
    expect(missing, contains('SUPABASE_URL'));
    expect(missing, contains('SUPABASE_ANON_KEY'));
  });

  // P1-17: WEB_BASE_URL is required with NO production default (the
  // owner does not own the previously hardcoded domain). A build that
  // forgets the define must fail validate() loudly instead of silently
  // pointing share links and auth redirects at a wrong origin. This
  // test run has no WEB_BASE_URL define, so the value is empty and
  // validate() must name it.
  test('validate fails loudly when WEB_BASE_URL define is missing', () {
    final missing = EnvConfig.validate();

    expect(EnvConfig.webBaseUrl, isEmpty);
    expect(missing, contains('WEB_BASE_URL'));
  });
}
