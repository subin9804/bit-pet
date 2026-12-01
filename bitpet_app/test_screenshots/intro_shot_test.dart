// 처음 켤 때 소개 3장 — 폰 목업 이미지가 제목·본문과 어울리는지, 작은 폰에서 안 넘치는지.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/splash/presentation/intro_screen.dart';
import 'harness.dart';

/// Image.asset 은 테스트에서 비동기로 풀린다 — 실제 시간으로 디코딩을 기다린 뒤 다시 그린다.
Future<void> _decodeImages(WidgetTester t) async {
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await t.pump();
}

Future<void> _swipe(WidgetTester t, int times) async {
  for (var i = 0; i < times; i++) {
    await t.tap(find.text('다음'));
    // 페이지 넘김은 애니메이션이라 프레임을 여러 번 흘려야 끝난다
    for (var f = 0; f < 10; f++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }
  await _decodeImages(t);
}

void main() {
  testWidgets('소개 1장', (t) async {
    await shot(t, 'intro_1', const IntroScreen(), before: _decodeImages);
  });
  testWidgets('소개 2장', (t) async {
    await shot(t, 'intro_2', const IntroScreen(), before: (t) => _swipe(t, 1));
  });
  testWidgets('소개 3장', (t) async {
    await shot(t, 'intro_3', const IntroScreen(), before: (t) => _swipe(t, 2));
  });
  testWidgets('소개 1장 — 작은 폰', (t) async {
    await shot(t, 'intro_1_small', const IntroScreen(),
        size: const Size(360, 640), before: _decodeImages);
  });
}
