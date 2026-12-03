// Play 스토어 스크린샷 원본 — 폰·7인치·10인치 태블릿 크기로 같은 6화면을 뽑는다 (2026-12-02).
//
// 여기서 나온 out/store_{기기}_{화면}.png 를 store_assets/play/_source.html 이
// 로고·문구·기기 틀과 합쳐 최종 이미지로 만든다. 빈칸 없이 가짜 데이터를 꽉 채운다.
// 태블릿은 폰 화면을 늘린 게 아니라 **태블릿 크기로 앱을 다시 그린 것**이다 (Play 가 태블릿 컷을 따로 받는 이유).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/core/mock/mock_repositories.dart';
import 'package:bitpet_app/core/theme/app_colors.dart';
import 'package:bitpet_app/core/widgets/app_network_image.dart';
import 'package:bitpet_app/features/community/data/models/post_models.dart';
import 'package:bitpet_app/features/community/data/post_repository.dart';
import 'package:bitpet_app/features/community/presentation/community_feed_screen.dart';
import 'package:bitpet_app/features/home/presentation/dashboard_tab.dart';
import 'package:bitpet_app/features/home/presentation/home_screen.dart';
import 'package:bitpet_app/features/nfc/data/models/tag_models.dart';
import 'package:bitpet_app/features/nfc/presentation/nfc_pet_profile_view.dart';
import 'package:bitpet_app/features/pet/data/models/pet_models.dart';
import 'package:bitpet_app/features/pet/data/pet_repository.dart';
import 'package:bitpet_app/features/pet/presentation/pet_detail_screen.dart';
import 'package:bitpet_app/features/pet/presentation/pet_list_screen.dart';
import 'package:bitpet_app/features/pet/providers/pet_provider.dart';
import 'package:bitpet_app/features/pet/share/data/models/share_models.dart';
import 'package:bitpet_app/features/pet/share/presentation/pet_share_screen.dart';
import 'package:bitpet_app/features/pet/share/presentation/share_inbox_screen.dart';
import 'package:bitpet_app/features/pet/share/providers/share_provider.dart';
import 'package:bitpet_app/features/record/data/models/record_models.dart';
import 'package:bitpet_app/features/record/data/record_repository.dart';
import 'package:bitpet_app/features/record/presentation/fab_record_sheet.dart';
import 'package:bitpet_app/features/record/providers/record_provider.dart';
import 'package:bitpet_app/features/routine/data/models/routine_models.dart';
import 'package:bitpet_app/features/routine/data/routine_repository.dart';
import 'fakes.dart';
import 'harness.dart';

const _devices = {
  'phone': Size(390, 844),
  'tab7': Size(600, 960),
  'tab10': Size(800, 1280),
};

final _now = DateTime.now();
DateTime _ago(int days) => _now.subtract(Duration(days: days));

Future<void> _settle(WidgetTester t, [int frames = 10]) async {
  for (var i = 0; i < frames; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Image.asset(상단 워드마크 등)은 테스트에서 비동기로 풀린다 — 실제 시간으로 디코딩을 기다린다.
Future<void> _decodeImages(WidgetTester t) async {
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e)
          .timeout(const Duration(seconds: 15), onTimeout: () {});
    }
  });
  await t.pump();
}

// ── 홈 ────────────────────────────────────────────────────────
const _names = ['루나', '모찌', '솔', '모래', '보리', '콩이'];

TodayPetStatus _st(int id, String name, bool done) => TodayPetStatus(
    petId: id, petName: name, speciesName: '레오파드 게코', isCompleted: done);

class _BusyRoutines extends MockRoutineRepository {
  @override
  Future<List<TodayRoutine>> getTodayRoutines() async => [
        TodayRoutine(
          id: 1, title: '저녁 급여', routineType: RoutineType.FEEDING,
          alarmTime: '20:00', isAlarmEnabled: true,
          totalPetCount: 6, completedPetCount: 4,
          petStatuses: [for (final (i, n) in _names.indexed) _st(i + 1, n, i < 4)],
        ),
        TodayRoutine(
          id: 2, title: '체중 재기', routineType: RoutineType.WEIGHT,
          alarmTime: '10:00', isAlarmEnabled: true,
          totalPetCount: 3, completedPetCount: 0,
          petStatuses: [_st(1, '루나', false), _st(2, '모찌', false), _st(3, '솔', false)],
        ),
        TodayRoutine(
          id: 3, title: '케이지 청소', routineType: RoutineType.CLEANING,
          alarmTime: '09:00', isAlarmEnabled: true,
          totalPetCount: 6, completedPetCount: 6,
          petStatuses: [for (final (i, n) in _names.indexed) _st(i + 1, n, true)],
        ),
      ];
}

List<CalendarDay> _monthDots(String ym) {
  const pattern = <List<String>>[
    ['FEEDING'], ['FEEDING', 'WEIGHT'], ['CLEANING'], ['FEEDING', 'MEMO'],
    [], ['FEEDING', 'CLEANING'], ['WEIGHT', 'MEMO'],
  ];
  return [
    for (var d = 1; d <= 30; d++)
      if (d == _calDay)
        CalendarDay(date: '$ym-$_calDay',
            categories: const ['FEEDING', 'WEIGHT', 'CLEANING', 'MEMO'])
      else if (pattern[d % pattern.length].isNotEmpty)
        CalendarDay(date: '$ym-${d.toString().padLeft(2, '0')}',
            categories: pattern[d % pattern.length]),
  ];
}

// ── 홈 캘린더 — 고른 날 (2026-12-03 캘린더 홍보 컷) ─────────────────
const _calDay = 15;

List<RecentRecord> _dayRecords(String date) {
  final at = DateTime.parse(date);
  var id = 0;
  RecentRecord r(int pet, String name, String type, String summary,
          {String? memo, List<String> tags = const [], int h = 20}) =>
      RecentRecord(id: ++id, petId: pet, petName: name, recordType: type,
          summary: summary, memo: memo, tags: tags,
          createdAt: at.add(Duration(hours: h)));
  return [
    r(1, '루나', 'FEEDING', 'CRICKET 중 4마리'),
    r(2, '모찌', 'FEEDING', 'SUPERFOOD 소량'),
    r(3, '솔', 'FEEDING', 'CRICKET 중 4마리'),
    r(4, '모래', 'FEEDING', 'CRICKET 소 6마리'),
    r(5, '보리', 'FEEDING', 'FROZEN_MOUSE 퍼지 1마리', memo: '바로 받아먹음'),
    r(6, '콩이', 'FEEDING', 'CRICKET 중 4마리'),
    r(1, '루나', 'WEIGHT', '42.4g', h: 10),
    r(2, '모찌', 'WEIGHT', '38.1g', h: 10),
    r(3, '솔', 'WEIGHT', '35.7g', h: 10),
    r(1, '루나', 'CLEANING', '전체 청소', h: 9),
    r(4, '모래', 'CLEANING', '전체 청소', h: 9),
    r(3, '솔', 'MEMO', '탈피 완료, 발가락 깨끗함', tags: const ['SHED'], h: 14),
  ];
}

// ── 개체 상세 ─────────────────────────────────────────────────
class _LunaRecords extends MockRecordRepository {
  @override
  Future<List<WeightRecord>> getWeights(int petId) async => [
        for (final (i, g) in [42.4, 41.1, 39.8, 37.6, 35.9, 33.2, 30.4].indexed)
          WeightRecord(
              id: i + 1, petId: petId, weightG: g,
              measuredAt: _ago(3 + i * 14), source: 'MANUAL'),
      ];

  @override
  Future<List<TimelineItem>> getTimeline(int petId,
      {String? from, String? to, List<String>? categories, int limit = 20}) async {
    final all = [
      TimelineItem(id: 1, category: 'FEEDING', summary: '슈퍼푸드 · 소량', recordedAt: _ago(1)),
      TimelineItem(id: 2, category: 'WEIGHT', summary: '42.4g', recordedAt: _ago(3)),
      TimelineItem(id: 3, category: 'MEMO', summary: '탈피 완료, 발가락 깨끗함', recordedAt: _ago(4), tags: const ['SHED']),
      TimelineItem(id: 4, category: 'CLEANING', summary: '전체 청소', recordedAt: _ago(6)),
      TimelineItem(id: 5, category: 'FEEDING', summary: '귀뚜라미 S · 4마리', recordedAt: _ago(8)),
    ];
    if (categories == null || categories.isEmpty) return all;
    return all.where((e) => categories.contains(e.category)).toList();
  }
}

final _luna = Pet.fromJson({
  'id': 1, 'name': '루나', 'gender': 'FEMALE', 'speciesName': '크레스티드 게코',
  'speciesSubcategory': 'GECKO',
  'hatchingDate': '2025-06-01', 'adoptionDate': '2025-09-14',
  'latestWeightG': 42.4, 'serialNo': 'K7M2QX', 'privateYn': 'N',
  'profileImageUrl': 'photo:1',
  'morphs': [
    {'id': 1, 'nameKo': '할리퀸'},
    {'id': 2, 'nameKo': '핀스트라이프'},
  ],
});

// ── 개체 목록 · 여러 마리 기록 ────────────────────────────────
Pet _pet(int id, String name, String species, String sub, String gender,
        {double? w, List<String> morphs = const [], String? photo}) =>
    Pet(
      id: id, serialNo: 'K7M2Q$id', speciesId: species.contains('레오') ? 1 : species.contains('크레') ? 2 : id + 10,
      speciesName: species, speciesCategory: 'R', speciesSubcategory: sub,
      name: name, gender: gender, latestWeightG: w, isOwner: true,
      profileImageUrl: photo,
      hatchingDate: DateTime(2025, 2 + id, 10),
      morphs: [for (final (i, m) in morphs.indexed) Morph(id: id * 10 + i, speciesId: 1, nameKo: m)],
    );

final _pets = [
  _pet(1, '루나', '크레스티드 게코', 'GECKO', 'FEMALE', w: 42.4, morphs: ['할리퀸'], photo: 'photo:1'),
  _pet(2, '모찌', '크레스티드 게코', 'GECKO', 'MALE', w: 38.1, morphs: ['달마시안'], photo: 'photo:2'),
  _pet(3, '솔', '레오파드 게코', 'GECKO', 'MALE', w: 71.0, morphs: ['탠저린']),
  _pet(4, '모래', '레오파드 게코', 'GECKO', 'FEMALE', w: 58.3, morphs: ['슈퍼 스노우']),
  _pet(5, '보리', '콘 스네이크', 'SNAKE', 'MALE', w: 410, morphs: ['아멜라니스틱'], photo: 'photo:3'),
  _pet(6, '콩이', '레오파드 게코', 'GECKO', 'FEMALE', w: 21.7),
  _pet(7, '꼬북', '러시안 육지거북', 'TURTLE', 'FEMALE', w: 410),
  _pet(8, '라떼', '비어디드 드래곤', 'LIZARD', 'MALE', w: 355),
];

const _fabSheet = Scaffold(
  backgroundColor: Color(0x66000000),
  body: Align(
    alignment: Alignment.bottomCenter,
    child: Material(
      color: AppColors.card,
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      child: FabRecordSheet(),
    ),
  ),
);

// ── 이름표 ────────────────────────────────────────────────────
final _tagPet = PetCard(
  petId: 1, name: '루나', serialNo: 'K7M2QX', gender: 'FEMALE',
  speciesName: '크레스티드 게코', speciesCategory: 'R', speciesSubcategory: 'GECKO',
  profileImageUrl: 'photo:1',
  morphs: const [
    Morph(id: 1, speciesId: 1, nameKo: '할리퀸'),
    Morph(id: 2, speciesId: 1, nameKo: '핀스트라이프'),
  ],
  privateYn: 'N', hatchingDate: DateTime(2025, 6, 14),
);

// ── 커뮤니티 (사진 자리가 회색으로 나오지 않게 썸네일 없는 글만) ─────
const _cats = [
  PostCategory(id: 5, code: 'NOTICE', nameKo: '공지사항', displayOrder: 0),
  PostCategory(id: 1, code: 'FREE', nameKo: '자유게시판', displayOrder: 1),
  PostCategory(id: 2, code: 'QNA', nameKo: 'QnA', displayOrder: 2),
];

Post _post(int id, int cat, String title, String author,
        {int likes = 0, int comments = 0, int views = 0, bool pinned = false,
        Duration ago = const Duration(hours: 1)}) =>
    Post(
      id: id, userId: id + 10, authorName: author, categoryId: cat,
      title: title, content: '', viewCount: views, likeCount: likes,
      commentCount: comments, isLiked: false, isPinned: pinned,
      createdAt: _now.subtract(ago),
    );

final _feed = [
  _post(1, 5, 'tailog 정식 오픈 안내', '운영자', pinned: true, views: 812, ago: const Duration(days: 2)),
  _post(2, 1, '오늘 탈피 완벽하게 했어요', '게코하우스', likes: 24, comments: 6, views: 151,
      ago: const Duration(minutes: 12)),
  _post(3, 2, '크레스티드 게코 슈푸 급여 주기 질문드려요', '초보집사', likes: 3, comments: 8, views: 97,
      ago: const Duration(hours: 2)),
  _post(4, 1, '새 사육장 세팅 완료! 바이오액티브 도전기', '렙타일러버', likes: 41, comments: 12, views: 320,
      ago: const Duration(hours: 5)),
  _post(5, 2, '볼파이톤 거식 3주째인데 괜찮을까요?', '볼파볼파', likes: 2, comments: 4, views: 66,
      ago: const Duration(hours: 9)),
  _post(6, 1, '레오파드 게코 체중 60g 돌파 기념', '루나맘', likes: 18, comments: 3, views: 88,
      ago: const Duration(days: 1)),
  _post(7, 2, '탈피 껍질이 꼬리에 남았는데 어떻게 하나요', '꼬리집사', likes: 5, comments: 9, views: 104,
      ago: const Duration(days: 1, hours: 3)),
  _post(8, 1, '우리 집 크레 6마리 단체 사진', '크레패밀리', likes: 33, comments: 7, views: 240,
      ago: const Duration(days: 2)),
];

void main() {
  // 개체 사진 — 운영 서버에 올라온 실제 사진 3장 ('photo:N' → photos/N.jpg)
  // ⚠️ FileImage 는 가짜 시간 구역에서 읽기를 시작하면 영영 안 끝나 테스트가 멈춘다 — 미리 동기로 읽는다
  setUpAll(() => AppNetworkImage.debugImageOverride =
      (url) => MemoryImage(_photo(url.split(':').last)));
  tearDownAll(() => AppNetworkImage.debugImageOverride = null);

  for (final MapEntry(key: dev, value: size) in _devices.entries) {
    testWidgets('$dev — 홈', (t) async {
      await shot(t, 'store_${dev}_home',
          const HomeScreen(location: '/', child: DashboardTab()),
          size: size,
          overrides: [
            ...loggedIn(),
            ...buildMockOverrides(),
            routineRepositoryProvider.overrideWithValue(_BusyRoutines()),
            homeCalendarProvider.overrideWith((ref, ym) async => _monthDots(ym)),
          ],
          before: (t) async {
            // 월초엔 지난 날이 거의 없어 달력이 빈다 — 꽉 찬 지난달을 보여 준다
            final prev = find.byIcon(Icons.chevron_left);
            if (prev.evaluate().isNotEmpty) {
              await t.tap(prev.first, warnIfMissed: false);
              await _settle(t, 30);
            }
            await _decodeImages(t);
          });
    });

    // calendar = 고른 날 묶음까지 길게 그려 잘라 쓴다 · calsheet = 급여 묶음 시트
    for (final step in ['calendar', 'calsheet']) {
      testWidgets('$dev — 홈 캘린더 $step', (t) async {
        await shot(t, 'store_${dev}_$step',
            const HomeScreen(location: '/', child: DashboardTab()),
            size: step == 'calendar' ? Size(size.width, size.height * 1.9) : size,
            overrides: [
              ...loggedIn(),
              ...buildMockOverrides(),
              routineRepositoryProvider.overrideWithValue(_BusyRoutines()),
              homeCalendarProvider.overrideWith((ref, ym) async => _monthDots(ym)),
              homeDayRecordsProvider.overrideWith((ref, date) async => _dayRecords(date)),
            ],
            before: (t) async {
              final prev = find.byIcon(Icons.chevron_left);
              if (prev.evaluate().isNotEmpty) {
                await t.tap(prev.first, warnIfMissed: false);
                await _settle(t, 30);
              }
              final day = find.text('$_calDay').first;
              await t.ensureVisible(day);
              await _settle(t, 4);
              await t.tap(day, warnIfMissed: false);
              await _settle(t, 10);
              if (step == 'calsheet') {
                final feed = find.text('급여').last;
                await t.ensureVisible(feed);
                await _settle(t, 4);
                await t.tap(feed, warnIfMissed: false);
                await _settle(t, 12);
              }
              await _decodeImages(t);
            });
      });
    }

    // detail_tall — 기록 탭 전체를 띄워 얹는 카드용 (스크롤 없이 끝까지 그린다)
    for (final (suffix, sz) in [('detail', size), ('detail_tall', Size(size.width, size.height * 2.2))]) {
    testWidgets('$dev — 개체 상세 $suffix', (t) async {
      await shot(
        t, 'store_${dev}_$suffix',
        Builder(
          builder: (c) => MediaQuery(
            data: MediaQuery.of(c).copyWith(padding: const EdgeInsets.only(top: 40)),
            child: const PetDetailScreen(petId: 1),
          ),
        ),
        size: sz,
        overrides: [
          recordRepositoryProvider.overrideWithValue(_LunaRecords()),
          petDetailProvider(1).overrideWith((ref) async => _luna),
          genealogyProvider(1).overrideWith((ref) async => Genealogy(pet: _luna)),
        ],
        before: _decodeImages,
      );
    });
    }

    // bulk = 일괄/개별 고르기, bulkform = 일괄 입력 폼
    for (final step in ['bulk', 'bulkform']) {
    testWidgets('$dev — 여러 마리 기록 $step', (t) async {
      await shot(t, 'store_${dev}_$step', _fabSheet,
          size: size,
          overrides: [...loggedIn(), petRepositoryProvider.overrideWithValue(FakePetRepo(_pets))],
          before: (t) async {
            await t.tap(find.text('급여'));
            await _settle(t, 6);
            // 사진 있는 셋 + 둘 — 다섯 마리를 고른다
            for (final n in ['루나', '모찌', '보리', '솔', '모래']) {
              await t.tap(find.text(n).first);
              await _settle(t, 1);
            }
            await t.tap(find.textContaining('적용').last);
            await _settle(t, 6);
            if (step == 'bulkform') {
              await t.tap(find.textContaining('다음').last);
              await _settle(t, 6);
            }
            await _decodeImages(t);
          });
    });
    }

    testWidgets('$dev — 개체 목록', (t) async {
      await shot(t, 'store_${dev}_pets', const PetListScreen(),
          size: size,
          overrides: [...loggedIn(), petRepositoryProvider.overrideWithValue(FakePetRepo(_pets))],
          before: _decodeImages);
    });

    testWidgets('$dev — 이름표', (t) async {
      await shot(t, 'store_${dev}_nfc', NfcPetProfileView(
        profile: NfcPetProfile(
          pet: _tagPet,
          latestWeightG: 42.4,
          owner: const PetOwner(userId: 7, nickname: '게코하우스'),
          parents: const [
            PetCard(petId: 2, name: '모찌', gender: 'MALE', relationType: 'FATHER',
                speciesName: '크레스티드 게코', speciesSubcategory: 'GECKO',
                profileImageUrl: 'photo:2',
                owner: PetOwner(userId: 7, nickname: '게코하우스')),
            PetCard(petId: 3, name: '모래', gender: 'FEMALE', relationType: 'MOTHER',
                speciesName: '크레스티드 게코', speciesSubcategory: 'GECKO',
                owner: PetOwner(userId: 9, nickname: '레오농장')),
          ],
        ),
      ), size: size, before: _decodeImages);
    });

    testWidgets('$dev — 공유 관리', (t) async {
      await shot(t, 'store_${dev}_share', const PetShareScreen(petId: 1),
          size: size,
          overrides: [
            ...loggedIn(),
            petDetailProvider(1).overrideWith((ref) async => _luna),
            petKeepersProvider(1).overrideWith((ref) async => _keepers),
            petSentInvitationsProvider(1).overrideWith((ref) async => _sent),
          ]);
    });

    testWidgets('$dev — 받은 입분양', (t) async {
      await shot(t, 'store_${dev}_inbox', const ShareInboxScreen(),
          size: size,
          overrides: [
            ...loggedIn(),
            receivedBatchesProvider.overrideWith((ref) async => _inbox),
          ]);
    });

    testWidgets('$dev — 커뮤니티', (t) async {
      await shot(t, 'store_${dev}_community', const CommunityFeedScreen(),
          size: size,
          overrides: [
            ...loggedIn(),
            postRepositoryProvider.overrideWithValue(FakePostRepo(categories: _cats, feed: _feed)),
          ]);
    });
  }
}

// ── 공유 · 입분양 ─────────────────────────────────────────────
final _keepers = [
  Keeper(userId: 7, name: '게코하우스', role: KeeperRole.owner),
  Keeper(userId: 8, name: '수아', role: KeeperRole.keeper),
  Keeper(userId: 9, name: '준호', role: KeeperRole.keeper),
];
final _sent = [
  ShareInvitation(id: 1, petId: 1, petName: '루나', inviterUserId: 7, inviterName: '게코하우스',
      inviteeUserId: 10, inviteeName: '엄마', inviteType: ShareInviteType.share,
      status: ShareInviteStatus.pending, createdAt: _ago(0)),
];
final _inbox = [
  ShareInvitationBatch(batchId: 'b1', inviterUserId: 7, inviterName: '게코하우스',
      inviteeUserId: 11, inviteeName: '나', inviteType: ShareInviteType.transfer,
      createdAt: _ago(0), expiresAt: _now.add(const Duration(days: 7)),
      pets: const [BatchPetItem(invitationId: 1, petId: 1, petName: '루나', status: ShareInviteStatus.pending)]),
  ShareInvitationBatch(batchId: 'b2', inviterUserId: 12, inviterName: '수아',
      inviteeUserId: 11, inviteeName: '나', inviteType: ShareInviteType.share,
      createdAt: _ago(1), expiresAt: _now.add(const Duration(days: 6)),
      pets: const [
        BatchPetItem(invitationId: 2, petId: 2, petName: '모찌', status: ShareInviteStatus.pending),
        BatchPetItem(invitationId: 3, petId: 3, petName: '솔', status: ShareInviteStatus.pending),
        BatchPetItem(invitationId: 4, petId: 4, petName: '모래', status: ShareInviteStatus.pending),
      ]),
];

final _photoBytes = <String, Uint8List>{};
Uint8List _photo(String n) => _photoBytes[n] ??=
    File('test_screenshots/photos/$n.jpg').readAsBytesSync();
