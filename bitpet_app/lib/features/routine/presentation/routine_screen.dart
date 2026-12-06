// 02b · 루틴 관리 (RoutineManageBodyC 스타일)
// 검색창 + 종류 필터칩 + 루틴 카드 (타입아이콘·이름·주기·알람·액션행)
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/app_search_field.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_toggle.dart';
import '../../../core/widgets/confirm_modal.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/pet_avatar.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/widgets/species_filter_chips.dart';
import '../../../core/widgets/toast_message.dart';
import '../data/models/routine_models.dart';
import '../data/routine_repository.dart';
import '../providers/routine_provider.dart';
import '../../pet/data/models/pet_models.dart';
import '../../pet/providers/pet_provider.dart';
import 'routine_form_screen.dart';
import '../../../core/theme/app_dimens.dart';

// ── 루틴 타입 색·아이콘·라벨 ────────────────────────────────────────

Color _rtypeBg(RoutineType t) => switch (t) {
      RoutineType.FEEDING  => AppColors.petPeach,
      RoutineType.CLEANING => AppColors.petSky,
      RoutineType.WEIGHT   => AppColors.petClay,
      RoutineType.CUSTOM   => AppColors.petLilac,
    };

Color _rtypeInk(RoutineType t) => switch (t) {
      RoutineType.FEEDING  => AppColors.petPeachInk,
      RoutineType.CLEANING => AppColors.petSkyInk,
      RoutineType.WEIGHT   => AppColors.petClayInk,
      RoutineType.CUSTOM   => AppColors.petLilacInk,
    };


String _rtypeLabel(RoutineType t) => switch (t) {
      RoutineType.FEEDING  => '급여',
      RoutineType.CLEANING => '청소',
      RoutineType.WEIGHT   => '체중',
      RoutineType.CUSTOM   => '사용자 정의',
    };

/// 요일·날짜 모드까지 한 곳([RoutineCycle.label])에서 만든다.
String _cycleLabel(Routine r) => r.cycle.label;

// ── 필터 정의 ────────────────────────────────────────────────────

const _kFilters = [
  (null,               '전체'),
  (RoutineType.FEEDING,  '급여'),
  (RoutineType.CLEANING, '청소'),
  (RoutineType.WEIGHT,   '체중'),
  (RoutineType.CUSTOM,   '사용자 정의'),
];

// ════════════════════════════════════════════════════════════════

class RoutineScreen extends ConsumerStatefulWidget {
  const RoutineScreen({super.key});

  @override
  ConsumerState<RoutineScreen> createState() => _RoutineScreenState();
}

class _RoutineScreenState extends ConsumerState<RoutineScreen> {
  String _query = '';
  RoutineType? _filterType;

  // 루틴 on/off 토글 로컬 상태 (낙관적 업데이트) — active 필드 제어, 홈 카드 노출 조건과 직결
  final Map<int, bool> _activeOverrides = {};

  bool _routineOn(Routine r) => _activeOverrides[r.id] ?? r.isActive;

  Future<void> _toggleActive(Routine r) async {
    final next = !_routineOn(r);
    setState(() => _activeOverrides[r.id] = next);
    try {
      await ref.read(routineRepositoryProvider).updateRoutine(r.id, {
        'routineType': r.routineType.name,
        'title': r.title,
        'cycleDays': r.cycleDays,
        'alarmTime': r.alarmTime,
        'alarmEnabled': r.isAlarmEnabled,
        'active': next,
        if (r.memo != null) 'memo': r.memo,
      });
      ref.read(routineListProvider.notifier).load();
    } catch (_) {
      setState(() => _activeOverrides.remove(r.id));
    }
  }

  Future<void> _deleteRoutine(Routine r) async {
    final ok = await ConfirmModal.show(
      context,
      title: '루틴 삭제',
      // 루틴을 지워도 기록은 남는다 — 지우는 걸 망설이는 이유가 대개 이것이라
      // 확인 문구에서 먼저 답해준다.
      message: '"${r.title}" 루틴을 삭제할까요?\n'
          '이미 남긴 기록은 지워지지 않아요.',
      confirmLabel: '삭제',
      isDangerous: true,
    );
    if (ok) {
      try {
        await ref.read(routineRepositoryProvider).deleteRoutine(r.id);
        ref.read(routineListProvider.notifier).load();
      } catch (e) {
        if (mounted) showToast(context, '삭제 실패: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final routinesAsync = ref.watch(routineListProvider);

    return Column(
      children: [
        // ── 검색창 ──────────────────────────────────────────────
        // ⚠️ 여기만 **밑줄 입력칸**이었다 (회색 바탕 + 밑줄 + 먹색 포커스선).
        // 테마 기본값을 그대로 쓴 자리인데, 내 개체·루틴 Step2·FAB 는 모두
        // 흰 카드형 검색창이라 같은 기능이 화면마다 다른 모양이었다.
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.screenH,
              AppSpacing.sm, AppSpacing.screenH, AppSpacing.xs),
          child: AppSearchField(
            value: _query,
            hintText: '루틴 이름 검색',
            onChanged: (v) => setState(() => _query = v),
          ),
        ),

        // ── 종류 필터칩 ─────────────────────────────────────────
        Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.divider)),
          ),
          child: SizedBox(
            height: AppChip.barHeight,
            child: routinesAsync.whenOrNull(data: (all) {
              return ListView(
                scrollDirection: Axis.horizontal,
                // ⚠️ 세로 여백이 sm(8)씩이던 때는 칩에 남는 높이가 36 이었는데 칩은
                // 글자(13×1.5)+패딩 16+테두리 2 ≈ 37.5 라 아래가 잘렸다. 여백을 줄이고
                // 칩은 Center 로 제 높이만 쓰게 한다 (가로 ListView 는 자식 높이를 꽉 채운다).
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.screenH, vertical: AppSpacing.xs),
                children: _kFilters.map((f) {
                  final (type, label) = f;
                  final count = type == null
                      ? all.length
                      : all.where((r) => r.routineType == type).length;
                  return Center(
                    child: AppChip(
                      label: label,
                      count: count,
                      selected: _filterType == type,
                      margin: const EdgeInsets.only(right: 8),
                      onTap: () => setState(() => _filterType = type),
                    ),
                  );
                }).toList(),
              );
            }),
          ),
        ),

        // ── 루틴 목록 ───────────────────────────────────────────
        Expanded(
          child: routinesAsync.when(
            loading: () => const SkeletonCardList(),
            error: (e, _) => _pullable(const EmptyState(
                message: '불러오지 못했어요',
                subMessage: '연결을 확인하고 당겨서 새로고침해 주세요.',
                icon: Icons.cloud_off,
                tone: EmptyTone.neutral)),
            data: (all) {
              final q = _query.toLowerCase();
              final visible = all.where((r) {
                final matchType =
                    _filterType == null || r.routineType == _filterType;
                final matchQuery = q.isEmpty ||
                    r.title.toLowerCase().contains(q) ||
                    _rtypeLabel(r.routineType).contains(_query);
                return matchType && matchQuery;
              }).toList();

              if (visible.isEmpty) {
                final searching = _query.isNotEmpty;
                return _pullable(EmptyState(
                  message: searching ? '검색 결과가 없어요' : '등록된 루틴이 없어요',
                  subMessage: searching
                      ? '다른 말로 찾아보세요.'
                      : '급여·청소·체중 재는 주기를 정해두면 그날 홈에 올라와요.',
                  icon: searching ? Icons.search_off : Icons.event_repeat,
                  tone: searching ? EmptyTone.neutral : EmptyTone.brand,
                ));
              }

              return RefreshIndicator(
                onRefresh: _refresh,
                color: AppColors.brandAction,
                child: ListView.builder(
                  // 카드가 몇 장 안 돼 화면이 안 차도 당길 수 있게
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.only(
                      top: AppSpacing.cardGap, bottom: 110),
                  itemCount: visible.length,
                  itemBuilder: (_, i) => _RoutineCard(
                    routine: visible[i],
                    routineOn: _routineOn(visible[i]),
                    onToggle: () => _toggleActive(visible[i]),
                    onDelete: () => _deleteRoutine(visible[i]),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// 당겨서 새로고침 (2026-11-19). 카드마다 붙은 '오늘 완료' 상태도 같이 다시 받는다.
  Future<void> _refresh() async {
    ref.invalidate(routineTodayStatusProvider);
    await ref.read(routineListProvider.notifier).refresh();
  }

  /// 빈 화면·오류 화면도 당겨서 새로고침되게 — 당기려면 스크롤되는 자식이어야 한다.
  Widget _pullable(Widget child) => RefreshIndicator(
        onRefresh: _refresh,
        color: AppColors.brandAction,
        child: LayoutBuilder(
          builder: (_, box) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [SizedBox(height: box.maxHeight, child: child)],
          ),
        ),
      );
}

// ════════════════════════════════════════════════════════════════
// 루틴 카드 (RoutineManageBodyC 스타일)
// ════════════════════════════════════════════════════════════════

class _RoutineCard extends ConsumerWidget {
  final Routine routine;
  final bool routineOn;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  const _RoutineCard({
    required this.routine,
    required this.routineOn,
    required this.onToggle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r   = routine;
    final bg  = _rtypeBg(r.routineType);
    final ink = _rtypeInk(r.routineType);

    // 카드 한 장 = 루틴 하나. 예전엔 바닥선으로만 나눈 리스트 아이템이었는데,
    // 한 장 안에 정보 행 + 액션 행 4개가 들어 있어서 어디까지가 한 루틴인지가
    // 선 하나로는 안 읽혔다. 라운드와 옅은 그림자가 그 경계를 대신한다.
    return Container(
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.screenH, 0, AppSpacing.screenH, AppSpacing.cardGap),
      clipBehavior: Clip.antiAlias, // 액션 행이 카드 아래 모서리를 넘지 않게
      decoration: AppDecor.cardRaised,
      child: Column(
        children: [
          // ── 루틴 정보 행 ────────────────────────────────────────
          // 아래만 12로 좁혀 두었더니 액션 행이 정보에 붙어 보였다. 네 변을 같은 값으로 둔다.
          Padding(
            padding: const EdgeInsets.all(AppSpacing.cardPad),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: bg, borderRadius: AppRadius.brMd),
                  child: RecordTypeIcon(r.routineType.name,
                      size: 18, color: ink),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              r.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                                color: AppColors.textPrimary,
                                letterSpacing: -0.3,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          // 제목이 Flexible 이라 먼저 줄어들지만, 다 줄어든 뒤엔
                          // 배지 차례다. '365일마다' 처럼 긴 주기가 큰 글자와
                          // 겹치면 배지가 줄을 넘긴다.
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: const BoxDecoration(
                                  color: AppColors.bg2,
                                  borderRadius: AppRadius.brSm),
                              child: Text(
                                _cycleLabel(r),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Row(
                        children: [
                          Icon(
                            Icons.notifications_outlined,
                            size: 16,
                            color: routineOn
                                ? AppColors.textSecondary
                                : AppColors.textDisabled,
                          ),
                          const SizedBox(width: 4),
                          // Expanded 가 없으면 '시간 미설정 · 다음 D-14' 같은 긴
                          // 조합에서 가로로 넘친다. 제목과 달리 이 줄은 줄일 수
                          // 있는 정보라 말줄임이 맞다.
                          Expanded(
                            child: Text(
                              '${r.alarmTime ?? '시간 미설정'} · 다음 ${_nextLabel(r)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: routineOn
                                    ? AppColors.textSecondary
                                    : AppColors.textDisabled,
                              ),
                            ),
                          ),
                          // 몇 마리에 걸린 루틴인지 — 예전엔 '개체' 시트를 열어야만
                          // 알 수 있었다 (2026-11-05 사용자 요청). 0마리면 알림이
                          // 아무에게도 안 가는 루틴이라 눈에 띄게 둔다.
                          const SizedBox(width: 8),
                          _PetCountTag(count: r.petIds.length, on: routineOn),
                        ],
                      ),
                      // 미뤄둔 루틴이라는 걸 알려주고, 그 자리에서 되돌릴 수 있게 한다.
                      // 이 줄이 없으면 미룬 사실 자체가 어디에도 안 보여서
                      // "왜 알림이 안 오지"가 된다.
                      if (r.isPostponed) ...[
                        const SizedBox(height: AppSpacing.xs),
                        _PostponedBanner(routine: r),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppToggle(value: routineOn, onToggle: onToggle),
              ],
            ),
          ),

          // ── 액션 행 ────────────────────────────────────────────
          Container(
            decoration: const BoxDecoration(
              color: AppColors.bg2,
              border: Border(top: BorderSide(color: AppColors.divider)),
            ),
            child: Row(
              children: [
                _CardAction(
                  icon: Icons.person_outline,
                  label: '개체',
                  onTap: () => _openPetPickerSheet(context),
                ),
                Container(width: 1, height: 38, color: AppColors.divider),
                _CardAction(
                  icon: Icons.edit_outlined,
                  label: '수정',
                  onTap: () => _openEditScreen(context),
                ),
                Container(width: 1, height: 38, color: AppColors.divider),
                _CardAction(
                  icon: Icons.delete_outline,
                  label: '삭제',
                  color: AppColors.error.withValues(alpha: 0.7),
                  onTap: onDelete,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _nextLabel(Routine r) {
    if (r.nextDueAt == null) return '미정';
    final now   = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due   = DateTime(r.nextDueAt!.year, r.nextDueAt!.month, r.nextDueAt!.day);
    final diff  = due.difference(today).inDays;
    if (diff < 0) return 'D+${-diff}';
    if (diff == 0) return '오늘';
    if (diff == 1) return '내일';
    return 'D-$diff';
  }

  void _openPetPickerSheet(BuildContext context) {
    showAppSheet<void>(
      context: context,
      builder: (_) => _RoutinePetPickerSheet(routine: routine),
    );
  }

  void _openEditScreen(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RoutineFormScreen(initialRoutine: routine),
        fullscreenDialog: true,
      ),
    );
  }
}

// ── 대상 마릿수 ─────────────────────────────────────────────────

class _PetCountTag extends StatelessWidget {
  final int count;
  final bool on;
  const _PetCountTag({required this.count, required this.on});

  @override
  Widget build(BuildContext context) {
    final empty = count == 0;
    final c = !on
        ? AppColors.textDisabled
        : empty
            ? AppColors.warning
            : AppColors.textSecondary;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      // 발바닥은 포유류 그림이라 파충류 앱과 안 맞는다 — 개체 탭과 같은 도마뱀 (2026-11-18)
      AppIcon(AppIcons.petLine, size: 14, color: c),
      const SizedBox(width: 3),
      Text(empty ? '개체 없음' : '$count마리',
          style: TextStyle(
              fontSize: 12, fontWeight: FontWeight.w700, color: c)),
    ]);
  }
}

// ── 카드 액션 버튼 ────────────────────────────────────────────────

/// '9/16에서 미룸 · 되돌리기' 줄.
///
/// 되돌리기는 **직전 1회만** 된다 — 서버가 `postponedFrom` 한 칸만 들고 있어서
/// 두 번 미뤘으면 중간 날짜까지만 돌아간다. 그래서 되돌린 뒤의 날짜를 토스트로
/// 되읽어준다(사용자가 기대한 날짜와 다를 수 있다).
///
/// 자체 상태(`_busy`)를 갖기 위해 별도 위젯으로 뺐다 — 부모 `_RoutineCard` 는
/// `ConsumerWidget` 이라 연타 방지 플래그를 들 자리가 없다.
class _PostponedBanner extends ConsumerStatefulWidget {
  final Routine routine;
  const _PostponedBanner({required this.routine});

  @override
  ConsumerState<_PostponedBanner> createState() => _PostponedBannerState();
}

class _PostponedBannerState extends ConsumerState<_PostponedBanner> {
  bool _busy = false;

  Future<void> _cancel() async {
    setState(() => _busy = true);
    try {
      final updated = await ref
          .read(routineRepositoryProvider)
          .cancelPostpone(widget.routine.id);
      // 되돌리면 예정일이 오늘로 당겨질 수 있다(서버가 지난 날짜는 오늘로 올린다)
      // → 오늘 목록에 다시 나타나야 하므로 양쪽을 모두 새로 읽는다.
      ref.read(routineListProvider.notifier).load();
      ref.read(todayRoutinesProvider.notifier).load();
      ref.invalidate(routineTodayStatusProvider(widget.routine.id));
      if (mounted) {
        final d = updated.nextDueAt?.toLocal();
        showToast(
          context,
          d == null ? '되돌렸어요' : '${d.month}/${d.day}로 되돌렸어요',
        );
      }
    } catch (e) {
      if (mounted) showToast(context, '되돌리기 실패: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final from = widget.routine.postponedFrom?.toLocal();
    return Row(
      children: [
        const Icon(Icons.undo, size: 14, color: AppColors.textDisabled),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            from == null ? '미뤄둔 루틴' : '${from.month}/${from.day}에서 미룸',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.textDisabled,
            ),
          ),
        ),
        // 미룬 날짜가 되면 '○/○에서 미룸' 안내만 남기고 되돌리기는 없앤다
        if (widget.routine.canUndoPostpone) ...[
          const SizedBox(width: 4),
          // 되돌리기는 '취소' 성격이라 버튼으로 키우지 않는다. 다만 탭 타겟은
          // 손가락에 맞춰 세로로 넉넉히 준다.
          InkWell(
            onTap: _busy ? null : _cancel,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: _busy
                  ? const SizedBox(
                      width: 11,
                      height: 11,
                      child: CircularProgressIndicator(strokeWidth: 1.5),
                    )
                  : const Text(
                      '되돌리기',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                        decoration: TextDecoration.underline,
                      ),
                    ),
            ),
          ),
        ],
      ],
    );
  }
}

class _CardAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  final VoidCallback onTap;

  const _CardAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.paleInk2;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: c),
              const SizedBox(width: 4),
              // 넷이 한 줄을 나눠 쓰는 자리라, 시스템 글자 크기를 키운 기기에서
              // 라벨이 칸을 넘긴다. 아이콘은 남기고 글자만 줄인다.
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c,
                    )),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
// 개체 구독 관리 바텀시트
// ════════════════════════════════════════════════════════════════

class _RoutinePetPickerSheet extends ConsumerStatefulWidget {
  final Routine routine;
  const _RoutinePetPickerSheet({required this.routine});

  @override
  ConsumerState<_RoutinePetPickerSheet> createState() =>
      _RoutinePetPickerSheetState();
}

class _RoutinePetPickerSheetState
    extends ConsumerState<_RoutinePetPickerSheet> {
  late Set<int> _selectedIds;
  bool _saving = false;

  /// 검색어 · 종 필터. 개체가 스무 마리를 넘으면 3열 격자를 스크롤해서
  /// 찾는 것보다 이름 두 글자를 치는 게 빠르다 — 루틴 등록 Step2 와 같은 도구를 둔다.
  String _query = '';
  int? _speciesId;
  int? _groupId;

  @override
  void initState() {
    super.initState();
    _selectedIds = Set<int>.from(widget.routine.petIds);
  }

  List<Pet> _filter(List<Pet> pets) {
    final q = _query.trim().toLowerCase();
    return pets.where((p) {
      final matchQ = q.isEmpty ||
          p.name.toLowerCase().contains(q) ||
          p.speciesName.toLowerCase().contains(q);
      return matchQ &&
          (_speciesId == null || p.speciesId == _speciesId) &&
          (_groupId == null || p.groupId == _groupId);
    }).toList();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final current = Set<int>.from(widget.routine.petIds);
    final next = Set<int>.from(_selectedIds);
    final repo = ref.read(routineRepositoryProvider);
    try {
      for (final id in next.difference(current)) {
        await repo.subscribePet(widget.routine.id, id);
      }
      for (final id in current.difference(next)) {
        await repo.unsubscribePet(widget.routine.id, id);
      }
      ref.read(routineListProvider.notifier).load();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showToast(context, '저장 실패: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final petsAsync = ref.watch(petListProvider);
    final allPets = petsAsync.valueOrNull ?? const <Pet>[];
    // 전체선택은 **지금 보이는 개체**만 대상 — 종 필터·검색으로 좁힌 뒤 한 번에 고르는 용도.
    final shown = _filter(allPets);
    final allShownOn =
        shown.isNotEmpty && shown.every((p) => _selectedIds.contains(p.id));

    return AppSheet(
      title: '개체 추가·제거',
      subtitle: widget.routine.title,
      busy: _saving,
      // 선택 개수는 버튼에 붙인다 — 헤더에 또 두면 같은 숫자가 두 번 보인다.
      primaryLabel: '${_selectedIds.length}마리로 저장',
      onPrimary: _save,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── 검색 · 종 필터 ── (셋이 붙어 있으면 한 덩어리로 읽혀 사이를 띄운다)
          AppSearchField(
            value: _query,
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: AppSpacing.md),
          SpeciesFilterChips(
            pets: allPets,
            selectedSpeciesId: _speciesId,
            onChanged: (id) => setState(() => _speciesId = id),
            selectedGroupId: _groupId,
            onGroupChanged: (id) => setState(() => _groupId = id),
          ),
          const SizedBox(height: AppSpacing.sm),

          // ── 전체선택 / 전체해제 (보이는 개체 기준) ──
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: shown.isEmpty
                  ? null
                  : () => setState(() {
                        for (final p in shown) {
                          if (allShownOn) {
                            _selectedIds.remove(p.id);
                          } else {
                            _selectedIds.add(p.id);
                          }
                        }
                      }),
              child: Text(allShownOn ? '전체해제' : '전체선택'),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),

          // ── 개체 그리드 ──
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.48,
            ),
            child: petsAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(40),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (e, _) => const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('개체를 불러오지 못했어요',
                      style: TextStyle(color: AppColors.paleInk3)),
                ),
              ),
              data: (allPets) {
                if (allPets.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(
                      child: Text('등록된 개체가 없어요',
                          style: TextStyle(color: AppColors.ink3)),
                    ),
                  );
                }
                final pets = _filter(allPets);
                if (pets.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(
                      child: Text('검색 결과가 없어요',
                          style: TextStyle(color: AppColors.ink3)),
                    ),
                  );
                }
                return GridView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.88,
                  ),
                  itemCount: pets.length,
                  itemBuilder: (_, i) {
                    final p   = pets[i];
                    final on  = _selectedIds.contains(p.id);
                    // 선택은 **브랜드색**이 말한다 ([AppDecor.cardSelected] 와 같은 짝).
                    //
                    // ⚠️ 전에는 루틴 **타입색**(급여=복숭아, 청소=하늘…)으로 칠했다.
                    // 그러면 "이건 급여 루틴이다" 라는 종류 표시와 "이 개체를 골랐다"
                    // 는 상태가 같은 색이 되어, 무엇이 선택된 건지 안 읽힌다.
                    // (FAB 청소 종류 타일에서 같은 이유로 걷어낸 색이다)
                    return GestureDetector(
                      onTap: () => setState(() {
                        if (on) _selectedIds.remove(p.id);
                        else    _selectedIds.add(p.id);
                      }),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 130),
                        decoration: BoxDecoration(
                          borderRadius: AppRadius.brMd,
                          color: on
                              ? AppColors.brandTintSoft
                              : AppColors.surface,
                          border: Border.all(
                            color: on
                                ? AppColors.brandAction
                                : AppColors.line,
                            width: on ? 1.5 : 1,
                          ),
                        ),
                        padding:
                            const EdgeInsets.fromLTRB(8, 12, 8, 8),
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                PetAvatar(
                                  imageUrl: p.profileImageUrl,
                                  size: 46,
                                  background:
                                      on ? AppColors.bg : AppColors.bgAlt,
                                  iconColor: AppColors.ink2,
                                  subcategory: p.speciesSubcategory,
                                ),
                                if (on)
                                  Positioned(
                                    top: -4, right: -4,
                                    child: Container(
                                      width: 18, height: 18,
                                      decoration: const BoxDecoration(
                                        color: AppColors.brandAction,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.check,
                                          size: 12, color: AppColors.bg),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              p.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: AppColors.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              p.speciesName,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.ink2,
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
