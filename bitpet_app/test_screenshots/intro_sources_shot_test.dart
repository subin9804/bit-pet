// 소개 3장(assets/intro/*) 폰 목업의 원본 화면 — 빈칸 없이 가짜 데이터를 꽉 채운 컷.
//
// 여기서 뽑은 PNG 를 폰 틀에 넣어 assets/intro/intro_records·today·share.png 를 굽는다.
// 다른 화면 테스트의 표본(빈 입양일·로딩 중 기록 등)은 검수용이라 일부러 비워 둔 곳이 있어
// 소개용은 따로 둔다.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/core/mock/mock_repositories.dart';
import 'package:bitpet_app/features/home/presentation/dashboard_tab.dart';
import 'package:bitpet_app/features/home/presentation/home_screen.dart';
import 'package:bitpet_app/features/nfc/data/models/tag_models.dart';
import 'package:bitpet_app/features/nfc/presentation/nfc_pet_profile_view.dart';
import 'package:bitpet_app/features/pet/data/models/pet_models.dart';
import 'package:bitpet_app/features/pet/presentation/pet_detail_screen.dart';
import 'package:bitpet_app/features/pet/providers/pet_provider.dart';
import 'package:bitpet_app/features/pet/share/data/models/share_models.dart';
import 'package:bitpet_app/features/pet/share/presentation/share_hub_screen.dart';
import 'package:bitpet_app/features/pet/share/providers/share_provider.dart';
import 'package:bitpet_app/features/record/data/models/record_models.dart';
import 'package:bitpet_app/features/record/data/record_repository.dart';
import 'package:bitpet_app/features/record/providers/record_provider.dart';
import 'package:bitpet_app/features/routine/data/models/routine_models.dart';
import 'package:bitpet_app/features/routine/data/routine_repository.dart';
import 'fakes.dart';
import 'harness.dart';

final _now = DateTime.now();
DateTime _ago(int days) => _now.subtract(Duration(days: days));

// ── 1장: 개체 상세 ─────────────────────────────────────────────
class _LunaRecords extends MockRecordRepository {
  @override
  Future<List<WeightRecord>> getWeights(int petId) async => [
        for (final (i, g) in [42.5, 41.8, 40.9, 39.6, 38.2, 36.9, 35.1].indexed)
          WeightRecord(
              id: i + 1, petId: petId, weightG: g,
              measuredAt: _ago(3 + i * 14), source: 'MANUAL'),
      ];

  @override
  Future<List<TimelineItem>> getTimeline(int petId,
      {String? from, String? to, List<String>? categories, int limit = 20}) async {
    final all = [
      TimelineItem(id: 1, category: 'FEEDING', summary: '크레스티드 슈퍼푸드 · 완식', recordedAt: _ago(1)),
      TimelineItem(id: 2, category: 'WEIGHT', summary: '42.5g', recordedAt: _ago(3)),
      TimelineItem(id: 3, category: 'MEMO', summary: '탈피 완료, 발가락 깨끗함', recordedAt: _ago(4), tags: const ['SHED']),
      TimelineItem(id: 4, category: 'CLEANING', summary: '전체 청소', recordedAt: _ago(6)),
    ];
    if (categories == null || categories.isEmpty) return all;
    return all.where((e) => categories.contains(e.category)).toList();
  }
}

final _luna = Pet.fromJson({
  'id': 1, 'name': '루나', 'gender': 'FEMALE', 'speciesName': '크레스티드 게코',
  'hatchingDate': '2025-06-01', 'adoptionDate': '2025-09-14',
  'latestWeightG': 42.5, 'serialNo': 'BP-0001', 'privateYn': 'N',
  'morphs': [
    {'id': 1, 'nameKo': '할리퀸'},
    {'id': 2, 'nameKo': '핀스트라이프'},
  ],
});

// ── 2장: 홈 ────────────────────────────────────────────────────
TodayPetStatus _p(int id, String name, bool done) => TodayPetStatus(
    petId: id, petName: name, speciesName: '크레스티드 게코', isCompleted: done);

class _BusyRoutines extends MockRoutineRepository {
  @override
  Future<List<TodayRoutine>> getTodayRoutines() async => [
        TodayRoutine(
          id: 1, title: '저녁 급여', routineType: RoutineType.FEEDING,
          alarmTime: '20:00', isAlarmEnabled: true,
          totalPetCount: 6, completedPetCount: 4,
          petStatuses: [
            for (final (i, n) in ['루나', '핑핑이', '솔', '모래', '보리', '콩이'].indexed)
              _p(i + 1, n, i < 4),
          ],
        ),
        TodayRoutine(
          id: 2, title: '체중 재기', routineType: RoutineType.WEIGHT,
          alarmTime: '10:00', isAlarmEnabled: true,
          totalPetCount: 3, completedPetCount: 0,
          petStatuses: [_p(1, '루나', false), _p(2, '핑핑이', false), _p(3, '솔', false)],
        ),
        TodayRoutine(
          id: 3, title: '분무', routineType: RoutineType.CUSTOM,
          alarmTime: '09:00', isAlarmEnabled: true,
          totalPetCount: 6, completedPetCount: 6,
          petStatuses: [
            for (final (i, n) in ['루나', '핑핑이', '솔', '모래', '보리', '콩이'].indexed)
              _p(i + 1, n, true),
          ],
        ),
      ];
}

/// 달력 점 — 지난달을 보여 주므로 그 달 전체에 고르게 찍는다.
List<CalendarDay> _monthDots(String ym) {
  const pattern = <List<String>>[
    ['FEEDING'], ['FEEDING', 'WEIGHT'], ['CLEANING'], ['FEEDING', 'MEMO'],
    [], ['FEEDING', 'CLEANING'], ['WEIGHT', 'MEMO'],
  ];
  return [
    for (var d = 1; d <= 30; d++)
      if (pattern[d % pattern.length].isNotEmpty)
        CalendarDay(date: '$ym-${d.toString().padLeft(2, '0')}',
            categories: pattern[d % pattern.length]),
  ];
}

// ── 3장: 이름표 ────────────────────────────────────────────────
final _tagPet = PetCard(
  petId: 1, name: '루나', serialNo: 'K7M2QX', gender: 'FEMALE',
  speciesName: '레오파드 게코', speciesCategory: 'R', speciesSubcategory: 'GECKO',
  morphs: const [
    Morph(id: 1, speciesId: 1, nameKo: '마크 스노우'),
    Morph(id: 2, speciesId: 1, nameKo: '트렘퍼 알비노'),
  ],
  privateYn: 'N', hatchingDate: DateTime(2025, 6, 14),
);

void main() {
  testWidgets('소개 원본 1 — 개체 상세', (t) async {
    await shot(
      t, 'intro_src_records',
      Builder(
        builder: (c) => MediaQuery(
          data: MediaQuery.of(c).copyWith(padding: const EdgeInsets.only(top: 47)),
          child: const PetDetailScreen(petId: 1),
        ),
      ),
      overrides: [
        recordRepositoryProvider.overrideWithValue(_LunaRecords()),
        petDetailProvider(1).overrideWith((ref) async => _luna),
        genealogyProvider(1).overrideWith((ref) async => Genealogy(pet: _luna)),
      ],
    );
  });

  testWidgets('소개 원본 2 — 홈', (t) async {
    await shot(
      t, 'intro_src_today',
      const HomeScreen(location: '/', child: DashboardTab()),
      overrides: [
        ...loggedIn(),
        ...buildMockOverrides(),
        routineRepositoryProvider.overrideWithValue(_BusyRoutines()),
        homeCalendarProvider.overrideWith((ref, ym) async => _monthDots(ym)),
      ],
      before: (t) async {
        // 이번 달은 지난 날이 거의 없어 점이 안 보인다 — 지난달로 넘긴다
        final prev = find.byIcon(Icons.chevron_left);
        if (prev.evaluate().isNotEmpty) {
          await t.ensureVisible(prev.first);
          await t.tap(prev.first);
          for (var i = 0; i < 5; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
          for (var i = 0; i < 10; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
        }
      },
    );
  });

  // 3장은 이름표 → 함께 키우기로 바뀌었다 (2026-12-06). 이름표 원본은 다시 쓸 때를 위해 남긴다.
  testWidgets('소개 원본 3 — 함께 키우기', (t) async {
    await shot(t, 'intro_src_share', const ShareHubScreen(), pushed: true,
        overrides: [
          myShareCodeProvider.overrideWith((ref) async => 'K7M2QX'),
          receivedBatchesProvider.overrideWith((ref) async => const []),
          sharePartnersProvider.overrideWith((ref) async => const [
                SharePartner(userId: 2, name: '남편', sharedPetCount: 12, autoShare: true),
                SharePartner(userId: 3, name: '동생', sharedPetCount: 5, autoShare: true),
                SharePartner(userId: 4, name: '게코하우스', sharedPetCount: 2, autoShare: false),
              ]),
        ],
        before: (t) async {
          // 맨 위 안내 카드·공유코드를 밀어 올려 '함께 키우는 사람'이 제목 바로 아래 오게
          await t.drag(find.byType(Scrollable).first, const Offset(0, -470));
          for (var i = 0; i < 6; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
        });
  });

  testWidgets('소개 원본 (예전 3장) — 이름표', (t) async {
    await shot(t, 'intro_src_nfc', NfcPetProfileView(
      profile: NfcPetProfile(
        pet: _tagPet,
        latestWeightG: 62.4,
        owner: const PetOwner(userId: 7, nickname: '게코하우스'),
        parents: const [
          PetCard(petId: 2, name: '솔', gender: 'MALE', relationType: 'FATHER',
              speciesName: '레오파드 게코', speciesSubcategory: 'GECKO',
              owner: PetOwner(userId: 7, nickname: '게코하우스')),
          PetCard(petId: 3, name: '모래', gender: 'FEMALE', relationType: 'MOTHER',
              speciesName: '레오파드 게코', speciesSubcategory: 'GECKO',
              owner: PetOwner(userId: 9, nickname: '레오농장')),
        ],
      ),
    ));
  });
}
