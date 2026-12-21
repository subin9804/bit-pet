import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/record/data/food_catalog.dart';
import 'package:bitpet_app/features/routine/data/models/routine_models.dart';
import 'package:bitpet_app/features/routine/data/routine_repository.dart';
import 'package:bitpet_app/features/routine/presentation/per_pet_confirm_sheet.dart';
import 'harness.dart';

/// 개체별 완료 — 적으면 '저장 시 완료', 자동 입력은 급여 칸 안쪽 (2026-12-21).
const _routine = TodayRoutine(
  id: 3, title: '저녁 급여', routineType: RoutineType.FEEDING,
  alarmTime: '19:00', isAlarmEnabled: false, totalPetCount: 2, completedPetCount: 0,
  petStatuses: [
    TodayPetStatus(petId: 1, petName: '까망이', speciesName: '볼파이톤', colorCode: '#3D2B1F', isCompleted: false),
    TodayPetStatus(petId: 2, petName: '노을이', speciesName: '레오파드게코', colorCode: '#E8A87C', isCompleted: false),
  ],
);

class _FakeRepo extends RoutineRepository {
  _FakeRepo() : super(Dio());
  @override
  Future<List<RoutineLog>> getLogs(int routineId) async => [
        RoutineLog(
          id: 9, routineId: 3, petId: 1, status: RoutineLogStatus.COMPLETED,
          executedAt: DateTime(2026, 12, 15), createdAt: DateTime(2026, 12, 15),
          feedItems: const [FeedFormData(foodType: FoodType.custom, customText: '냉동 마우스', sizeLabel: '1마리')],
        ),
      ];
}

Widget _sheet() => const Scaffold(
    body: Align(alignment: Alignment.bottomCenter,
        child: PerPetConfirmSheet(routine: _routine)));

void main() {
  testWidgets('펼치기 전 — 제목줄에 자동 입력 없음', (t) async {
    await shot(t, 'routine_perpet_closed', _sheet(),
        overrides: [routineRepositoryProvider.overrideWithValue(_FakeRepo())],
        before: (t) async {
      await t.pump(const Duration(milliseconds: 100));
    });
  });

  testWidgets('펼치고 메모 적음 — 저장 시 완료', (t) async {
    await shot(t, 'routine_perpet_typed', _sheet(),
        overrides: [routineRepositoryProvider.overrideWithValue(_FakeRepo())],
        before: (t) async {
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.text('급여 내용'));
      await t.pump(const Duration(milliseconds: 100));
      await t.ensureVisible(find.text('메모'));
      await t.pump();
      await t.tap(find.text('메모'), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 100));
      await t.enterText(find.byType(TextField).last, '잘 먹음');
      for (var i = 0; i < 3; i++) { await t.pump(const Duration(milliseconds: 100)); }
    });
  });
}
