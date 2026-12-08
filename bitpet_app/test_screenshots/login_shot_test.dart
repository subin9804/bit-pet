import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/auth/presentation/login_screen.dart';
import 'harness.dart';

/// 로그인 화면 — '로그인 상태 유지' 체크를 없앤 뒤 (2026-12-08). 이메일 폼을 펼친 모습
void main() {
  testWidgets('로그인 이메일 폼', (t) async {
    await shot(t, 'login_email', const LoginScreen(), before: (t) async {
      await t.tap(find.text('이메일로 로그인'));
      await t.pumpAndSettle();
    });
  });
}
