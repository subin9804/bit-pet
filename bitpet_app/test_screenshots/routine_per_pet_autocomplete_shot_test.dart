import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/record/data/food_catalog.dart';
import 'package:bitpet_app/features/routine/data/models/routine_models.dart';
import 'package:bitpet_app/features/routine/data/routine_repository.dart';
import 'package:bitpet_app/features/routine/presentation/per_pet_confirm_sheet.dart';
import 'harness.dart';

/// 개체별 완료 — 완료 체크 알약 + 적으면 저절로 켜짐 + 푸터 한 번 저장 (2026-12-22).
const _routine = TodayRoutine(
  id: 3, title: '저녁 급여', routineType: RoutineType.FEEDING,
  alarmTime: '19:00', isAlarmEnabled: false, totalPetCount: 3, completedPetCount: 1,
  petStatuses: [
    TodayPetStatus(petId: 1, petName: '까망이', speciesName: '볼파이톤', colorCode: '#3D2B1F', isCompleted: true, logId: 9),
    TodayPetStatus(petId: 2, petName: '노을이', speciesName: '레오파드게코', colorCode: '#E8A87C', isCompleted: false),
    TodayPetStatus(petId: 4, petName: '모카', speciesName: '크레스티드게코', colorCode: '#E8A87C', isCompleted: false),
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

/// 시트를 라우트로 띄워야 PopScope(닫기 확인)가 돈다
class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        enableDrag: false,
        backgroundColor: Colors.transparent,
        builder: (_) => const PerPetConfirmSheet(routine: _routine),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

final _ov = [routineRepositoryProvider.overrideWithValue(_FakeRepo())];

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) { await t.pump(const Duration(milliseconds: 100)); }
}

Future<void> _swipe(WidgetTester t) async {
  await t.drag(find.byType(PageView), const Offset(-300, 0));
  await _settle(t);
}

void main() {
  testWidgets('첫 개체(완료됨) — 다음만', (t) async {
    await shot(t, 'routine_perpet_closed', const _Host(), overrides: _ov,
        before: _settle);
  });

  testWidgets('둘째 개체 — 체크 꺼짐', (t) async {
    await shot(t, 'routine_perpet_off', const _Host(), overrides: _ov,
        before: (t) async {
      await _settle(t);
      await _swipe(t);
    });
  });

  testWidgets('둘째 개체에 메모 적음 — 체크 저절로 켜짐, 저장 1 · 다음', (t) async {
    await shot(t, 'routine_perpet_typed', const _Host(), overrides: _ov,
        before: (t) async {
      await _settle(t);
      await _swipe(t);
      await t.tap(find.text('메모').last, warnIfMissed: false);
      await _settle(t);
      await t.enterText(find.byType(TextField).last, '잘 먹음');
      await _settle(t);
      FocusManager.instance.primaryFocus?.unfocus();
      await _settle(t);
    });
  });

  testWidgets('마지막 개체 — 체크만 켬, ‹ + 2마리 저장', (t) async {
    await shot(t, 'routine_perpet_last', const _Host(), overrides: _ov,
        before: (t) async {
      await _settle(t);
      await _swipe(t);
      await t.tap(find.text('완료').hitTestable().last, warnIfMissed: false);
      await _settle(t);
      await _swipe(t);
      await t.tap(find.text('완료').hitTestable().last, warnIfMissed: false);
      await _settle(t);
    });
  });

  testWidgets('닫기 확인 — 2마리 저장할까요?', (t) async {
    await shot(t, 'routine_perpet_close_dialog', const _Host(), overrides: _ov,
        before: (t) async {
      await _settle(t);
      await _swipe(t);
      await t.tap(find.text('완료').hitTestable().last, warnIfMissed: false);
      await _settle(t);
      await _swipe(t);
      await t.tap(find.text('완료').hitTestable().last, warnIfMissed: false);
      await _settle(t);
      await t.tapAt(const Offset(200, 20)); // 바깥 탭
      await _settle(t);
    });
  });
}
