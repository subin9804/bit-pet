import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:bitpet_app/features/auth/presentation/agreement_screen.dart';
import 'package:bitpet_app/features/auth/presentation/login_screen.dart';
import 'package:bitpet_app/features/auth/providers/auth_provider.dart';
import 'fakes.dart';
import 'harness.dart';

/// 소셜 버튼이 가입·로그인 겸용이라는 안내, 소셜로 막 가입한 계정의 약관 화면 문구.
void main() {
  setUp(() => PackageInfo.setMockInitialValues(
      appName: 'tailog',
      packageName: 'me.tailog',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: ''));

  testWidgets('로그인 첫 화면', (t) async {
    await shot(t, 'login_social_hint', const LoginScreen(), overrides: loggedIn());
  });

  testWidgets('소셜로 막 가입 — 약관', (t) async {
    await shot(t, 'agreement_new_social', const AgreementScreen(), overrides: [
      ...loggedIn(),
      ageCheckNeededProvider.overrideWith((ref) => true),
    ]);
  });

  testWidgets('약관 개정 재동의', (t) async {
    await shot(t, 'agreement_reagree', const AgreementScreen(), overrides: [
      ...loggedIn(),
      ageCheckNeededProvider.overrideWith((ref) => false),
    ]);
  });
}
