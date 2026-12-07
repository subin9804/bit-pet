import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/core/db/ui_prefs.dart';
import 'package:bitpet_app/features/pet/data/models/pet_models.dart';
import 'package:bitpet_app/features/pet/data/pet_group_repository.dart';
import 'package:bitpet_app/features/pet/data/pet_repository.dart';
import 'package:bitpet_app/features/pet/presentation/group/pet_group_screen.dart';
import 'package:bitpet_app/features/pet/presentation/pet_list_screen.dart';
import 'package:bitpet_app/features/pet/presentation/widgets/pet_info_grid.dart';
import 'fakes.dart';
import 'harness.dart';

Pet _pet(int id, String name, int speciesId, String species, String sub,
        String gender,
        {double? w, int? groupId, String? groupName, List<String>? morphs}) =>
    Pet(
      id: id, serialNo: 'K7M2Q$id', speciesId: speciesId, speciesName: species,
      speciesCategory: 'R', speciesSubcategory: sub, name: name, gender: gender,
      latestWeightG: w, groupId: groupId, groupName: groupName,
      hatchingDate: DateTime(2025, 3 + id, 10),
      adoptionDate: DateTime(2025, 6, 1),
      morphs: [
        for (final (i, m) in (morphs ?? ['노멀']).indexed)
          Morph(id: id * 10 + i, speciesId: speciesId, nameKo: m),
      ],
    );

final _pets = [
  _pet(1, '루나', 1, '레오파드 게코', 'GECKO', 'FEMALE', w: 62.4, groupId: 1, groupName: '1번 랙'),
  _pet(2, '모찌', 2, '크레스티드 게코', 'GECKO', 'MALE', w: 38.1, groupId: 2, groupName: '브리딩 라인 A'),
  _pet(3, '보리', 3, '볼 파이톤', 'SNAKE', 'MALE', w: 1240),
  _pet(4, '콩이', 1, '레오파드 게코', 'GECKO', 'UNKNOWN', w: 21.7, groupId: 1, groupName: '1번 랙'),
  _pet(5, '꼬북', 4, '러시안 육지거북', 'TURTLE', 'FEMALE', w: 410),
];

class _FakeGroupRepo extends PetGroupRepository {
  _FakeGroupRepo() : super(Dio());
  @override
  Future<List<PetGroup>> list() async => const [
        PetGroup(id: 1, name: '1번 랙', petCount: 2),
        PetGroup(id: 2, name: '브리딩 라인 A', petCount: 1),
        PetGroup(id: 3, name: '분양 예정', petCount: 0),
      ];
}

List<Override> _ov() => [
      ...loggedIn(),
      petRepositoryProvider.overrideWithValue(FakePetRepo(_pets)),
      petGroupRepositoryProvider.overrideWithValue(_FakeGroupRepo()),
    ];

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('그룹 — 목록 갤러리', (t) async {
    await shot(t, 'group_list_grid', const PetListScreen(), overrides: _ov());
  });

  testWidgets('그룹 — 좁은 폰 헤더', (t) async {
    await shot(t, 'group_list_narrow', const PetListScreen(),
        overrides: _ov(), size: const Size(360, 740));
  });

  // 종 이름이 길면 글자를 줄여 한 줄에 맞춘다 — 좁은 폰 + OS 글자 크기 1.15배에서 확인
  testWidgets('갤러리 — 긴 종 이름', (t) async {
    final pets = [
      _pet(1, '루나', 4, '러시안 육지거북', 'TURTLE', 'FEMALE'),
      _pet(2, '모찌', 2, '크레스티드 게코', 'GECKO', 'MALE'),
      _pet(3, '보리', 5, '가고일 게코', 'GECKO', 'MALE'),
      _pet(4, '콩이', 6, '블루텅 스킨크', 'LIZARD', 'UNKNOWN'),
      _pet(5, '꼬북', 7, '헤르만 육지거북', 'TURTLE', 'FEMALE'),
      _pet(6, '솔', 8, '오스트레일리안 워터드래곤', 'LIZARD', 'MALE'),
    ];
    await shot(
      t, 'grid_long_species',
      Builder(
        builder: (c) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(1.15)),
          child: const PetListScreen(),
        ),
      ),
      size: const Size(360, 740),
      overrides: [
        ...loggedIn(),
        petRepositoryProvider.overrideWithValue(FakePetRepo(pets)),
        petGroupRepositoryProvider.overrideWithValue(_FakeGroupRepo()),
      ],
    );
  });

  testWidgets('그룹 — 목록 1열', (t) async {
    await shot(t, 'group_list_rows', const PetListScreen(), overrides: _ov(),
        before: (t) async {
      final c = ProviderScope.containerOf(t.element(find.byType(PetListScreen)));
      c.read(petListGridProvider.notifier).set(false);
      await _settle(t);
    });
  });

  testWidgets('그룹 — 고르기 시트', (t) async {
    await shot(t, 'group_pick_sheet', const PetListScreen(), overrides: _ov(),
        before: (t) async {
      await t.tap(find.text('그룹'));
      await _settle(t);
    });
  });

  testWidgets('그룹 — 하나 골랐을 때', (t) async {
    await shot(t, 'group_filtered', const PetListScreen(), overrides: _ov(),
        before: (t) async {
      await t.tap(find.text('그룹'));
      await _settle(t);
      await t.tap(find.text('1번 랙').last);
      await _settle(t);
    });
  });

  testWidgets('그룹 — 관리 화면', (t) async {
    await shot(t, 'group_manage', const PetGroupScreen(),
        overrides: _ov(), pushed: true);
  });

  testWidgets('그룹 — 새 그룹 시트', (t) async {
    await shot(t, 'group_name_sheet', const PetGroupScreen(),
        overrides: _ov(), pushed: true, before: (t) async {
      await t.tap(find.text('새 그룹 만들기'));
      await _settle(t);
    });
  });

  testWidgets('그룹 — 프로필 정보 카드', (t) async {
    await shot(
      t,
      'group_info_grid',
      Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              PetInfoGrid(pet: _pets[0], petId: 1),
              const SizedBox(height: 16),
              PetInfoGrid(pet: _pets[2], petId: 3),
              const SizedBox(height: 16),
              PetInfoGrid(
                pet: _pet(6, '마카', 1, '레오파드 게코', 'GECKO', 'FEMALE',
                    groupId: 2,
                    groupName: '브리딩 라인 A',
                    morphs: ['슈퍼 마카로니', '트렘퍼 알비노', '이클립스', '탠저린']),
                petId: 6,
              ),
            ]),
          ),
        ),
      ),
      overrides: _ov(),
    );
  });
}
