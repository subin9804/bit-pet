import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/db/ui_prefs.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_search_field.dart';
import '../../../core/widgets/confirm_modal.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/widgets/species_filter_chips.dart';
import '../../../core/widgets/toast_message.dart';
import '../data/models/pet_models.dart';
import '../providers/pet_provider.dart';
import '../share/data/models/share_models.dart';
import '../share/presentation/bulk_share_sheet.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/widgets/app_network_image.dart';
import '../../../core/widgets/underline_tabs.dart';
import '../../../core/widgets/sex_icon.dart';
import 'widgets/pet_group_tag.dart';
import '../../record/presentation/laying/egg_tab.dart';

/// '내 개체' 화면의 탭 — 0 개체 / 1 알(클러치).
///
/// 알은 개체에 매달린 기록이지만 "지금 품고 있는 알"은 개체를 하나씩 열어보는
/// 성질이 아니라 한 줄로 훑는 성질이라, 개체 상세 안에만 두면 매일 확인할 수가 없다.
///
/// **기본은 언제나 '개체'다.** autoDispose 라서 이 화면을 떠나면(하단 탭 이동) 값이
/// 폐기되고 다시 들어올 때 0 으로 시작한다 — '내 개체'를 열었는데 알 목록이 떠 있으면
/// 자기가 뭘 보고 있는지부터 헷갈린다. 개체 상세로 push 하는 동안은 이 화면이 트리에
/// 남아 있어 구독이 유지되므로, 돌아오면 보던 탭 그대로다(작업 중간이 끊기지 않는다).
final petScreenTabProvider = StateProvider.autoDispose<int>((_) => 0);

/// 개체 다중 선택 모드 on/off (함께 키우기·분양 보내기용)
final petSelectionModeProvider = StateProvider.autoDispose<bool>((_) => false);

/// 선택된 개체 id 집합
final selectedPetIdsProvider = StateProvider.autoDispose<Set<int>>((_) => {});

void _togglePet(WidgetRef ref, int id) {
  final set = {...ref.read(selectedPetIdsProvider)};
  if (!set.add(id)) set.remove(id);
  ref.read(selectedPetIdsProvider.notifier).state = set;
}

void _exitSelection(WidgetRef ref) {
  ref.read(petSelectionModeProvider.notifier).state = false;
  ref.read(selectedPetIdsProvider.notifier).state = {};
}

/// 길게 누르기 = **순서 바꾸기**다 (2026-10-19, 전에는 공유·분양 선택 모드 진입).
/// 선택 모드는 AppBar '공유·분양' 버튼으로만 들어간다.
///
/// 종 필터·검색이 켜져 있으면 순서를 못 바꾼다 — 보이는 건 일부뿐이라, 거기서 옮긴
/// 결과가 '전체' 목록의 어디에 떨어지는지 사용자가 예상할 수 없다. 핸들을 숨기고
/// 길게 누르면 이유만 알린다.
void _showReorderLocked(BuildContext context) {
  showToast(context, "순서는 '전체'에서 바꿀 수 있어요", type: ToastType.info);
}

/// 옮긴 순서 저장 — 화면은 이미 바뀌어 있고, 실패하면 provider 가 되돌린다.
Future<void> _saveOrder(
    BuildContext context, WidgetRef ref, List<Pet> ordered) async {
  try {
    await ref.read(petListProvider.notifier).reorder(ordered);
  } catch (_) {
    if (context.mounted) {
      showToast(context, '순서를 저장하지 못했어요. 잠시 후 다시 시도해주세요.',
          type: ToastType.error);
    }
  }
}

/// 선택한 개체 일괄 삭제 — 확인 모달을 거쳐 `DELETE /api/v1/pets` 한 번으로 처리한다.
///
/// 서버가 전부 성공 아니면 전부 실패로 처리하므로, 실패하면 목록은 그대로 두고
/// 선택 모드도 유지한다 — 사용자가 선택을 고쳐 다시 시도할 수 있어야 한다.
Future<void> _confirmAndDelete(
    BuildContext context, WidgetRef ref, int count) async {
  final ids = ref.read(selectedPetIdsProvider).toList();
  if (ids.isEmpty) return;

  final ok = await ConfirmModal.show(
    context,
    title: '개체 삭제',
    message: '정말로 $count마리의 개체 정보를 삭제하시겠습니까?\n'
        '급여·체중 등 그동안의 기록도 함께 사라지며 복구할 수 없습니다.\n\n'
        '함께 키우는 사람의 목록에서도 사라져요. 계속 키울 사람이 있다면 '
        "삭제 대신 '분양 보내기'로 소유권을 넘겨 주세요.",
    confirmLabel: '삭제',
    isDangerous: true,
  );
  if (!ok) return;

  try {
    await ref.read(petListProvider.notifier).removeAll(ids);
    _exitSelection(ref);
    if (context.mounted) {
      showToast(context, '${ids.length}마리를 삭제했습니다.', type: ToastType.info);
    }
  } catch (e) {
    if (context.mounted) {
      showToast(context, '삭제에 실패했습니다. $e', type: ToastType.error);
    }
  }
}

class PetListScreen extends ConsumerWidget {
  const PetListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selecting = ref.watch(petSelectionModeProvider);
    final selectedCount = ref.watch(selectedPetIdsProvider).length;
    // 선택 모드(공유·분양)는 개체에만 있는 동작이라 그 동안은 탭을 감춘다.
    final tab = selecting ? 0 : ref.watch(petScreenTabProvider);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: selecting
          ? _selectionAppBar(context, ref, selectedCount)
          : _normalAppBar(context, ref, tab),
      body: selecting
          ? const _PetTab()
          : Column(
              children: [
                AppUnderlineTabs(
                  labels: const ['개체', '알'],
                  index: tab,
                  onChanged: (i) =>
                      ref.read(petScreenTabProvider.notifier).state = i,
                ),
                // IndexedStack — 탭을 왕복할 때마다 목록을 다시 불러오지 않는다.
                Expanded(
                  child: IndexedStack(
                    index: tab,
                    children: const [_PetTab(), EggTab()],
                  ),
                ),
              ],
            ),
      bottomNavigationBar:
          selecting ? const _ShareActionBar() : null,
    );
  }

  /// [tab] 이 '알' 이면 개체 전용 동작(공유·분양, 일괄 등록, 추가)을 내린다 —
  /// 알 탭의 추가는 '＋ 산란 등록' 하나뿐이고 그건 탭 안에 있다.
  PreferredSizeWidget _normalAppBar(
      BuildContext context, WidgetRef ref, int tab) {
    if (tab != 0) {
      return AppBar(
        backgroundColor: AppColors.canvas,
        title: const Text('내 개체'),
        titleSpacing: AppSpacing.xl,
      );
    }
    return AppBar(
      // ⚠️ 흰 AppBar + 연회색 본문이면 머리만 다른 색으로 떠 있어 경계선이
      // 생긴다 — 한 화면이 두 장으로 쪼개져 보였다. 헤더도 바탕색으로.
      backgroundColor: AppColors.canvas,
      // 제목 위에 영문 소제목('manage', 12px/자간 1.5)을 얹고 있었다.
      // 홈 헤더에서 걷어낸 것과 같은 종류의 장식이다 — 두 줄짜리 제목이 되어
      // AppBar 만 높아지고, 읽을 정보는 아래 한 줄뿐이다. 내비 라벨과 같은 말로.
      title: const Text('내 개체'),
      titleSpacing: AppSpacing.xl,
      actions: [
        // '공유·분양'은 개체 수 줄(_PetCountLine)로 내려갔다 — 목록을 보며 고르는
        // 동작이라 목록 바로 위가 맞고, 여기 셋이 다 있으면 360 폭 폰에서 제목이
        // '내 ...'로 잘렸다 (2026-12-06).
        // 일괄 등록 — 아이콘(library_add)만 있을 땐 무슨 버튼인지 알기 어려웠다
        // (2026-12-06 사용자 지적). 글자를 같이 단다.
        TextButton.icon(
          onPressed: () => context.push('/pets/bulk-new'),
          icon: const Icon(Icons.library_add_outlined, size: 16),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.ink2,
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            textStyle:
                AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700),
          ),
          label: const Text('일괄 등록'),
        ),
        const SizedBox(width: AppSpacing.xs),
        Padding(
          padding: const EdgeInsets.only(right: AppSpacing.xl, left: 0),
          child: ElevatedButton.icon(
            onPressed: () => context.push('/pets/new'),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('추가'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brandAction,
              foregroundColor: AppColors.bg,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg, vertical: 0),
              textStyle:
                  AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }

  PreferredSizeWidget _selectionAppBar(
      BuildContext context, WidgetRef ref, int count) {
    return AppBar(
      backgroundColor: AppColors.canvas,
      leading: IconButton(
        tooltip: '선택 모드 끝내기',
        icon: const Icon(Icons.close),
        onPressed: () => _exitSelection(ref),
      ),
      title: Text(count == 0 ? '개체 선택' : '$count마리 선택됨'),
      titleSpacing: 0,
      actions: [
        IconButton(
          onPressed:
              count == 0 ? null : () => _confirmAndDelete(context, ref, count),
          icon: const Icon(Icons.delete_outline, size: AppIconSize.md),
          color: AppColors.error,
          disabledColor: AppColors.ink3,
          tooltip: '선택한 개체 삭제',
        ),
        const SizedBox(width: 4),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(28),
        child: Container(
          width: double.infinity,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.sm),
          child: Text(
            // 공유받은·이별한 개체는 목록에 남되 흐리게 막혀 있다 — 왜 못 고르는지 맨 위에서 알린다
            // (공유받은 것 2026-11-23, 이별한 것 2026-11-26 — 섞어 고르면 헷갈린다는 사용자 결정)
            '공유받은 개체·이별한 개체는 선택할 수 없어요',
            style: AppTextStyles.caption,
          ),
        ),
      ),
    );
  }
}

// ── 하단 공유 액션바 (선택 모드) ────────────────────────────────────────────

class _ShareActionBar extends ConsumerWidget {
  const _ShareActionBar();

  Future<void> _startShare(
      BuildContext context, WidgetRef ref, ShareInviteType type) async {
    final selectedIds = ref.read(selectedPetIdsProvider);
    if (selectedIds.isEmpty) return;
    // 이별한 개체는 새로 공유·분양하지 않는다 (서버도 건너뛴다). 타일에서 이미 못 고르게
    // 막지만, 고른 뒤 다른 기기에서 이별 처리됐을 수 있어 여기서도 한 번 거른다.
    final deceased = {
      for (final p in ref.read(petListProvider).valueOrNull ?? const <Pet>[])
        if (p.isDeceased) p.id,
    };
    final ids = selectedIds.where((id) => !deceased.contains(id)).toList();
    if (ids.isEmpty) {
      showToast(context, '이별한 개체는 공유·분양할 수 없어요', type: ToastType.warning);
      return;
    }
    if (ids.length < selectedIds.length) {
      showToast(context, '이별한 ${selectedIds.length - ids.length}마리는 빼고 보낼게요');
    }
    final ok = await showBulkShareSheet(context, petIds: ids, inviteType: type);
    if (ok == true) {
      _exitSelection(ref);
      ref.read(petListProvider.notifier).load();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSelection = ref.watch(selectedPetIdsProvider).isNotEmpty;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.sm),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.line)),
        ),
        child: Row(
          children: [
            Expanded(
              child: _SelectionAction(
                icon: Icons.group_add_outlined,
                label: '함께 키우기',
                enabled: hasSelection,
                onTap: () => _startShare(context, ref, ShareInviteType.share),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _SelectionAction(
                icon: Icons.swap_horiz,
                label: '분양 보내기',
                enabled: hasSelection,
                // 분양은 '경고'가 아니라 소유권이 넘어가는 다른 성격의 동작이다.
                // 기존의 채도 높은 error 레드는 앱 팔레트에서 혼자 튀었고,
                // 삭제와 같은 위험 신호로도 읽혔다 → 팔레트 안의 코랄 톤으로.
                bg: AppColors.petCoral,
                fg: AppColors.petCoralInk,
                onTap: () =>
                    _startShare(context, ref, ShareInviteType.transfer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 선택 모드 하단 액션 버튼 — 앱 공통 톤(각진 모서리·팔레트 색·1px 라인)
class _SelectionAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  /// 채움색. 없으면 카드색 + 프라이머리 테두리(보조 액션)
  final Color? bg;
  final Color? fg;

  const _SelectionAction({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    this.bg,
    this.fg,
  });

  @override
  Widget build(BuildContext context) {
    final filled = bg != null;
    // ⚠️ 비워둔 쪽(함께 키우기)의 기본색이 `primary` 였다 — 이 토큰은 초록이
    // 아니라 **먹색**이라 테두리·글씨가 검게 찍혀 옆의 코랄(분양)보다 무거워
    // 보였다. 보조 액션이지만 '권하는' 동작이므로 브랜드 틴트 계열로 간다.
    final content = enabled
        ? (fg ?? AppColors.brandTintInk)
        : AppColors.ink3;

    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 150),
        opacity: enabled ? 1 : 0.5,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: filled ? bg : AppColors.surface,
            border: Border.all(
              color: filled
                  ? (fg ?? AppColors.brandTintInk).withValues(alpha: 0.28)
                  : (enabled ? AppColors.brandAction : AppColors.line),
            ),
            borderRadius: AppRadius.brMd,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: AppIconSize.md, color: content),
              const SizedBox(width: AppSpacing.sm),
              Text(label,
                  style: AppTextStyles.bodyBold.copyWith(color: content)),
            ],
          ),
        ),
      ),
    );
  }
}

// ── 개체 탭 ──────────────────────────────────────────────────────────────────

class _PetTab extends ConsumerStatefulWidget {
  const _PetTab();

  @override
  ConsumerState<_PetTab> createState() => _PetTabState();
}

class _PetTabState extends ConsumerState<_PetTab> {
  String _query = '';
  int? _selectedSpeciesId;
  int? _selectedGroupId;

  /// 검색·종·그룹 어느 것도 안 건 상태 — 전체가 다 보인다
  bool get _noFilter =>
      _query.isEmpty && _selectedSpeciesId == null && _selectedGroupId == null;

  @override
  Widget build(BuildContext context) {
    final petsAsync = ref.watch(petListProvider);
    final selecting = ref.watch(petSelectionModeProvider);

    // 보기 방식은 화면 state 가 아니라 기기에 남는 설정이다. 전에는 로컬
    // state 라서 탭을 벗어나기만 해도 2열로 돌아갔는데, 1열로 보는 사람은
    // **매번 다시 눌러야 했다**. 고른 쪽이 그대로 있어야 고른 의미가 있다.
    final isGridView = ref.watch(petListGridProvider);

    // 필터칩은 내 개체에 실제로 있는 종만 띄운다 ([SpeciesFilterChips]).
    final allPets = petsAsync.valueOrNull ?? const <Pet>[];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl, AppSpacing.md, AppSpacing.xl, AppSpacing.sm),
          // 검색창은 앱 전체가 [AppSearchField] 하나만 쓴다 — 모양(흰 카드)·
          // 힌트색·지우기 버튼이 루틴·FAB 의 같은 칸과 어긋나지 않게.
          child: AppSearchField(
            value: _query,
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          child: SpeciesFilterChips(
            pets: allPets,
            selectedSpeciesId: _selectedSpeciesId,
            onChanged: (id) => setState(() => _selectedSpeciesId = id),
            selectedGroupId: _selectedGroupId,
            onGroupChanged: (id) => setState(() => _selectedGroupId = id),
            // 목록 자체가 카운트('총 N마리')를 따로 보여주는 자리라
            // 칩마다 숫자를 또 붙이면 숫자가 두 겹이 된다.
            showCount: false,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Expanded(
          child: petsAsync.when(
            loading: () => const SkeletonCardList(),
            error: (e, _) => EmptyState(
              message: '불러오지 못했어요',
              // 예전엔 `e.toString()` 을 그대로 띄웠다. 사용자는 읽을 수 없고
              // 할 수 있는 것도 없는 글자다 — 원인은 로그로 본다.
              subMessage: '연결을 확인하고 다시 시도해주세요.',
              icon: Icons.cloud_off,
              tone: EmptyTone.neutral,
              actionLabel: '다시 시도',
              onAction: () => ref.read(petListProvider.notifier).load(),
            ),
            data: (allPets) {
              final pets = allPets.where((p) {
                final matchQuery = _query.isEmpty ||
                    p.name.toLowerCase().contains(_query.toLowerCase()) ||
                    p.speciesName
                        .toLowerCase()
                        .contains(_query.toLowerCase());
                final matchCategory = _selectedSpeciesId == null ||
                    p.speciesId == _selectedSpeciesId;
                final matchGroup =
                    _selectedGroupId == null || p.groupId == _selectedGroupId;
                // 공유·분양·삭제는 전부 소유자(OWNER) 전용이지만, 공유받은 개체를
                // 빼버리면 그냥 사라진 것처럼 보인다 — 남겨두고 타일에서 막는다 (2026-11-23 사용자 결정)
                return matchQuery && matchCategory && matchGroup;
              }).toList();

              // 순서는 '전체'가 다 보일 때만 바꾼다 (_showReorderLocked 주석).
              // 선택 모드에서는 길게 누르기도 드래그도 끈다 — 탭이 체크 토글이다.
              final canReorder =
                  !selecting && _noFilter;

              if (pets.isEmpty) {
                return selecting
                    ? const EmptyState(
                        message: '조건에 맞는 개체가 없어요',
                        subMessage: '검색어나 필터를 바꿔보세요.',
                        icon: Icons.search_off,
                        tone: EmptyTone.neutral,
                      )
                    // 비어 있어도 개수 줄(보기 전환 토글 포함)은 남긴다 — 필터로 0마리가 된
                    // 순간 토글이 사라졌다 생기면 화면이 들썩인다 (2026-10-30 사용자 결정)
                    : Column(
                        children: [
                          _PetCountLine(
                            shown: 0,
                            total: allPets.length,
                            isGrid: isGridView,
                            onViewChanged: (v) =>
                                ref.read(petListGridProvider.notifier).set(v),
                          ),
                          Expanded(
                            child: EmptyState(
                              message: _noFilter
                                  ? '아직 등록한 개체가 없어요'
                                  : '조건에 맞는 개체가 없어요',
                              subMessage: _noFilter
                                  ? '첫 개체를 등록하면 기록을 쌓을 수 있어요.'
                                  : '검색어나 필터를 바꿔보세요.',
                              icon: _noFilter
                                  ? Icons.pets
                                  : Icons.search_off,
                              tone: _noFilter
                                  ? EmptyTone.brand
                                  : EmptyTone.neutral,
                              actionLabel: _noFilter
                                  ? '개체 등록'
                                  : null,
                              onAction: _noFilter
                                  ? () => context.push('/pets/new')
                                  : null,
                            ),
                          ),
                        ],
                      );
              }
              return RefreshIndicator(
                onRefresh: () => ref.read(petListProvider.notifier).load(),
                child: Column(
                  children: [
                    _PetCountLine(
                      shown: pets.length,
                      total: allPets.length,
                      isGrid: isGridView,
                      onShare: selecting
                          ? null
                          : () => ref
                              .read(petSelectionModeProvider.notifier)
                              .state = true,
                      onViewChanged: (v) =>
                          ref.read(petListGridProvider.notifier).set(v),
                    ),
                    Expanded(
                      child: isGridView
                          ? _PetGrid(pets: pets, canReorder: canReorder)
                          : _PetListView(pets: pets, canReorder: canReorder),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// 격자 ↔ 목록 보기 토글.
///
/// ⚠️ 전에는 `IconButton` 2개를 나란히 뒀는데, **아이콘이 거기 있는 줄도 모른다**는
/// 지적을 받았다. 색만 다른 두 아이콘은 "버튼"으로 보이지 않는다 —
/// 눌릴 수 있다는 걸 보여주는 건 테두리와 바탕이다. 흰 알약 안에서 고른 쪽만
/// 틴트로 칠하는 분절 토글(segmented)로 바꿨다: 선택 상태와 나머지 선택지가
/// 한눈에 같이 보인다.
class _ViewToggle extends StatelessWidget {
  final bool isGrid;
  final ValueChanged<bool> onChanged;
  const _ViewToggle({required this.isGrid, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.brPill,
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          _ViewToggleTile(
            icon: Icons.grid_view,
            tooltip: '격자로 보기',
            active: isGrid,
            onTap: () => onChanged(true),
          ),
          _ViewToggleTile(
            icon: Icons.view_agenda_outlined,
            tooltip: '목록으로 보기',
            active: !isGrid,
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

class _ViewToggleTile extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;
  const _ViewToggleTile({
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 36,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? AppColors.brandTint : Colors.transparent,
            borderRadius: AppRadius.brPill,
          ),
          child: Icon(icon,
              size: 18,
              color: active ? AppColors.brandTintInk : AppColors.ink3),
        ),
      ),
    );
  }
}

/// 지금 보고 있는 개체 수 한 줄.
///
/// 검색·종 필터가 걸려 있으면 '전체 N마리 중'을 함께 보여준다 — 숫자만 띄우면
/// 필터가 걸린 걸 잊은 사람이 개체가 사라졌다고 읽는다.
class _PetCountLine extends StatelessWidget {
  final int shown;
  final int total;

  /// 보기 방식 토글을 이 줄의 오른쪽 끝에 함께 그린다.
  /// 목록이 비어도 이 줄은 남는다 (빈 상태 위에 그대로 그린다).
  final bool isGrid;
  final ValueChanged<bool> onViewChanged;

  /// '공유·분양' (선택 모드로 들어감). null 이면 안 그린다 — 목록이 비었거나
  /// 이미 선택 모드일 때.
  final VoidCallback? onShare;

  const _PetCountLine({
    required this.shown,
    required this.total,
    required this.isGrid,
    required this.onViewChanged,
    this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    final filtered = shown != total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl, AppSpacing.xs, AppSpacing.xl, AppSpacing.sm),
      child: Row(
        children: [
          Text(
            filtered ? '$shown마리' : '총 $shown마리',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.ink2,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (filtered)
            Text(
              ' · 전체 $total마리 중',
              style: AppTextStyles.caption.copyWith(color: AppColors.ink3),
            ),
          const Spacer(),
          if (onShare != null) ...[
            TextButton.icon(
              onPressed: onShare,
              icon: const Icon(Icons.group_add, size: 16),
              label: const Text('공유·분양'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.ink2,
                minimumSize: const Size(0, 36),
                padding:
                    const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                textStyle: AppTextStyles.caption
                    .copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
          // 보기 토글은 필터칩 줄 끝에 있었다. 거기는 가로 스크롤이 끝나는
          // 자리라 칩이 많으면 칩이 토글에 바짝 붙어 **같은 줄의 또 다른 칩**
          // 처럼 보였다. 이 줄은 스크롤이 없고 "지금 무엇을 보고 있나"를
          // 말하는 줄이라 보기 방식과 축이 같다.
          _ViewToggle(isGrid: isGrid, onChanged: onViewChanged),
        ],
      ),
    );
  }
}

/// 갤러리 — 3열, 길게 눌러 끌면 순서가 바뀐다.
///
/// Flutter 에는 격자용 Reorderable 위젯이 없어 칸마다 [LongPressDraggable] +
/// [DragTarget] 을 직접 단다. 끌고 다니는 동안은 [_dragOrder] 로만 자리를 바꿔 보여주고,
/// 손을 떼는 순간 한 번 저장한다(칸을 지날 때마다 저장하지 않는다).
///
/// ⚠️ 칸은 `GridView(children:)` + `ValueKey(pet.id)` 다. builder 로 만들면 자리가
/// 바뀔 때 위젯이 다른 개체로 재사용돼 끌고 있던 [Draggable] 이 버려지고,
/// 그러면 `onDragEnd` 가 불리지 않아 저장이 안 된다.
class _PetGrid extends ConsumerStatefulWidget {
  final List<Pet> pets;
  final bool canReorder;
  const _PetGrid({required this.pets, required this.canReorder});

  @override
  ConsumerState<_PetGrid> createState() => _PetGridState();
}

class _PetGridState extends ConsumerState<_PetGrid> {
  /// 끄는 동안의 임시 순서. null 이면 provider 순서 그대로.
  List<Pet>? _dragOrder;

  List<Pet> get _shown => _dragOrder ?? widget.pets;

  void _hover(int draggedId, int targetId) {
    if (draggedId == targetId) return;
    final list = [..._shown];
    final from = list.indexWhere((p) => p.id == draggedId);
    final to = list.indexWhere((p) => p.id == targetId);
    if (from < 0 || to < 0) return;
    list.insert(to, list.removeAt(from));
    setState(() => _dragOrder = list);
  }

  void _commit() {
    final order = _dragOrder;
    if (order == null) return;
    final changed = order.map((p) => p.id).join(',') !=
        widget.pets.map((p) => p.id).join(',');
    // provider 를 먼저 바꾸고(동기) 임시 순서를 지운다 — 반대면 한 프레임 원래 자리로 튄다
    if (changed) _saveOrder(context, ref, order);
    setState(() => _dragOrder = null);
  }

  @override
  Widget build(BuildContext context) {
    final pets = _shown;
    // ⛔ 전에는 2열이 하한이었다 — 3열(카드 폭 ~100px)에 이름·종·체중을 넣으면 전부
    //    말줄임이 걸렸다. 체중을 카드에서 빼고(목록 모드·상세에는 그대로) 이름·종 두 줄만
    //    남겨서 3열이 된다. 체중을 다시 넣으려면 2열로 돌아가야 한다.
    //
    // 칸 높이는 비율이 아니라 '사진 정사각형 + 글자 두 줄'로 계산한다. 비율로 고정하면
    // OS 글자 크기를 키운 사람에게 정보칸이 넘친다(아래 _PetCard 주석).
    return LayoutBuilder(builder: (context, constraints) {
      const cols = 3;
      const pad = AppSpacing.xl;
      const gap = AppSpacing.sm;
      final cellW =
          (constraints.maxWidth - pad * 2 - gap * (cols - 1)) / cols;
      final scaler = MediaQuery.textScalerOf(context);
      // 태블릿은 칸이 폰의 1.6~2배로 커지는데 사진 배지·이름·종이 폰 크기 그대로라
      // 빈 카드처럼 보였다 (2026-12-02). 칸 폭에 맞춰 함께 키운다 — 폰(칸 ~110~125)은 1.
      final k = (cellW / 130).clamp(1.0, 1.8);
      // 이름 15px · 종 13px, 둘 다 줄높이 1.5 (AppTextStyles). 끝의 +2 는 반올림 여유
      final infoH = AppSpacing.sm * k * 2 +
          scaler.scale(15 * k) * 1.5 + 2 + scaler.scale(13 * k) * 1.5 + 2;
      final cellH = cellW + infoH;

      return GridView(
        // 몇 마리 안 돼 화면이 안 차도 당겨서 새로고침되게
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(pad),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          crossAxisSpacing: gap,
          mainAxisSpacing: gap,
          mainAxisExtent: cellH,
        ),
        children: [
          for (final pet in pets)
            KeyedSubtree(
              key: ValueKey(pet.id),
              child: widget.canReorder
                  ? _draggableCell(pet, Size(cellW, cellH), k)
                  : _PetCard(pet: pet, canReorder: false, scale: k),
            ),
        ],
      );
    });
  }

  Widget _draggableCell(Pet pet, Size size, double k) {
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) {
        _hover(d.data, pet.id);
        return true;
      },
      onAcceptWithDetails: (_) => _commit(),
      builder: (context, _, _) => LongPressDraggable<int>(
        data: pet.id,
        onDragStarted: () => setState(() => _dragOrder = [...widget.pets]),
        onDragEnd: (_) => _commit(),
        feedback: SizedBox.fromSize(
          size: size,
          child: Material(
            type: MaterialType.transparency,
            child: Transform.scale(
              scale: 1.05,
              child: _PetCard(pet: pet, canReorder: true, scale: k),
            ),
          ),
        ),
        childWhenDragging: Opacity(
          opacity: 0.3,
          child: _PetCard(pet: pet, canReorder: true, scale: k),
        ),
        child: _PetCard(pet: pet, canReorder: true, scale: k),
      ),
    );
  }
}

class _PetCard extends ConsumerWidget {
  final Pet pet;

  /// true 면 길게 누르기를 바깥 [LongPressDraggable] 이 가져간다.
  /// false 면 (필터·검색 중) 길게 눌렀을 때 이유만 알린다. 선택 모드에선 아무 일도 없다.
  final bool canReorder;

  /// 칸 크기에 따른 배율(_PetGrid). 폰은 1, 태블릿에서 커진다.
  final double scale;
  const _PetCard({required this.pet, required this.canReorder, this.scale = 1});

  Color get _bgColor {
    // 개체 지정색은 걷어냈다 — 저장된 hex 를 그대로 칠하던 자리다.
    // 자세한 이유는 core/theme/pale_palette.dart 주석 참고.
    return AppColors.bgAlt;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selecting = ref.watch(petSelectionModeProvider);
    final selected = ref.watch(selectedPetIdsProvider).contains(pet.id);
    final locked = selecting && (!pet.isOwner || pet.isDeceased);

    final tile = GestureDetector(
      onTap: locked
          ? null
          : selecting
          ? () => _togglePet(ref, pet.id)
          : () => context.push('/pets/${pet.id}'),
      onLongPress: selecting || canReorder
          ? null
          : () => _showReorderLocked(context),
      child: Container(
        // 카드 위쪽 절반이 사진으로 꽉 차는 구조라, 자르지 않으면 사진이
        // 둥근 모서리를 그대로 뚫고 나온다 — 테두리만 둥글고 내용은 각진 모양이 된다.
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: AppRadius.brLg,
          color: AppColors.surface,
          // 선으로만 나눠서 카드가 바탕에 눌려 있었다. elev1 — 있는 줄 모를
          // 만큼 옅고, 없으면 허전한 정도의 그림자다.
          boxShadow: AppShadows.elev1,
        ),
        // 테두리는 내용 **위에** 그린다. decoration 에 두면 사진 칸(bgAlt)이 선을 덮어
        // 위쪽·사진 옆 테두리가 사라지고 선택 테두리도 아래 정보칸에만 보였다 (2026-11-24).
        foregroundDecoration: BoxDecoration(
          borderRadius: AppRadius.brLg,
          border: Border.all(
            color: selected ? AppColors.brandAction : AppColors.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 사진이 남는 높이를 다 먹고, 정보칸은 글자만큼만 — 칸 높이는 _PetGrid 가 계산한다
            Expanded(
              child: Stack(
                children: [
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: _bgColor,
                    ),
                    child: pet.profileImageUrl != null
                        ? AppNetworkImage(pet.profileImageUrl,
                                fit: BoxFit.cover,
                                memWidth: 300,
                                placeholder: _spriteIcon())
                        : _spriteIcon(),
                  ),
                  if (selecting && !locked)
                    Positioned(
                      top: 8 * scale,
                      left: 8 * scale,
                      child: _CheckBadge(selected: selected, size: 22 * scale),
                    ),
                  Positioned(
                    top: 8 * scale,
                    right: 8 * scale,
                    child: Container(
                      width: 22 * scale,
                      height: 22 * scale,
                      decoration: BoxDecoration(
                        color: AppColors.surface.withValues(alpha: 0.85),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: SexIcon.fromCode(pet.gender, size: 13 * scale),
                      ),
                    ),
                  ),
                  // 그룹 — 사진 위 왼쪽 아래. 정보칸에 줄을 더하면 칸 높이가 개체마다
                  // 달라지므로 사진에 얹는다. 그룹 없는 개체는 아무것도 안 그린다.
                  if (pet.groupName != null)
                    Positioned(
                      left: 6 * scale,
                      right: 6 * scale,
                      bottom: 6 * scale,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: PetGroupTag(pet.groupName!,
                            scale: scale, onPhoto: true),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.all(AppSpacing.sm * scale),
              // ⚠️ 여기서 overflow 가 났었다 — 정보칸을 카드 높이의 4/10 로 **고정**해 두고
              // 이름·종·체중을 쌓았더니, OS 글자 크기를 키운 사람(textScaler > 1)에게
              // 넘쳤다. 지금은 정보칸이 글자 높이만큼 잡히고 사진이 나머지를 먹는다.
              // 3열이라 체중은 뺐다(_PetGrid 주석) — 이름·종 두 줄.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _PetName(pet: pet, scale: scale),
                  const SizedBox(height: 2),
                  _FitSpecies(pet.speciesName, scale: scale),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    // 공유받은·이별한 개체 — 목록엔 남기되 흐리게, 탭은 막는다
    return locked ? Opacity(opacity: 0.4, child: tile) : tile;
  }

  // 사진 없는 카드는 그 개체의 종 실루엣으로 메운다. 전부 도마뱀이면
  // 뱀만 키우는 사람의 목록이 통째로 거짓말을 한다.
  Widget _spriteIcon() => Center(
      child: AppIcon(AppIcons.species(pet.speciesSubcategory),
          size: 36 * scale, color: AppColors.ink.withValues(alpha: 0.3)));
}

/// 갤러리 카드의 종 이름. 칸에 안 들어가면 글자를 조금씩 줄여서 한 줄에 맞춘다.
///
/// 3열 카드라 폭이 좁아서, 폰이 작거나 OS 글자 크기를 키우면 '러시안 육지거북' 같은
/// 7~8글자 종이 '러시안 육지…'로 잘렸다 (2026-12-07 요청). 13 → 최소 10.5 까지만 줄인다.
/// 그보다 작으면 못 읽으니, 그래도 넘치는 긴 이름은 그때 말줄임.
class _FitSpecies extends StatelessWidget {
  final String text;
  final double scale;
  const _FitSpecies(this.text, {this.scale = 1});

  static const _max = 13.0;
  static const _min = 10.5;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, c) {
      var size = _max * scale;
      final floor = _min * scale;
      while (size > floor) {
        final tp = TextPainter(
          text: TextSpan(text: text, style: AppTextStyles.caption.copyWith(fontSize: size)),
          textScaler: scaler,
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final fits = tp.width <= c.maxWidth;
        tp.dispose();
        if (fits) break;
        size -= 0.5 * scale;
      }
      // 줄 높이는 원래 크기로 고정 — 글자만 줄고 칸 높이는 그대로라 같은 줄 카드의
      // 사진 경계가 어긋나지 않는다.
      return Text(text,
          style: AppTextStyles.caption.copyWith(fontSize: size),
          strutStyle: StrutStyle.fromTextStyle(
              AppTextStyles.caption.copyWith(fontSize: _max * scale),
              forceStrutHeight: true),
          maxLines: 1,
          overflow: TextOverflow.ellipsis);
    });
  }
}

/// 개체 이름 — 이별한 개체는 이름 뒤에 🌈 (상세 화면 프로필 배지와 같은 표식).
/// 목록 맨 아래로 내려가긴 하지만, 그것만으론 훑어볼 때 알아채기 어렵다.
class _PetName extends StatelessWidget {
  final Pet pet;
  final double scale;
  const _PetName({required this.pet, this.scale = 1});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Flexible(
          child: Text(pet.name,
              style: AppTextStyles.bodyBold.copyWith(
                  fontSize: (AppTextStyles.bodyBold.fontSize ?? 15) * scale),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ),
        if (pet.isDeceased) ...[
          const SizedBox(width: 4),
          const Text('🌈', style: TextStyle(fontSize: 12)),
        ],
      ],
    );
  }
}

/// 선택 모드 체크 배지
class _CheckBadge extends StatelessWidget {
  final bool selected;
  final double size;
  const _CheckBadge({required this.selected, this.size = 22});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: selected
            ? AppColors.brandAction
            : AppColors.surface.withValues(alpha: 0.9),
        shape: BoxShape.circle,
        border: Border.all(
            color: selected ? AppColors.brandAction : AppColors.ink3,
            width: 1.5),
      ),
      child: selected
          ? Icon(Icons.check, size: AppIconSize.sm * size / 22, color: AppColors.bg)
          : null,
    );
  }
}

/// 목록 모드 — 순서를 바꿀 수 있으면 왼쪽 `≡` 핸들(바로 끌림) 또는 타일 길게 누르기로 옮긴다.
/// 필터·검색·선택 모드에선 핸들을 숨긴 평범한 목록이다.
class _PetListView extends ConsumerWidget {
  final List<Pet> pets;
  final bool canReorder;
  const _PetListView({required this.pets, required this.canReorder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!canReorder) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.xl),
        itemCount: pets.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (_, i) => _PetListTile(pet: pets[i]),
      );
    }
    // ReorderableListView 에는 separated 가 없다 — 칸 아래 여백으로 간격을 만들고,
    // 마지막 칸 여백만큼 바깥 아래 패딩을 줄인다.
    return ReorderableListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl, AppSpacing.xl, AppSpacing.xl, AppSpacing.md),
      buildDefaultDragHandles: false,
      itemCount: pets.length,
      // 기본 proxy 는 네모난 Material 그림자를 씌워 둥근 카드 밖으로 각이 진다.
      // 카드가 자기 그림자를 이미 갖고 있으니 투명하게 띄우기만 한다.
      proxyDecorator: (child, _, _) =>
          Material(type: MaterialType.transparency, child: child),
      // onReorderItem 은 newIndex 를 '빼고 난 뒤' 기준으로 이미 맞춰 준다
      onReorderItem: (oldIndex, newIndex) {
        if (newIndex == oldIndex) return;
        final list = [...pets];
        list.insert(newIndex, list.removeAt(oldIndex));
        _saveOrder(context, ref, list);
      },
      itemBuilder: (_, i) => Padding(
        key: ValueKey(pets[i].id),
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: ReorderableDelayedDragStartListener(
          index: i,
          child: _PetListTile(pet: pets[i], reorderIndex: i),
        ),
      ),
    );
  }
}

class _PetListTile extends ConsumerWidget {
  final Pet pet;

  /// 순서를 바꿀 수 있을 때만 값이 있다 — 왼쪽 `≡` 핸들이 이 자리로 끌기 시작한다.
  /// null 이면 핸들이 없고, (선택 모드가 아니면) 길게 눌렀을 때 이유만 알린다.
  final int? reorderIndex;
  const _PetListTile({required this.pet, this.reorderIndex});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selecting = ref.watch(petSelectionModeProvider);
    final selected = ref.watch(selectedPetIdsProvider).contains(pet.id);
    final locked = selecting && (!pet.isOwner || pet.isDeceased);
    final canReorder = reorderIndex != null;

    // ⚠️ `ListTile` 은 `tileColor` 를 자기가 칠하므로 **그림자를 넣을 자리가
    // 없다**(shape 의 border 까지가 한계였다). 그래서 카드 모양·그림자는 바깥
    // Container 가 그리고 타일은 투명하게 얹는다 — 2열 카드와 같은 무게로.
    // 모서리도 `borderRadius` 를 안 줘서 1열 모드만 각이 서 있었다.
    final tile = Container(
      // 타일의 잉크 효과가 둥근 모서리를 뚫고 네모로 번지지 않게 자른다.
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.brLg,
        border: Border.all(
            color: selected ? AppColors.brandAction : AppColors.border,
            width: selected ? 2 : 1),
        boxShadow: AppShadows.elev1,
      ),
      child: Row(
        children: [
          if (canReorder)
            // 핸들은 누르자마자 끌린다(길게 누를 필요 없음) — 타일 쪽 길게 누르기와 별개
            ReorderableDragStartListener(
              index: reorderIndex!,
              child: const Padding(
                padding: EdgeInsets.only(
                    left: AppSpacing.md, top: AppSpacing.md, bottom: AppSpacing.md),
                child: Icon(Icons.drag_handle,
                    size: AppIconSize.md, color: AppColors.ink3),
              ),
            ),
          Expanded(
            // 카드(흰 DecoratedBox) 위라 투명 Material 을 한 겹 둔다 — 없으면 물결이 카드 밑에
            // 그려져 안 보이고, 디버그에서는 ListTile 이 assert 를 던진다
            child: Material(
              type: MaterialType.transparency,
              child: ListTile(
              onTap: locked
          ? null
          : selecting
                  ? () => _togglePet(ref, pet.id)
                  : () => context.push('/pets/${pet.id}'),
              // 순서를 바꿀 수 있으면 길게 누르기는 바깥 ReorderableDelayedDragStartListener 몫
              onLongPress: selecting || canReorder
                  ? null
                  : () => _showReorderLocked(context),
              contentPadding: EdgeInsets.only(
                  left: canReorder ? AppSpacing.sm : AppSpacing.md,
                  right: AppSpacing.md,
                  top: AppSpacing.xs,
                  bottom: AppSpacing.xs),
              shape: const RoundedRectangleBorder(borderRadius: AppRadius.brLg),
              tileColor: Colors.transparent,
              leading: selecting && !locked
                  ? _CheckBadge(selected: selected)
                  : _PetAvatarSmall(pet: pet),
              title: _PetName(pet: pet),
              // 그룹이 있으면 종 옆에 이름표. 없으면 종 한 줄 그대로
              subtitle: pet.groupName == null
                  ? Text(pet.speciesName, style: AppTextStyles.caption)
                  : Row(
                      children: [
                        Flexible(
                          child: Text(pet.speciesName,
                              style: AppTextStyles.caption,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                        ),
                        const SizedBox(width: 6),
                        Flexible(child: PetGroupTag(pet.groupName!)),
                      ],
                    ),
              trailing: pet.latestWeightG != null
                  ? Text('${pet.latestWeightG!.toStringAsFixed(0)}g',
                      style: AppTextStyles.caption)
                  : null,
              ),
            ),
          ),
        ],
      ),
    );
    // 공유받은·이별한 개체 — 목록엔 남기되 흐리게, 탭은 막는다
    return locked ? Opacity(opacity: 0.4, child: tile) : tile;
  }
}

class _PetAvatarSmall extends StatelessWidget {
  final Pet pet;
  const _PetAvatarSmall({required this.pet});

  Color get _color {
    // 개체 지정색은 걷어냈다 — 저장된 hex 를 그대로 칠하던 자리다.
    // 자세한 이유는 core/theme/pale_palette.dart 주석 참고.
    return AppColors.bgAlt;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(color: _color, shape: BoxShape.circle),
      child: pet.profileImageUrl != null
          ? ClipOval(
              child: AppNetworkImage(pet.profileImageUrl,
                  fit: BoxFit.cover,
                  memWidth: 120,
                  placeholder: AppIcon(
                      AppIcons.species(pet.speciesSubcategory),
                      color: AppColors.primary.withValues(alpha: 0.4),
                      size: 20)))
          : AppIcon(AppIcons.species(pet.speciesSubcategory),
              color: AppColors.primary.withValues(alpha: 0.4), size: 20),
    );
  }
}

