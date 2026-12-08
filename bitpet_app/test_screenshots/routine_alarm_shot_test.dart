import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/core/mock/mock_repositories.dart';
import 'package:bitpet_app/features/routine/data/models/routine_models.dart';
import 'package:bitpet_app/features/routine/data/routine_repository.dart';
import 'package:bitpet_app/features/routine/presentation/routine_alarm_screen.dart';
import 'harness.dart';

/// 루틴 알람 화면 (2026-12-08) — 알림을 누르거나 잠금화면에 뜨는 화면.
TodayPetStatus _p(int id, String name, bool done) => TodayPetStatus(
    petId: id, petName: name, speciesName: '레오파드 게코', isCompleted: done);

class _Routines extends MockRoutineRepository {
  @override
  Future<List<TodayRoutine>> getTodayRoutines() async => [
        TodayRoutine(
          id: 7, title: '저녁 급여', routineType: RoutineType.FEEDING,
          alarmTime: '20:00', isAlarmEnabled: true,
          totalPetCount: 5, completedPetCount: 1,
          petStatuses: [
            _p(1, '레오', true), _p(2, '루나', false), _p(3, '솔', false),
            _p(4, '모래', false), _p(5, '보리', false),
          ],
        ),
      ];
}

/// 로고 PNG 는 테스트에서 미리 읽어 둬야 찍힌다
Future<void> _precache(WidgetTester t) async {
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await t.pump();
}

void main() {
  testWidgets('알람 화면 — 루틴 찾음', (t) async {
    await shot(t, 'routine_alarm',
        const RoutineAlarmScreen(data: {
          'routineId': '7', 'notificationId': '1',
          'title': '루틴 알림', 'body': '저녁 급여 할 시간이에요', 'alertMode': 'SOUND',
        }),
        overrides: [routineRepositoryProvider.overrideWithValue(_Routines())],
        before: _precache);
  });

  testWidgets('알람 화면 — 루틴 못 찾음(푸시 문구만)', (t) async {
    await shot(t, 'routine_alarm_fallback',
        const RoutineAlarmScreen(data: {
          'routineId': '99', 'title': '저녁 급여', 'body': '레오 외 4마리 급여 시간이에요',
        }),
        overrides: [routineRepositoryProvider.overrideWithValue(_Routines())],
        before: _precache);
  });
}
