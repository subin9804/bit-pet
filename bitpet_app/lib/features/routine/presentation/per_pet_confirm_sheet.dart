// 01d · 루틴 개별 완료 — peek 캐러셀
// · 개체 카드의 **'완료' 체크는 켜고 끄는 표시**다 (2026-12-22 사용자 결정). 누른다고 바로
//   저장되지 않는다 — 완료·내용·완료 취소 전부 **푸터 'n마리 저장' 한 번에** 저장한다.
//   전(10-28~12-22)엔 '○○ 완료' 큰 버튼만 즉시 저장이고 내용은 푸터 저장이라, 둘의 차이를
//   '적고 저장하면 완료돼요 · 적을 게 없으면 완료를 눌러 주세요' 같은 문구로 설명해야 했다.
// · **내용을 적으면 체크가 저절로 켜진다** (적은 게 있는 개체는 완료로 저장된다, 2026-12-21).
//   내용이 있는 개체의 체크를 끄면 적은 내용도 지운다(확인 후) — 미완료 + 내용은 없다.
//   ⛔ '미완료 + 내용' 상태를 되살리지 말 것 — 예전(10-28~12-20)엔 완료를 안 누르고 적은
//   내용을 루틴 로그 없는 보통 기록으로 저장했는데, 시트를 다시 열면 루틴 로그만 읽어
//   복원하므로 **저장한 내용이 사라진 것처럼 보였다**.
// · ⛔ 미완료(REFUSED) 로그는 쓰지 않는다. 예전 버전이 남긴 것은 저장할 때 정리한다
// · 이전/다음/슬라이드는 저장하지 않는다 — 자유롭게 오가며 적는다
// · 완료 취소: 로그와 짝 기록을 지우고 **입력칸도 비운다** (남겨 두면 저장 때 다시 완료된다)
import 'package:flutter/material.dart';
import '../../../core/widgets/app_memo_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_input_styles.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../core/widgets/confirm_modal.dart';
import '../../../core/widgets/toast_message.dart';
import '../../record/presentation/widgets/feed_items_editor.dart';
import '../data/models/routine_models.dart';
import '../data/routine_repository.dart';
import '../providers/routine_provider.dart';
import 'widgets/confirm_accordion.dart';
import '../../record/providers/record_invalidation.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/widgets/app_network_image.dart';

// ── 개체별 입력 상태 ──────────────────────────────────────────────
class _PerPetRec {
  List<FeedFormData> feedItems;
  String memo;
  String weight; // WEIGHT 루틴 전용 — 완료 시 필수
  bool done; // 서버에 완료로 저장돼 있는가
  bool checked; // 화면의 완료 체크 — 저장하면 이 값이 된다
  bool dirty; // 마지막 저장 이후 입력이 바뀌었는지 — 'n마리 저장' 대상 판단용
  bool feedOpen;
  bool memoOpen;
  int? savedLogId;
  final TextEditingController memoCtrl;
  final TextEditingController weightCtrl;

  _PerPetRec({required this.done, int? logId})
      : checked = done,
        feedItems = const [],
        memo = '',
        weight = '',
        dirty = false,
        feedOpen = false,
        memoOpen = false,
        savedLogId = logId,
        memoCtrl = TextEditingController(),
        weightCtrl = TextEditingController();

  double? get weightG => double.tryParse(weight.trim());
}

class PerPetConfirmSheet extends ConsumerStatefulWidget {
  final TodayRoutine routine;
  const PerPetConfirmSheet({super.key, required this.routine});

  @override
  ConsumerState<PerPetConfirmSheet> createState() =>
      _PerPetConfirmSheetState();
}

class _PerPetConfirmSheetState extends ConsumerState<PerPetConfirmSheet> {
  late final PageController _page;
  late final Map<int, _PerPetRec> _rec;
  int _idx = 0;
  bool _saving = false;

  List<TodayPetStatus> get _pets => widget.routine.petStatuses;
  bool get _isFeed => widget.routine.routineType == RoutineType.FEEDING;
  bool get _isWeight => widget.routine.routineType == RoutineType.WEIGHT;
  bool get _isLast => _idx >= _pets.length - 1;
  int get _completedCount => _rec.values.where((r) => r.checked).length;

  Color get _accent => switch (widget.routine.routineType) {
        RoutineType.FEEDING  => AppColors.petPeach,
        RoutineType.CLEANING => AppColors.petSky,
        RoutineType.WEIGHT   => AppColors.petClay,
        RoutineType.CUSTOM   => AppColors.petLilac,
      };

  @override
  void initState() {
    super.initState();
    // viewportFraction 1.0 — 예전엔 0.84 로 양옆 카드를 흐릿하게 걸쳐 보여줬는데,
    // 그 peek 때문에 **정작 입력하는 현재 개체의 폭이 16% 깎였다**.
    // 슬라이드로 개체를 넘기는 동작은 그대로 두고, 옆 카드를 내밀지만 않는다.
    _page = PageController();
    _rec = {
      for (final s in _pets)
        s.petId: _PerPetRec(done: s.isCompleted, logId: s.logId),
    };
    // 이미 완료된 개체의 저장 메모 불러오기
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadSavedLogs());
  }

  @override
  void dispose() {
    _page.dispose();
    for (final r in _rec.values) {
      r.memoCtrl.dispose();
      r.weightCtrl.dispose();
    }
    super.dispose();
  }

  // ── 저장된 오늘 로그 복원 (메모·급여 항목·체중, 완료/미완료 무관) ─────
  Future<void> _loadSavedLogs() async {
    if (!mounted) return;
    try {
      final logs = await ref.read(routineRepositoryProvider).getLogs(widget.routine.id);
      final now = DateTime.now();
      for (final pet in _pets) {
        final rec = _rec[pet.petId]!;
        // executedAt은 UTC로 내려오므로 로컬로 변환해 '오늘'을 비교
        final log = logs.where((l) {
          final ex = l.executedAt.toLocal();
          return l.petId == pet.petId &&
              ex.year == now.year && ex.month == now.month && ex.day == now.day;
        }).lastOrNull;
        if (log == null) continue;
        rec.savedLogId = log.id;
        rec.done = log.status == RoutineLogStatus.COMPLETED;
        if (!rec.dirty) rec.checked = rec.done;
        if (log.memo != null && log.memo!.isNotEmpty) {
          rec.memo = log.memo!;
          rec.memoCtrl.text = log.memo!;
          rec.memoOpen = true;
        }
        // 먹이 없이 완료한 로그의 빈 급여 행(food_type '')은 항목으로 띄우지 않는다 —
        // 이름 없는 '직접입력' 칸이 생기고, 완료 취소 뒤 저장하면 '급여' 기록이 된다
        final fed = log.feedItems.where((f) => !_isBlankFeedItem(f)).toList();
        if (_isFeed && fed.isNotEmpty) {
          rec.feedItems = fed;
          rec.feedOpen = true;
        }
        if (_isWeight && log.weightG != null) {
          rec.weight = log.weightG!.toString();
          rec.weightCtrl.text = rec.weight;
        }
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  // ── 완료 체크 켜고 끄기 (저장은 푸터에서) ──────────────────────────
  // 내용이 있는 개체의 체크를 끄면 적은 내용도 지운다 — 남겨 두면 적은 게 있어
  // 다시 켜지고, 미완료 + 내용은 저장할 방법이 없다(파일 머리 주석).
  Future<void> _toggle(TodayPetStatus pet) async {
    final rec = _rec[pet.petId]!;
    if (!rec.checked) {
      setState(() => rec.checked = true);
      return;
    }
    if (_hasEnteredData(rec)) {
      final ok = await ConfirmModal.show(
        context,
        title: '완료를 끌까요?',
        message: '${pet.petName}에게 적은 내용도 같이 지워져요.',
        confirmLabel: '끄고 지우기',
        cancelLabel: '그대로 두기',
        isDangerous: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _clearInputs(rec);
      rec.checked = false;
      rec.dirty = true;
    });
  }

  /// 입력이 바뀔 때마다 — 적은 게 있으면 완료 체크를 저절로 켠다
  void _onInput(_PerPetRec rec) {
    setState(() {
      if (_hasEnteredData(rec)) rec.checked = true;
    });
  }

  // ── 완료 저장 (신규 생성 또는 기존 로그 갈아끼우기) ─────────────────
  // 기존 로그가 있으면 삭제 후 재생성 → 완료 뒤 고친 내용 반영.
  // (백엔드 deleteLog가 짝 급여·체중·청소·메모 기록까지 함께 정리)
  // 급여 루틴은 먹이를 안 적어도 서버가 빈 급여 행(food_type '')을 만들어 메모를
  // 거기 담는다 — 메모가 따로 떨어지지 않는다.
  Future<void> _persistCompleted(TodayPetStatus pet) async {
    final rec  = _rec[pet.petId]!;
    final repo = ref.read(routineRepositoryProvider);
    final memo = rec.memo.trim().isEmpty ? null : rec.memo.trim();
    final prevLogId = rec.savedLogId;
    if (prevLogId != null) {
      await repo.deleteLog(prevLogId);
      rec.savedLogId = null;
    }
    final log = await repo.completeIndividual(
      widget.routine.id,
      RoutineCompleteIndividualRequest(
        petId:     pet.petId,
        status:    RoutineLogStatus.COMPLETED,
        feedItems: _isFeed ? rec.feedItems : const [],
        weightG:   _isWeight ? rec.weightG : null,
        memo:      memo,
      ),
    );
    rec.savedLogId = log?.id;
    rec.done  = true;
    rec.checked = true;
    rec.dirty = false;
    ref.read(todayRoutinesProvider.notifier)
        .updatePetStatus(widget.routine.id, pet.petId, true);
    // 종료 버튼으로 나가야만 갱신되면, X 로 닫은 사람은 캘린더가 옛 값인 채로 남는다
    invalidatePetRecords(ref, pet.petId);
  }

  // ── 완료를 끈 개체 정리 (완료 취소 · 예전 버전의 미완료 로그) ──────────
  // 로그를 지우면 짝 기록(급여·체중·메모)도 서버가 같이 지운다
  Future<void> _clearPet(TodayPetStatus pet) async {
    final rec = _rec[pet.petId]!;
    final prevLogId = rec.savedLogId;
    if (prevLogId != null) {
      await ref.read(routineRepositoryProvider).deleteLog(prevLogId);
      rec.savedLogId = null;
    }
    rec.done  = false;
    rec.dirty = false;
    ref.read(todayRoutinesProvider.notifier)
        .updatePetStatus(widget.routine.id, pet.petId, false);
    invalidatePetRecords(ref, pet.petId);
  }

  // ℹ️ '직전 급여 불러오기' 버튼은 2026-12-22 개체별 시트에서 뺐다 — 그 개체의 '최근 급여' 칩과 겹친다.
  //    일괄 완료(BulkConfirmSheet)에만 남는다 (마리마다 다르게 채우는 유일한 수단).

  static bool _isBlankFeedItem(FeedFormData f) =>
      !f.isRefused &&
      (f.foodType == null ||
          (f.foodType!.isCustom && (f.customText ?? '').trim().isEmpty));

  void _clearInputs(_PerPetRec rec) {
    rec
      ..memo = ''
      ..weight = ''
      ..feedItems = const [];
    rec.memoCtrl.clear();
    rec.weightCtrl.clear();
  }

  // ── 입력한 내용 존재 여부 (메모·급여 항목·체중) ─────────────────────
  bool _hasEnteredData(_PerPetRec rec) =>
      rec.memo.trim().isNotEmpty ||
      (_isFeed && rec.feedItems.any((f) => !_isBlankFeedItem(f))) ||
      (_isWeight && rec.weightG != null);

  // ── 'n마리 저장' 대상 ─────────────────────────────────────────────
  //  · 체크 켬 + 아직 완료 아님 → 완료로 저장 (적은 게 없으면 빈 완료)
  //  · 체크 켬 + 이미 완료 → 완료 뒤에 고친 게 있을 때만 다시 쓴다
  //  · 체크 끔 + 서버에 로그 있음 → 지운다 (완료 취소)
  bool _needsSave(_PerPetRec rec) {
    if (rec.checked) return !rec.done || rec.dirty;
    return rec.done || rec.savedLogId != null;
  }

  List<TodayPetStatus> get _pendingPets =>
      _pets.where((p) => _needsSave(_rec[p.petId]!)).toList();

  /// 푸터 'n마리 저장' — 적은 내용을 한꺼번에 저장하고 닫는다.
  ///
  /// 전에는 '다음'·슬라이드·'종료' 때 지나온 개체를 그때그때 저장했고, 10-28 오전엔
  /// 완료 버튼을 푸터로 옮겼다. 사용자가 "버튼을 눌러야만 저장되는 건 불편하다" 며
  /// 완료는 즉시, 내용은 마지막에 한 번에 저장하자고 정했다 (2026-10-28).
  /// 2026-12-22 부터는 완료 체크도 여기서 함께 저장한다(체크를 끈 개체는 완료 취소).
  ///
  /// ⚠️ 하나가 실패해도 나머지는 계속 보낸다. 성공한 개체는 dirty 가 꺼져 다시
  /// 누를 때 빠지고, 실패한 개체 장으로 옮겨 시트를 열어 둔다.
  Future<void> _saveAll() async {
    final targets = _pendingPets;
    if (targets.isEmpty) {
      _close();
      return;
    }
    // 체중 루틴은 몸무게 없이 완료할 수 없다 — 메모만 적은 개체가 있으면 그 장으로 보낸다
    if (_isWeight) {
      final missing = targets
          .where((p) => _rec[p.petId]!.checked && _rec[p.petId]!.weightG == null)
          .firstOrNull;
      if (missing != null) {
        final i = _pets.indexOf(missing);
        if (i >= 0 && i != _idx) _go(i);
        showToast(context, '${missing.petName}의 몸무게를 입력해 주세요',
            type: ToastType.warning);
        return;
      }
    }
    setState(() => _saving = true);
    final failed = <TodayPetStatus>[];
    Object? lastError;
    for (final pet in targets) {
      try {
        final rec = _rec[pet.petId]!;
        if (rec.checked) {
          await _persistCompleted(pet);
        } else {
          await _clearPet(pet);
        }
      } catch (e) {
        failed.add(pet);
        lastError = e;
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (failed.isEmpty) {
      _close(savedCount: targets.length);
      return;
    }
    final i = _pets.indexOf(failed.first);
    if (i >= 0 && i != _idx) _go(i);
    final who = failed.length == 1
        ? failed.first.petName
        : '${failed.first.petName} 외 ${failed.length - 1}마리';
    showToast(context, '$who 저장 실패: $lastError', type: ToastType.error);
  }

  void _close({int savedCount = 0}) {
    final routine = widget.routine;
    // ⚠️ 무효화를 pop 보다 먼저 한다. 닫고 나서 부르면 이 시트의 ref 가 이미
    // 버려진 뒤라, 던지는 순간 뒤따르는 무효화가 통째로 건너뛰어진다.
    ref.invalidate(routineTodayStatusProvider(routine.id));
    for (final p in _pets) {
      invalidatePetRecords(ref, p.petId);
    }
    Navigator.of(context).pop();
    if (savedCount > 0) {
      showToast(context, '$savedCount마리 저장했어요', type: ToastType.success);
    } else if (_completedCount > 0) {
      showToast(context, '$_completedCount마리 완료 처리됐어요',
          type: ToastType.success);
    }
  }

  void _go(int target) {
    _page.animateToPage(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final routine = widget.routine;
    final media   = MediaQuery.of(context);

    // ⚠️ 이 시트는 `AppSheet` 의 7슬롯을 쓰지 않는다 — 개체를 한 장씩 넘기는
    // 캐러셀이라 '이전/다음'이 필요한데, 7슬롯에는 주 버튼 하나 자리뿐이다
    // (FabRecordSheet 와 같은 예외). 대신 **껍데기는 완전히 같게** 맞춘다:
    // **canvas 바탕** · brSheet 모서리 · 40×4 핸들 · 스크림 · 최대 높이 0.9.
    //
    // ⛔ 헤더 eyebrow 의 `개별 완료 · 09:00` 중 시각은 지웠다 — 루틴에 수행
    //    시각은 없다. 그 자리는 '몇 마리 끝났나'가 쓴다.
    final pending = _pendingPets;
    // 저장 안 한 입력이 있으면 닫기 전에 묻는다. 끌어 내리기는 PopScope 를
    // 안 거치므로 여는 쪽(`dashboard_tab`)이 `enableDrag: false` 로 열고,
    // 핸들 튕기기는 아래에서 `maybePop` 으로 돌린다 — FabRecordSheet 와 같은 방식.
    return PopScope(
      canPop: pending.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // 'n마리 저장할까요?' — 저장 / 저장 안 함(버리고 닫기) / 바깥 탭(시트로 돌아감).
        // 전엔 '입력한 내용을 버릴까요?' 였는데, 닫으려는 사람 대부분은 저장하고 싶었다 (2026-12-22).
        final save = await ConfirmModal.showChoice(
          context,
          title: '${pending.length}마리 저장할까요?',
          message: '저장하지 않으면 바뀐 내용이 사라져요.',
          confirmLabel: '저장',
          cancelLabel: '저장 안 함',
        );
        if (save == null || !context.mounted) return;
        if (save) {
          await _saveAll();
        } else {
          Navigator.of(context).pop();
        }
      },
      child: Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Container(
        // ⚠️ `height: 0.9` 고정이었다 — 개체가 1마리여도 시트가 화면 끝까지
        // 올라와 빈 공간만 가득했다. `AppSheet` 과 같은 방식으로 **최대치만**
        // 정하고 높이는 내용이 결정한다(아래 `mainAxisSize.min`).
        constraints: BoxConstraints(
          maxHeight: (media.size.height - media.viewInsets.bottom) * 0.9,
        ),
        // ⚠️ 흰 바탕에 연회색 블록을 얹고 있었다 — 앱의 규칙(**연회색 바탕 +
        // 흰 카드**)과 정확히 **반대**라 같은 내용인데 다른 앱처럼 보였다.
        // 시트도 하나의 화면이다: 바탕은 `canvas`, 내용은 흰 카드.
        decoration: const BoxDecoration(
          color: AppColors.canvas,
          borderRadius: AppRadius.brSheet,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 그랩 핸들 — AppSheet 의 것과 같은 치수·색·여백.
            // 시트 끌기를 껐으므로 아래로 튕기면 `maybePop` 으로 닫는다(확인을 거친다)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) > 200) {
                  Navigator.of(context).maybePop();
                }
              },
              child: SizedBox(
                width: double.infinity,
                child: Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(
                        top: AppSpacing.md, bottom: AppSpacing.lg),
                    decoration: const BoxDecoration(
                      color: AppColors.border,
                      borderRadius: AppRadius.brPill,
                    ),
                  ),
                ),
              ),
            ),

            // ── 헤더 ───────────────────────────────────────────
            // 타입색(복숭아·하늘·세이지·라일락) 밴드를 폭 전체에 깔던 자리다.
            // 밴드는 연녹 한 가지로 통일하고, 타입색은 아이콘 타일에만 남겼다 —
            // 색이 날라야 하는 정보는 '무슨 루틴이냐' 하나뿐이다.
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xxl, 0, AppSpacing.xxl, AppSpacing.lg),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _accent,
                      borderRadius: AppRadius.brMd,
                    ),
                    child: RecordTypeIcon(routine.routineType.name,
                        size: AppIconSize.md, color: AppColors.ink),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('개체별 완료', style: AppTextStyles.heading),
                        const SizedBox(height: AppSpacing.xs),
                        Text(routine.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                    decoration: const BoxDecoration(
                      color: AppColors.brandTint,
                      borderRadius: AppRadius.brPill,
                    ),
                    child: Text.rich(
                      TextSpan(
                        style: AppTextStyles.mono(12, FontWeight.w700,
                            color: AppColors.brandTintInk),
                        children: [
                          TextSpan(text: '$_completedCount'),
                          TextSpan(text: ' / ${_pets.length}'),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ── peek 캐러셀 ────────────────────────────────────
            // `PageView` 는 높이가 유한해야 한다. 한 장의 내용 길이가 개체마다
            // 다르므로(체중 칸·급여 아코디언) **장 높이를 고정하고 안에서
            // 스크롤**한다 — 장마다 시트 높이가 들썩이면 넘길 때마다 화면이 뛴다.
            // `Flexible` 로 감싸 키보드가 올라와 자리가 줄면 같이 줄어든다.
            Flexible(
              child: SizedBox(
                height: (media.size.height * 0.46).clamp(280.0, 460.0),
                child: PageView.builder(
                  controller: _page,
                  // 넘기기만 한다 — 저장은 푸터 'n마리 저장' 에서 한 번에
                  onPageChanged: (i) => setState(() => _idx = i),
                  itemCount: _pets.length,
                  itemBuilder: (_, i) => _PetPage(
                    pet: _pets[i],
                    rec: _rec[_pets[i].petId]!,
                    isFeed: _isFeed,
                    isWeight: _isWeight,
                    recordEnabled: widget.routine.recordEnabled,
                    accent: _accent,
                    saving: _saving,
                    onToggle: () => _toggle(_pets[i]),
                    onChanged: () => _onInput(_rec[_pets[i].petId]!),
                  ),
                ),
              ),
            ),

            // ── 푸터 ───────────────────────────────────────────
            _Footer(
              canPrev: _idx > 0,
              nextName: _isLast ? null : _pets[_idx + 1].petName,
              saving: _saving,
              pendingCount: pending.length,
              onPrev: () => _go(_idx - 1),
              onNext: () => _go(_idx + 1),
              onSave: _saveAll,
            ),
          ],
        ),
      ),
      ),
    );
  }
}

// ── 개체 1장 ──────────────────────────────────────────────────────
class _PetPage extends StatelessWidget {
  final TodayPetStatus pet;
  final _PerPetRec rec;
  final bool isFeed;
  final bool isWeight;
  /// false 면 급여·메모 칸을 숨긴다 — 서버가 기록을 만들지 않는 루틴
  final bool recordEnabled;
  final Color accent;
  final bool saving;
  final VoidCallback onToggle;
  final VoidCallback onChanged;

  const _PetPage({
    required this.pet,
    required this.rec,
    required this.isFeed,
    required this.isWeight,
    this.recordEnabled = true,
    required this.accent,
    required this.saving,
    required this.onToggle,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.xxl, 0, AppSpacing.xxl,
            AppSpacing.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 개체 + 완료 버튼은 **한 덩어리**다 ("이 개체를 끝냈나").
            // 연회색 바탕 위의 흰 카드 — 홈 화면의 섹션들과 같은 규칙.
            Container(
              padding: const EdgeInsets.all(AppSpacing.lg),
              decoration: AppDecor.card,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: const BoxDecoration(
                          color: AppColors.canvas,
                          borderRadius: AppRadius.brMd,
                        ),
                        child: pet.imageUrl != null
                            ? ClipRRect(
                                borderRadius: AppRadius.brMd,
                                child: AppNetworkImage(pet.imageUrl,
                                    fit: BoxFit.cover,
                                    memWidth: 150,
                                    placeholder: const AppIcon(AppIcons.petLine,
                                        size: AppIconSize.md,
                                        color: AppColors.ink3)),
                              )
                            : const AppIcon(AppIcons.petLine,
                                size: AppIconSize.md, color: AppColors.ink3),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(pet.petName,
                                style: AppTextStyles.subheading,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                            if (pet.speciesName.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(pet.speciesName,
                                  style: AppTextStyles.caption,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      // 완료 체크 — 누르면 켜고 끈다(저장은 푸터). 내용을 적으면 저절로 켜진다.
                      // 큰 '○○ 완료' 버튼 + 설명 문구를 대신한다 (2026-12-22).
                      _DoneToggle(
                        on: rec.checked,
                        onTap: saving ? null : onToggle,
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // 몸무게 입력 (WEIGHT 루틴 — 필수)
            // 라벨+입력칸이 바탕에 맨몸으로 떠 있었다. 아래 아코디언들과 같은
            // 층으로 보이게 흰 카드로 묶는다 — 다만 이건 접히지 않는다(필수).
            if (isWeight) ...[
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: AppDecor.card,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('몸무게 (g) *', style: AppTextStyles.label),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      controller: rec.weightCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (v) {
                        rec.weight = v;
                        rec.dirty = true;
                        onChanged();
                      },
                      style: AppTextStyles.body,
                      decoration: AppInputStyles.textarea(hintText: '예: 52.5')
                          .copyWith(suffixText: 'g'),
                    ),
                  ],
                ),
              ),
            ],

            // 급여 내용 아코디언 (feed 타입만)
            if (isFeed && recordEnabled)
              ConfirmAccordion(
                label: '급여 내용',
                optional: true,
                summary: null,
                summaryActive: false,
                open: rec.feedOpen,
                onToggle: () {
                  rec.feedOpen = !rec.feedOpen;
                  onChanged();
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FeedItemsEditor(
                      items: rec.feedItems,
                      petId: pet.petId,
                      bandColor: accent,
                      onChanged: (items) {
                        rec.feedItems = items;
                        rec.dirty = true;
                        onChanged();
                      },
                    ),
                  ],
                ),
              ),

            // 메모 아코디언
            if (recordEnabled)
            ConfirmAccordion(
              label: '메모',
              optional: true,
              summary: null,
              summaryActive: false,
              open: rec.memoOpen,
              onToggle: () {
                rec.memoOpen = !rec.memoOpen;
                onChanged();
              },
              child: AppMemoField(
                controller: rec.memoCtrl,
                onChanged: (v) {
                  rec.memo = v;
                  rec.dirty = true;
                  onChanged(); // 푸터 'n마리 저장' 개수가 따라 바뀐다
                },
                hintText: '예: 1마리 남김 · 식욕 좋음',
              ),
            ),
          ],
        ),
    );
  }
}

// ── 완료 체크 알약 ───────────────────────────────────────────────
// 꺼짐 = 흰 면 + 테두리 + 빈 원, 켜짐 = 진한 초록 면 + 흰 체크. 글자는 늘 '완료' —
// 상태를 글자로 바꾸면('대기'/'저장 시 완료') 누르는 것인지 읽는 것인지 헷갈린다.
class _DoneToggle extends StatelessWidget {
  final bool on;
  final VoidCallback? onTap;
  const _DoneToggle({required this.on, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: on,
      label: '완료',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.brPill,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
            decoration: BoxDecoration(
              color: on ? AppColors.brandAction : AppColors.bg,
              borderRadius: AppRadius.brPill,
              border: Border.all(
                  color: on ? AppColors.brandAction : AppColors.border,
                  width: 1.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(on ? Icons.check_circle : Icons.radio_button_unchecked,
                    size: 20, color: on ? AppColors.bg : AppColors.ink3),
                const SizedBox(width: 6),
                Text('완료',
                    style: AppTextStyles.label.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: on ? AppColors.bg : AppColors.ink2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── 푸터 ─────────────────────────────────────────────────────────
//
// 마지막 개체 전까지 **주 버튼은 '다음 · 이름'** 이다 (2026-11-05 사용자 결정).
// 예전엔 [이전][다음][n마리 저장] 이라 큰 '저장'에 눈이 먼저 가서, 한 마리 적고
// 바로 저장해 버리게 됐다 — 의도한 흐름은 개체를 차례로 넘기며 적는 것이다.
//  · 첫 개체: [다음 · 코코 ›]
//  · 중간 개체: [‹] [저장 n] [다음 · 코코 ›] — 저장·다음은 같은 폭 (2026-12-22)
//  · 마지막 개체: [‹] [n마리 저장] — 저장할 게 없으면 '닫기'
// 전(11-05~12-22)엔 '저장 n' 이 작은 버튼으로 '이전' 자리에 있어 이전 버튼처럼 보였다.
// 이전은 글자 없는 ‹ 아이콘 칸으로 따로 둔다.
class _Footer extends StatelessWidget {
  final bool canPrev;
  final bool saving;

  /// 다음 개체 이름 — null 이면 마지막 개체다
  final String? nextName;

  /// 'n마리 저장' 의 n — 0 이면 주 버튼이 '닫기'가 된다
  final int pendingCount;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback onSave;

  const _Footer({
    required this.canPrev,
    required this.saving,
    required this.nextName,
    required this.pendingCount,
    required this.onPrev,
    required this.onNext,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final isLast = nextName == null;

    // ⛔ 주 버튼 옆에 '취소'를 두지 않는다 — 시트는 핸들을 내리거나 바깥을 눌러 닫는다.
    return Container(
      decoration: const BoxDecoration(
        // 바탕색은 시트와 같게 둔다 — 위쪽 선 하나로 이미 구분되고, 흰 띠를
        // 깔면 `AppSheet` 의 주 버튼 자리(바탕 그대로)와 모양이 갈린다.
        color: AppColors.canvas,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.xxl,
        AppSpacing.md,
        AppSpacing.xxl,
        MediaQuery.of(context).padding.bottom + AppSpacing.lg,
      ),
      child: Row(
        children: [
          if (canPrev) ...[
            _PrevBtn(onTap: onPrev),
            const SizedBox(width: AppSpacing.sm),
          ],
          if (!isLast && pendingCount > 0) ...[
            Expanded(
              child: AppActionButton(
                '저장 $pendingCount',
                tone: AppButtonTone.neutral,
                onPressed: saving ? null : onSave,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(
            child: SizedBox(
              // 7슬롯 주 버튼과 같은 52px — 시트마다 버튼 높이가 다르면
              // 같은 동작인데 다른 화면처럼 보인다.
              height: 52,
              child: !isLast
                  // 화살표는 글자 **뒤** — AppActionButton 의 icon 은 앞에 붙는다
                  ? ElevatedButton(
                      onPressed: onNext,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text('다음 · $nextName',
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                          const SizedBox(width: 4),
                          const AppIcon(AppIcons.chevronRight,
                              size: AppIconSize.sm, color: AppColors.bg),
                        ],
                      ),
                    )
                  : AppActionButton(
                      pendingCount > 0 ? '$pendingCount마리 저장' : '닫기',
                      icon: pendingCount > 0 ? Icons.check : null,
                      loading: saving,
                      onPressed: saving ? null : onSave,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrevBtn extends StatelessWidget {
  final VoidCallback? onTap;
  const _PrevBtn({this.onTap});

  @override
  Widget build(BuildContext context) {
    // ⚠️ 앱 테마의 `minimumSize: Size.fromHeight(52)` 는 **minWidth 가 무한**이다.
    // `Row` 의 비(非)flex 자식에 그대로 두면 `BoxConstraints forces an infinite width`
    // 로 시트가 통째로 안 뜬다 — 크기를 직접 정한다.
    return Semantics(
      label: '이전 개체',
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(52, 52),
          fixedSize: const Size(52, 52),
          padding: EdgeInsets.zero,
        ),
        // 왼쪽 화살표 아이콘이 따로 없어 오른쪽 것을 뒤집는다
        child: Transform.flip(
          flipX: true,
          child: const AppIcon(AppIcons.chevronRight,
              size: AppIconSize.sm, color: AppColors.ink2),
        ),
      ),
    );
  }
}
