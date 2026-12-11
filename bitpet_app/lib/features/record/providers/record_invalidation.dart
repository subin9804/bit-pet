// 기록 저장·수정·삭제 후 캐시 갱신을 한 곳에 모은다.
// 기록 provider 들은 autoDispose 가 아니라 한 번 불러오면 계속 남는다. 저장 경로마다
// 갱신 대상을 따로 적어두니 급여 상세에서 저장하면 캘린더 탭·요약 카드가 옛 값으로
// 남는 식의 누락이 생겼다 → 어떤 경로로 기록하든 이 함수 하나를 부른다.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../pet/providers/pet_provider.dart';
import 'feed_provider.dart';
import 'record_provider.dart';

/// [petId] 개체의 기록이 바뀌었을 때 호출.
///
/// [keepFeedSessions] — 급여 상세 화면처럼 [feedSessionsProvider] 상태를 직접 갱신한
/// 곳에서는 true. 다시 불러오면 목록이 잠깐 로딩 상태로 깜빡인다.
void invalidatePetRecords(WidgetRef ref, int petId,
    {bool keepFeedSessions = false}) =>
    _invalidatePetRecords(ref.invalidate, petId, keepFeedSessions: keepFeedSessions);

/// 화면이 이미 닫힌 뒤(백그라운드 저장이 끝난 시점)에 쓰는 판 — 위젯의 ref 대신 컨테이너로 비운다
void invalidatePetRecordsIn(ProviderContainer container, int petId) =>
    _invalidatePetRecords(container.invalidate, petId);

void _invalidatePetRecords(void Function(ProviderOrFamily) invalidate, int petId,
    {bool keepFeedSessions = false}) {
  // 개체 상세 — 어느 달·어느 날짜에 기록됐는지 모르므로 family 전체를 비운다
  invalidate(petCalendarProvider);
  invalidate(petDayTimelineProvider);
  invalidate(petRecordSummaryProvider(petId));
  invalidate(petDetailProvider(petId));

  // 카테고리별 목록
  invalidate(weightListProvider(petId));
  invalidate(feedingListProvider(petId));
  invalidate(cleaningListProvider(petId));
  invalidate(memoListProvider(petId));
  invalidate(matingListProvider(petId));
  invalidate(layingListProvider(petId));
  // '알' 탭·클러치 상세 — 어느 클러치가 바뀌었는지 모르므로 family 전체를 비운다
  invalidate(myLayingsProvider);
  invalidate(layingDetailProvider);
  if (!keepFeedSessions) invalidate(feedSessionsProvider(petId));

  // 홈
  invalidate(homeCalendarProvider);
  invalidate(homeDayRecordsProvider);
  invalidate(recentRecordsProvider);
}

/// 메이팅은 한 건이 **암수 두 개체에 함께 걸린다** — 서버에 행이 하나뿐이고 양쪽 목록에서
/// 같은 기록이 보인다. 그래서 저장·수정·삭제 뒤에는 상대 개체의 캐시도 비워야 한다.
///
/// 안 비우면 캘린더(family 전체를 비운다)에는 표시가 생기는데 상대 개체의 기록 탭·메이팅
/// 목록은 옛 값으로 남아 "점만 찍히고 기록은 없는" 상태가 된다 (2026-11-21 사용자 제보).
/// [petIds] 에는 수정 전·후 상대를 모두 넘긴다 — 상대를 바꾸면 예전 상대에게서도 빠져야 한다.
void invalidateMatingPartners(WidgetRef ref, int petId, Iterable<int?> petIds) {
  final others = petIds.whereType<int>().toSet()..remove(petId);
  for (final id in others) {
    invalidatePetRecords(ref, id);
  }
}
