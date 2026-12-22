import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/record/data/food_catalog.dart';
import 'package:bitpet_app/features/routine/data/models/routine_models.dart';
import 'package:bitpet_app/features/routine/data/routine_repository.dart';
import 'package:bitpet_app/features/routine/presentation/bulk_confirm_sheet.dart';
import 'harness.dart';

/// '모두 완료' 일괄 자동 입력 — 개체마다 자기 직전 급여 (2026-12-16).
const _routine = TodayRoutine(
  id: 3, title: '저녁 급여', routineType: RoutineType.FEEDING,
  alarmTime: '19:00', isAlarmEnabled: false, totalPetCount: 3, completedPetCount: 0,
  petStatuses: [
    TodayPetStatus(petId: 1, petName: '까망이', speciesName: '볼파이톤', colorCode: '#3D2B1F', isCompleted: false),
    TodayPetStatus(petId: 2, petName: '노을이', speciesName: '레오파드게코', colorCode: '#E8A87C', isCompleted: false),
    TodayPetStatus(petId: 3, petName: '새싹이', speciesName: '레오파드게코', colorCode: '#E8A87C', isCompleted: false),
  ],
);

RoutineLog _log(int id, int petId, String food, String amount) => RoutineLog(
      id: id, routineId: 3, petId: petId, status: RoutineLogStatus.COMPLETED,
      executedAt: DateTime(2026, 12, 15), createdAt: DateTime(2026, 12, 15),
      feedItems: [FeedFormData(foodType: FoodType.custom, customText: food, sizeLabel: amount)],
    );

class _FakeRepo extends RoutineRepository {
  _FakeRepo() : super(Dio());
  @override
  Future<List<RoutineLog>> getLogs(int routineId) async => [
        _log(10, 2, '귀뚜라미', '5마리'), // 최신 — 예전엔 이게 모두에게 들어갔다
        _log(9, 1, '냉동 마우스', '1마리'),
        _log(8, 2, '밀웜', '3마리'),
      ];
}

void main() {
  testWidgets('일괄 자동 입력 — 개체별', (t) async {
    await shot(t, 'routine_bulk_autofill',
        const Scaffold(body: Align(alignment: Alignment.bottomCenter,
            child: BulkConfirmSheet(routine: _routine))),
        overrides: [routineRepositoryProvider.overrideWithValue(_FakeRepo())],
        before: (t) async {
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.text('급여 내용'));
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.text('마리마다 직전 급여 불러오기'));
      for (var i = 0; i < 5; i++) { await t.pump(const Duration(milliseconds: 100)); }
    });
  });
  testWidgets('대상 개체 칩 — 사진 없음', (t) async {
    await shot(t, 'routine_bulk_targets',
        const Scaffold(body: Align(alignment: Alignment.bottomCenter,
            child: BulkConfirmSheet(routine: _routine))),
        overrides: [routineRepositoryProvider.overrideWithValue(_FakeRepo())],
        before: (t) async {
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.text('대상 개체'));
      for (var i = 0; i < 5; i++) { await t.pump(const Duration(milliseconds: 100)); }
    });
  });
}
