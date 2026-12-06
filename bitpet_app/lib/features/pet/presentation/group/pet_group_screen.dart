import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/api/api_response.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimens.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/app_buttons.dart';
import '../../../../core/widgets/app_sheet.dart';
import '../../../../core/widgets/confirm_modal.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/pet_avatar.dart';
import '../../../../core/widgets/step_shell.dart';
import '../../../../core/widgets/toast_message.dart';
import '../../data/models/pet_models.dart';
import '../../data/pet_group_repository.dart';
import '../../providers/pet_provider.dart';

/// 마이 > 개체 그룹.
///
/// 그룹은 이름만 있는 묶음이다 — 랙 번호든 브리딩 라인이든 판매용이든 쓰는 사람이 정한다.
/// 안 쓰는 사람에게는 이 화면 말고 어디에도 그룹이 보이지 않는다 (필터 칩·표시 모두 그룹이
/// 있는 개체가 있을 때만 뜬다).
///
/// 개체를 넣는 길은 둘이다: 여기서 그룹을 눌러 여러 마리를 한 번에 고르거나,
/// 개체 등록·수정 화면에서 한 마리씩. 한 개체는 한 그룹에만 들어간다.
class PetGroupScreen extends ConsumerWidget {
  const PetGroupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(petGroupListProvider);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('개체 그룹')),
      body: Column(
        children: [
          Expanded(
            child: groupsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) =>
                  const Center(child: Text('그룹을 불러오지 못했어요')),
              data: (groups) {
                if (groups.isEmpty) {
                  return const EmptyState(
                    icon: Icons.folder_outlined,
                    message: '아직 만든 그룹이 없어요',
                    subMessage: '랙 번호, 브리딩 라인처럼 원하는 이름으로 묶어 두면\n'
                        '개체를 고를 때 그룹으로 걸러 볼 수 있어요.',
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(petGroupListProvider),
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: groups.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: AppColors.line),
                    itemBuilder: (_, i) => _GroupRow(group: groups[i]),
                  ),
                );
              },
            ),
          ),
          Container(
            decoration: const BoxDecoration(
              color: AppColors.bg,
              border: Border(top: BorderSide(color: AppColors.line)),
            ),
            padding: EdgeInsets.fromLTRB(
                20, 12, 20, 12 + MediaQuery.of(context).padding.bottom),
            child: AppActionButton(
              '새 그룹 만들기',
              icon: Icons.add,
              onPressed: () => showPetGroupNameSheet(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupRow extends ConsumerWidget {
  final PetGroup group;
  const _GroupRow({required this.group});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      color: AppColors.bg,
      child: InkWell(
        onTap: () => showAppSheet<void>(
          context: context,
          builder: (_) => _GroupMembersSheet(group: group),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
          child: Row(
            children: [
              const Icon(Icons.folder_outlined,
                  size: 22, color: AppColors.brandIcon),
              const SizedBox(width: 12),
              Expanded(
                child: Text(group.name,
                    style: AppTextStyles.body
                        .copyWith(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis),
              ),
              Text('${group.petCount}마리',
                  style: AppTextStyles.caption
                      .copyWith(color: AppColors.ink3)),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert, color: AppColors.ink3),
                onSelected: (v) async {
                  if (v == 'rename') {
                    await showPetGroupNameSheet(context, editing: group);
                  } else if (v == 'delete') {
                    await _delete(context, ref);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('이름 바꾸기')),
                  PopupMenuItem(
                      value: 'delete',
                      child: Text('삭제',
                          style: TextStyle(color: AppColors.error))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await ConfirmModal.show(
      context,
      title: '\'${group.name}\' 그룹 삭제',
      message: group.petCount > 0
          ? '그룹만 지워져요. 들어 있던 ${group.petCount}마리는 그룹 없이 그대로 남아요.'
          : '그룹을 지울까요?',
      confirmLabel: '삭제',
      isDangerous: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(petGroupRepositoryProvider).delete(group.id);
      ref.invalidate(petGroupListProvider);
      await ref.read(petListProvider.notifier).refresh();
      if (context.mounted) {
        showToast(context, '그룹을 지웠어요', type: ToastType.success);
      }
    } catch (e) {
      if (context.mounted) {
        showToast(context, serverMessageOf(e) ?? '그룹을 지우지 못했어요',
            type: ToastType.error);
      }
    }
  }
}

/// 그룹 이름을 받아 만들거나(editing == null) 바꾼다. 만든·바꾼 그룹을 돌려준다.
///
/// 개체 등록·수정 화면의 '새 그룹 만들기'도 이걸 부른다 — 만든 그룹을 바로 골라 준다.
Future<PetGroup?> showPetGroupNameSheet(BuildContext context,
    {PetGroup? editing}) {
  return showAppSheet<PetGroup>(
    context: context,
    builder: (_) => _GroupNameSheet(editing: editing),
  );
}

class _GroupNameSheet extends ConsumerStatefulWidget {
  final PetGroup? editing;
  const _GroupNameSheet({this.editing});

  @override
  ConsumerState<_GroupNameSheet> createState() => _GroupNameSheetState();
}

class _GroupNameSheetState extends ConsumerState<_GroupNameSheet> {
  late final _ctrl = TextEditingController(text: widget.editing?.name ?? '');
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String get _value => _ctrl.text.trim();

  String? get _error =>
      _value.length > kPetGroupNameMax ? '$kPetGroupNameMax자까지 쓸 수 있어요' : null;

  bool get _canSave =>
      !_busy &&
      _value.isNotEmpty &&
      _error == null &&
      _value != widget.editing?.name;

  Future<void> _save() async {
    setState(() => _busy = true);
    final repo = ref.read(petGroupRepositoryProvider);
    try {
      final editing = widget.editing;
      final group = editing == null
          ? await repo.create(_value)
          : await repo.rename(editing.id, _value);
      ref.invalidate(petGroupListProvider);
      // 이름이 바뀌면 개체 목록에 찍힌 그룹 이름도 바뀌어야 한다
      if (editing != null) {
        await ref.read(petListProvider.notifier).refresh();
      }
      if (!mounted) return;
      Navigator.of(context).pop(group);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showToast(context, serverMessageOf(e) ?? '저장하지 못했어요',
          type: ToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return AppSheet(
      title: widget.editing == null ? '새 그룹' : '그룹 이름 바꾸기',
      primaryLabel: widget.editing == null ? '만들기' : '저장',
      onPrimary: _canSave ? _save : null,
      busy: _busy,
      child: SheetCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            PaleTextField(
              controller: _ctrl,
              placeholder: '예: 1번 랙, 브리딩, 분양 예정',
              onChanged: (_) => setState(() {}),
            ),
            if (error != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(error,
                  style:
                      AppTextStyles.caption.copyWith(color: AppColors.error)),
            ],
          ],
        ),
      ),
    );
  }
}

/// 그룹에 넣을 개체를 한 번에 고른다. 다른 그룹에 있던 개체를 고르면 이 그룹으로 옮겨진다
/// (1개체 1그룹).
class _GroupMembersSheet extends ConsumerStatefulWidget {
  final PetGroup group;
  const _GroupMembersSheet({required this.group});

  @override
  ConsumerState<_GroupMembersSheet> createState() => _GroupMembersSheetState();
}

class _GroupMembersSheetState extends ConsumerState<_GroupMembersSheet> {
  Set<int>? _picked; // 처음 그릴 때 지금 든 개체로 채운다
  bool _busy = false;

  Future<void> _save(List<Pet> pets) async {
    final picked = _picked!;
    final changes = <Pet>[
      for (final p in pets)
        if ((p.groupId == widget.group.id) != picked.contains(p.id)) p,
    ];
    if (changes.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _busy = true);
    final repo = ref.read(petGroupRepositoryProvider);
    try {
      for (final p in changes) {
        await repo.assign(p.id, picked.contains(p.id) ? widget.group.id : null);
      }
      ref.invalidate(petGroupListProvider);
      await ref.read(petListProvider.notifier).refresh();
      if (!mounted) return;
      Navigator.of(context).pop();
      showToast(context, '그룹을 저장했어요', type: ToastType.success);
    } catch (e) {
      // 중간에 실패해도 앞에서 바뀐 것은 저장돼 있다 — 목록을 다시 받아 실제 상태를 보여 준다
      ref.invalidate(petGroupListProvider);
      await ref.read(petListProvider.notifier).refresh();
      if (!mounted) return;
      setState(() => _busy = false);
      showToast(context, serverMessageOf(e) ?? '그룹을 저장하지 못했어요',
          type: ToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pets = ref.watch(petListProvider).valueOrNull ?? const <Pet>[];
    _picked ??= {
      for (final p in pets)
        if (p.groupId == widget.group.id) p.id,
    };
    final picked = _picked!;

    return AppSheet(
      title: widget.group.name,
      subtitle: '이 그룹에 넣을 개체를 골라 주세요',
      primaryLabel: '저장 (${picked.length}마리)',
      onPrimary: _busy ? null : () => _save(pets),
      busy: _busy,
      child: pets.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('등록한 개체가 없어요')),
            )
          : SheetCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final p in pets)
                    _MemberRow(
                      pet: p,
                      checked: picked.contains(p.id),
                      // 다른 그룹에 든 개체 — 고르면 이리로 옮겨진다
                      otherGroup: p.groupId != null &&
                              p.groupId != widget.group.id
                          ? p.groupName
                          : null,
                      onTap: () => setState(() {
                        if (!picked.remove(p.id)) picked.add(p.id);
                      }),
                    ),
                ],
              ),
            ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  final Pet pet;
  final bool checked;
  final String? otherGroup;
  final VoidCallback onTap;

  const _MemberRow({
    required this.pet,
    required this.checked,
    required this.otherGroup,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final moving = checked && otherGroup != null;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            PetAvatar(
              imageUrl: pet.profileImageUrl,
              size: 36,
              background: AppColors.petClay,
              iconColor: AppColors.ink3,
              subcategory: pet.speciesSubcategory,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(pet.name,
                      style: AppTextStyles.body
                          .copyWith(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                  Text(
                    otherGroup == null
                        ? pet.speciesName
                        : moving
                            ? '\'$otherGroup\'에서 옮겨요'
                            : '${pet.speciesName} · $otherGroup',
                    style: AppTextStyles.caption.copyWith(
                        color: moving ? AppColors.warning : AppColors.ink3),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(
              checked ? Icons.check_circle : Icons.radio_button_unchecked,
              color: checked ? AppColors.brandAction : AppColors.line,
            ),
          ],
        ),
      ),
    );
  }
}
