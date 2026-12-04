import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/routine/data/models/routine_models.dart';
import 'package:bitpet_app/features/routine/presentation/bulk_confirm_sheet.dart';
import 'package:bitpet_app/features/routine/presentation/routine_form_screen.dart';
import 'harness.dart';

/// 루틴 '기록 남기기' 스위치 (2026-12-04). 끄면 회색 한 줄이 붙고, 체중 루틴은 스위치가 없다.
const _offRoutine = TodayRoutine(
  id: 9, title: '물그릇 확인', routineType: RoutineType.CLEANING,
  alarmTime: '09:00', isAlarmEnabled: false, totalPetCount: 2, completedPetCount: 0,
  recordEnabled: false,
  petStatuses: [
    TodayPetStatus(petId: 1, petName: '까망이', speciesName: '볼파이톤', colorCode: '#3D2B1F', isCompleted: false),
    TodayPetStatus(petId: 2, petName: '노을이', speciesName: '레오파드게코', colorCode: '#E8A87C', isCompleted: false),
  ],
);

void main() {
  testWidgets('기록 남기기 켬', (t) async {
    await shot(t, 'routine_record_on', const RoutineFormScreen(), pushed: true);
  });
  testWidgets('기록 남기기 끔 + 토스트', (t) async {
    await shot(t, 'routine_record_off', const RoutineFormScreen(), pushed: true,
        before: (t) async {
      await t.tap(find.text('기록 남기기'));
      for (var i = 0; i < 5; i++) { await t.pump(const Duration(milliseconds: 100)); }
    });
  });
  testWidgets('체중 루틴은 스위치 없음', (t) async {
    await shot(t, 'routine_record_weight', const RoutineFormScreen(), pushed: true,
        before: (t) async {
      await t.tap(find.text('체중').first);
      for (var i = 0; i < 5; i++) { await t.pump(const Duration(milliseconds: 100)); }
    });
  });
  testWidgets('기록 끈 루틴 모두 완료 시트', (t) async {
    await shot(t, 'routine_record_off_bulk',
        const Scaffold(body: Align(alignment: Alignment.bottomCenter,
            child: BulkConfirmSheet(routine: _offRoutine))));
  });
}
