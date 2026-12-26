import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/pet/data/models/pet_models.dart';
import 'package:bitpet_app/features/pet/providers/pet_provider.dart';
import 'package:bitpet_app/features/record/data/models/record_models.dart';
import 'package:bitpet_app/features/record/presentation/weight_screen.dart';
import 'package:bitpet_app/features/record/providers/record_provider.dart';
import 'harness.dart';

/// 개체 상세 → 몸무게. 새 기록에 메모 칸, 히스토리에 메모 줄 (2026-12-26).
void main() {
  final pet = Pet.fromJson({
    'id': 1, 'name': '루나', 'gender': 'FEMALE', 'speciesName': '크레스티드 게코',
  });
  final now = DateTime.now();
  WeightRecord w(int id, double g, int daysAgo, [String? memo]) => WeightRecord(
      id: id, petId: 1, weightG: g, source: 'MANUAL', memo: memo,
      measuredAt: now.subtract(Duration(days: daysAgo)));

  testWidgets('몸무게 화면 — 메모 입력·표시', (t) async {
    await shot(
      t,
      'weight_screen_memo',
      const WeightScreen(petId: 1),
      size: const Size(390, 1500),
      overrides: [
        petDetailProvider(1).overrideWith((ref) async => pet),
        weightListProvider(1).overrideWith((ref) async => [
              w(1, 42.5, 1, '탈피 직후'),
              w(2, 41, 8),
              w(3, 40.2, 15, '거식 3일째, 살짝 빠짐'),
            ]),
      ],
    );
  });
}
