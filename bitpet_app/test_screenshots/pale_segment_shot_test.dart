import 'package:bitpet_app/core/widgets/step_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

/// 성별 세그먼트 — 바꾸는 도중에도 선택 칸이 하나만 보이는지 (2026-12-20)
Widget _seg() {
  var v = '수컷';
  return Scaffold(
    body: Padding(
      padding: const EdgeInsets.all(24),
      child: StatefulBuilder(
        builder: (_, set) => PaleSegment(
          options: const ['수컷', '암컷', '미구분'],
          value: v,
          onChange: (x) => set(() => v = x),
        ),
      ),
    ),
  );
}

void main() {
  const size = Size(390, 120);
  testWidgets('세그먼트 전환 중', (t) async {
    await shot(t, 'pale_segment_mid', _seg(), size: size, before: (t) async {
      await t.tap(find.text('미구분'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
    });
  });
  testWidgets('세그먼트 전환 끝', (t) async {
    await shot(t, 'pale_segment_end', _seg(), size: size, before: (t) async {
      await t.tap(find.text('암컷'));
      await t.pumpAndSettle();
    });
  });
}
