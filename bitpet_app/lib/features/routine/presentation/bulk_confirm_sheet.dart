// 루틴 '모두 완료' 시트 — 배정된 개체를 한 번에 완료 처리.
// 홈 루틴 행의 '모두 완료' 알약에서 `showAppSheet` 로 열린다.
import 'package:flutter/material.dart';
import '../../../core/widgets/app_memo_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_input_styles.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/toast_message.dart';
import '../../record/presentation/widgets/feed_items_editor.dart';
import '../data/models/routine_models.dart';
import '../data/routine_repository.dart';
import '../providers/routine_provider.dart';
import 'widgets/confirm_accordion.dart';
import '../../record/providers/record_invalidation.dart';
import '../../../core/widgets/app_network_image.dart';

class BulkConfirmSheet extends ConsumerStatefulWidget {
  final TodayRoutine routine;
  const BulkConfirmSheet({super.key, required this.routine});

  @override
  ConsumerState<BulkConfirmSheet> createState() => _BulkConfirmSheetState();
}

class _BulkConfirmSheetState extends ConsumerState<BulkConfirmSheet> {
  List<FeedFormData> _feedItems = const [];
  String _memo = '';
  bool _petsOpen = false;
  bool _feedOpen = false;
  bool _memoOpen = false;

  // 급여 '일괄 자동 입력' — **개체마다 자기 직전 급여**로 채운다 (2026-12-16 사용자 지적:
  // 루틴 전체의 마지막 한 건이 모든 개체에 똑같이 들어갔다). 직전 급여가 있는 개체가
  // 하나도 없으면 버튼을 안 띄운다.
  Map<int, List<FeedFormData>> _lastFeedByPet = const {};

  // 자동 입력을 누른 뒤의 개체별 급여. null 이면 아래 편집기의 공통 항목을 모두에게 넣는다.
  // 편집기에서 직접 고치면 공통 모드로 돌아간다.
  Map<int, List<FeedFormData>>? _perPetFeed;

  // WEIGHT 루틴 — 개체별 체중 입력 (petId → controller)
  final Map<int, TextEditingController> _weightCtrls = {};

  bool get _isFeed => widget.routine.routineType == RoutineType.FEEDING;
  bool get _isWeight => widget.routine.routineType == RoutineType.WEIGHT;

  TextEditingController _weightCtrlFor(int petId) =>
      _weightCtrls.putIfAbsent(petId, () => TextEditingController());

  double? _weightGFor(int petId) =>
      double.tryParse(_weightCtrlFor(petId).text.trim());

  @override
  void initState() {
    super.initState();
    if (_isFeed) _loadLastFeed();
  }

  Future<void> _loadLastFeed() async {
    try {
      final logs =
          await ref.read(routineRepositoryProvider).getLogs(widget.routine.id);
      final byPet = <int, List<FeedFormData>>{};
      for (final s in widget.routine.petStatuses) {
        final items = lastFeedItems(logs, petId: s.petId);
        if (items != null) byPet[s.petId] = items;
      }
      if (mounted && byPet.isNotEmpty) setState(() => _lastFeedByPet = byPet);
    } catch (_) {} // 못 불러오면 버튼만 안 뜬다 — 완료 자체는 막지 않는다
  }

  void _autoFill() {
    setState(() {
      _perPetFeed = _lastFeedByPet;
      _feedItems = const [];
      _feedOpen = true;
    });
    showToast(context, '직전 기록으로 자동입력 되었습니다', type: ToastType.success);
  }

  @override
  void dispose() {
    for (final c in _weightCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Color get _accent => switch (widget.routine.routineType) {
        RoutineType.FEEDING  => AppColors.petPeach,
        RoutineType.CLEANING => AppColors.petSky,
        RoutineType.WEIGHT   => AppColors.petClay,
        RoutineType.CUSTOM   => AppColors.petLilac,
      };

  Future<void> _confirm() async {
    final pending = widget.routine.petStatuses.where((s) => !s.isCompleted).toList();
    if (pending.isEmpty) { Navigator.of(context).pop(); return; }
    // 체중 루틴은 개체별 실측값 필수 (서버도 거부함)
    if (_isWeight) {
      final missing =
          pending.where((p) => _weightGFor(p.petId) == null).toList();
      if (missing.isNotEmpty) {
        showToast(context, '${missing.first.petName}의 몸무게를 입력해 주세요',
            type: ToastType.warning);
        return;
      }
    }
    // 누르는 즉시 끝난 것으로 보여 주고 저장은 뒤에서 한다 (2026-12-10 사용자 요청 —
    // 한 마리씩 저장되며 숫자가 줄어드는 걸 기다리기 싫다). 실패한 개체만 되돌리고 알린다.
    // 시트는 바로 닫히므로 이 위젯의 ref 대신 컨테이너·메신저를 미리 잡아 둔다
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final repo = container.read(routineRepositoryProvider);
    final routines = container.read(todayRoutinesProvider.notifier);
    final routineId = widget.routine.id;
    final memo = _memo.trim().isEmpty ? null : _memo.trim();
    final requests = {
      for (final pet in pending)
        pet: RoutineCompleteIndividualRequest(
          petId:     pet.petId,
          status:    RoutineLogStatus.COMPLETED,
          feedItems: !_isFeed
              ? const []
              : _perPetFeed != null
                  ? (_perPetFeed![pet.petId] ?? const [])
                  : _feedItems,
          weightG:   _isWeight ? _weightGFor(pet.petId) : null,
          memo:      memo,
        ),
    };

    routines.markAllCompleted(routineId);
    Navigator.of(context).pop();
    ToastMessage.showOn(messenger, '${pending.length}마리 완료 처리됐어요', type: ToastType.success);

    // 한 마리씩 차례로 보낸다 — 같은 루틴에 동시에 쓰면 서버에서 서로 엉킬 수 있다. 화면은 이미 끝나 있어 기다릴 일이 없다
    final failed = <TodayPetStatus>[];
    for (final e in requests.entries) {
      try {
        await repo.completeIndividual(routineId, e.value);
      } catch (_) {
        failed.add(e.key);
        routines.updatePetStatus(routineId, e.key.petId, false);
      }
      invalidatePetRecordsIn(container, e.key.petId);
    }
    container.invalidate(routineTodayStatusProvider(routineId));
    if (failed.isNotEmpty) {
      final who = failed.length == 1
          ? failed.first.petName
          : '${failed.first.petName} 외 ${failed.length - 1}마리';
      ToastMessage.showOn(messenger, '$who 완료 저장에 실패했어요. 다시 시도해 주세요',
          type: ToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final routine = widget.routine;
    final pets    = routine.petStatuses;
    final done    = pets.where((s) => s.isCompleted).length;
    final pending = pets.length - done;

    // 각진 센터 다이얼로그였다 — 자체 딤, 타입색 밴드 헤더, 그리고 주 버튼 옆
    // '취소'. 앱의 다른 시트와 껍데기가 달라 이 모달만 테마 밖에 있었다.
    // 7슬롯 시트로 옮기면 모서리·핸들·스크림·키보드 회피가 전부 공통이 된다.
    //
    // ⛔ eyebrow 의 `BULK COMPLETE · 09:00` 은 지웠다. 루틴은 그 날 했냐 안 했냐가
    //    전부고, 알람 시각을 완료 화면에 띄우면 늦게 누른 것처럼 읽힌다.
    return AppSheet(
      title: '모두 완료',
      subtitle: pending > 0
          ? '${routine.title} · 남은 $pending마리를 한 번에'
          : routine.title,
      primaryLabel: pending > 0 ? '$pending마리 완료' : '이미 다 끝났어요',
      onPrimary: pending > 0 ? _confirm : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 대상 개체
          ConfirmAccordion(
            label: '대상 개체',
            summary: done > 0 ? '대기 $pending마리' : '${pets.length}마리',
            summaryActive: true,
            open: _petsOpen,
            onToggle: () => setState(() => _petsOpen = !_petsOpen),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: pets.map((s) => _NameChip(status: s)).toList(),
                ),
                if (done > 0) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text.rich(
                    TextSpan(
                      style: AppTextStyles.caption,
                      children: [
                        const TextSpan(text: '이미 완료된 '),
                        TextSpan(
                            text: '$done마리',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink)),
                        const TextSpan(text: '는 그대로 두고, 남은 '),
                        TextSpan(
                            text: '$pending마리',
                            style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink)),
                        const TextSpan(text: '만 완료로 바꿔요.'),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // 몸무게 — WEIGHT 루틴은 개체별 실측값이 필수다 (서버도 거부한다)
          if (_isWeight) ...[
            const SizedBox(height: AppSpacing.lg),
            Text('몸무게 (g) *', style: AppTextStyles.label),
            const SizedBox(height: AppSpacing.sm),
            ...pets.where((s) => !s.isCompleted).map(
              (pet) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Row(
                  children: [
                    SizedBox(
                      width: 88,
                      child: Text(pet.petName,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.sub.copyWith(
                              fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: TextField(
                        controller: _weightCtrlFor(pet.petId),
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        style: AppTextStyles.sub,
                        decoration: AppInputStyles.textarea(hintText: '예: 52.5')
                            .copyWith(suffixText: 'g'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          // 급여 내용 (FEEDING 만). '기록 남기기'를 끈 루틴은 적을 곳이 없으니 숨긴다
          if (_isFeed && routine.recordEnabled)
            ConfirmAccordion(
              label: '급여 내용',
              optional: true,
              summary: null,
              summaryActive: false,
              open: _feedOpen,
              onToggle: () => setState(() => _feedOpen = !_feedOpen),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_lastFeedByPet.isNotEmpty)
                    FeedAutoFillButton(
                        label: '마리마다 직전 급여 불러오기', onTap: _autoFill),
                  if (_perPetFeed != null) ...[
                    _PerPetFeedList(
                      pets: pets.where((s) => !s.isCompleted).toList(),
                      feeds: _perPetFeed!,
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  FeedItemsEditor(
                    items: _feedItems,
                    bandColor: _accent,
                    // 직접 고치면 개체별 자동 입력을 버리고 모두에게 같은 내용을 넣는다
                    onChanged: (items) => setState(() {
                      _feedItems = items;
                      if (items.isNotEmpty) _perPetFeed = null;
                    }),
                  ),
                ],
              ),
            ),

          // 메모
          if (routine.recordEnabled)
          ConfirmAccordion(
            label: '메모',
            optional: true,
            summary: null,
            summaryActive: false,
            open: _memoOpen,
            onToggle: () => setState(() => _memoOpen = !_memoOpen),
            child: AppMemoField(
              onChanged: (v) => _memo = v,
              hintText: '예: 1마리 남김 · 식욕 좋음',
            ),
          ),
        ],
      ),
    );
  }
}

/// 자동 입력 후 개체마다 무엇이 들어갈지 — 이름 · 직전 급여 한 줄씩.
class _PerPetFeedList extends StatelessWidget {
  final List<TodayPetStatus> pets;
  final Map<int, List<FeedFormData>> feeds;
  const _PerPetFeedList({required this.pets, required this.feeds});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('개체마다 직전 급여로 채웠어요', style: AppTextStyles.caption),
        const SizedBox(height: AppSpacing.sm),
        for (final pet in pets)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 88,
                  child: Text(pet.petName,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.sub
                          .copyWith(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    feeds[pet.petId]?.map((f) => f.summary).join(', ') ??
                        '직전 급여 없음',
                    style: feeds[pet.petId] == null
                        ? AppTextStyles.sub.copyWith(color: AppColors.ink3)
                        : AppTextStyles.sub,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 2),
        Text('모두 같은 내용으로 넣으려면 아래에서 직접 입력하세요',
            style: AppTextStyles.caption.copyWith(color: AppColors.ink3)),
      ],
    );
  }
}

class _NameChip extends StatelessWidget {
  final TodayPetStatus status;
  const _NameChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final done = status.isCompleted;
    // 예전엔 '안 끝남'이 개체별 파스텔이었다. 개체색을 걷어내면 완료/미완료가
    // 같은 회색이 되므로, 남은 것에 브랜드색을 준다 — 여기서 색이 나르는 정보는
    // '누구냐'가 아니라 '아직 할 일이 남았냐'다.
    return Opacity(
      opacity: done ? 0.55 : 1,
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
        decoration: BoxDecoration(
          color: done ? AppColors.bgAlt : AppColors.brandTint,
          borderRadius: AppRadius.brPill,
          border: Border.all(color: done ? AppColors.line : Colors.transparent),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 22, height: 22,
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.6)),
              child: status.imageUrl != null
                  ? AppNetworkImage(status.imageUrl,
                      fit: BoxFit.cover,
                      memWidth: 100,
                      placeholder: AppIcon(AppIcons.petLine,
                          size: AppIconSize.sm, color: AppColors.ink))
                  : AppIcon(AppIcons.petLine,
                      size: AppIconSize.sm, color: AppColors.ink),
            ),
            const SizedBox(width: 8),
            Text(
              status.petName,
              style: AppTextStyles.label.copyWith(
                color: AppColors.ink,
                decoration: done
                    ? TextDecoration.lineThrough
                    : TextDecoration.none,
                decorationColor: AppColors.ink3,
              ),
            ),
            if (done) ...[
              const SizedBox(width: AppSpacing.xs),
              const Icon(Icons.check,
                  size: AppIconSize.sm, color: AppColors.ink3),
            ],
          ],
        ),
      ),
    );
  }
}
