// 랜딩(tailog.me) 히어로 폰 목업에 넣는 홈 화면 컷.
//
// 빈칸 없이 보이도록 루틴·캘린더 점을 가짜 데이터로 채운다 (2026-12-02).
// 상단 워드마크(Image.asset)는 테스트에서 비동기로 풀려 그냥 찍으면 빈 헤더가 된다 —
// 찍기 전에 실제 시간으로 디코딩을 기다린다.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/core/mock/mock_repositories.dart';
import 'package:bitpet_app/features/home/presentation/dashboard_tab.dart';
import 'package:bitpet_app/features/home/presentation/home_screen.dart';
import 'package:bitpet_app/features/record/data/models/record_models.dart';
import 'package:bitpet_app/features/record/providers/record_provider.dart';
import 'package:bitpet_app/features/routine/data/models/routine_models.dart';
import 'package:bitpet_app/features/routine/data/routine_repository.dart';
import 'fakes.dart';
import 'harness.dart';

TodayPetStatus _p(int id, String name, bool done) => TodayPetStatus(
    petId: id, petName: name, speciesName: '레오파드 게코', isCompleted: done);

const _names = ['레오', '루나', '솔', '모래', '보리', '콩이'];

class _BusyRoutines extends MockRoutineRepository {
  @override
  Future<List<TodayRoutine>> getTodayRoutines() async => [
        TodayRoutine(
          id: 1, title: '저녁 급여', routineType: RoutineType.FEEDING,
          alarmTime: '20:00', isAlarmEnabled: true,
          totalPetCount: 6, completedPetCount: 4,
          petStatuses: [for (final (i, n) in _names.indexed) _p(i + 1, n, i < 4)],
        ),
        TodayRoutine(
          id: 2, title: '체중 재기', routineType: RoutineType.WEIGHT,
          alarmTime: '10:00', isAlarmEnabled: true,
          totalPetCount: 3, completedPetCount: 0,
          petStatuses: [_p(1, '레오', false), _p(2, '루나', false), _p(3, '솔', false)],
        ),
        TodayRoutine(
          id: 3, title: '케이지 청소', routineType: RoutineType.CLEANING,
          alarmTime: '09:00', isAlarmEnabled: true,
          totalPetCount: 6, completedPetCount: 6,
          petStatuses: [for (final (i, n) in _names.indexed) _p(i + 1, n, true)],
        ),
      ];
}

/// 이번 달 오늘까지 + 지난 날 전부에 점을 찍는다 (미래 날짜엔 기록이 있을 수 없다).
List<CalendarDay> _dots(String ym) {
  const pattern = <List<String>>[
    ['FEEDING'], ['FEEDING', 'WEIGHT'], ['CLEANING'], ['FEEDING', 'MEMO'],
    [], ['FEEDING', 'CLEANING'], ['WEIGHT', 'MEMO'],
  ];
  final now = DateTime.now();
  final cur = '${now.year}-${now.month.toString().padLeft(2, '0')}';
  final last = ym == cur ? now.day : 30;
  return [
    for (var d = 1; d <= last; d++)
      if (pattern[d % pattern.length].isNotEmpty)
        CalendarDay(date: '$ym-${d.toString().padLeft(2, '0')}',
            categories: pattern[d % pattern.length]),
  ];
}

Future<void> _decodeImages(WidgetTester t) async {
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  await t.pump();
}

void main() {
  testWidgets('홈 — 랜딩 목업용', (t) async {
    await shot(t, 'home_landing',
        const HomeScreen(location: '/', child: DashboardTab()),
        overrides: [
          ...loggedIn(),
          ...buildMockOverrides(),
          routineRepositoryProvider.overrideWithValue(_BusyRoutines()),
          homeCalendarProvider.overrideWith((ref, ym) async => _dots(ym)),
        ],
        before: (t) async {
          // 월초엔 지난 날이 거의 없어 달력이 빈다 — 꽉 찬 지난달을 보여 준다
          final prev = find.byIcon(Icons.chevron_left);
          if (prev.evaluate().isNotEmpty) {
            await t.tap(prev.first, warnIfMissed: false);
            for (var i = 0; i < 30; i++) {
              await t.pump(const Duration(milliseconds: 100));
            }
          }
          await _decodeImages(t);
        });
  });
}
