import 'package:flutter/material.dart';
import '../../features/pet/data/models/pet_models.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimens.dart';
import '../theme/app_text_styles.dart';
import 'app_chip.dart';
import 'app_sheet.dart';

/// 개체 목록 위에 얹는 **종 필터 칩 바** (+ 그룹 칩).
///
/// 칩은 넘겨받은 개체 목록에서 만든다 — 내가 **실제로 가진 종만** 뜨고,
/// 누르면 반드시 결과가 있다.
///
/// ⚠️ 전에는 화면마다 `('gecko','게코')`, `('snake','뱀')`, `('lizard','도마뱀')`
/// 셋을 하드코딩하고 `speciesName.contains('게코')` 로 걸렀다. 문제가 셋이었다:
///  1. 햄스터·크레스티드게코만 키우는 사람에게도 칩 넷이 떠 있고 둘은 빈 목록이었다.
///  2. 종 추가는 서버 코드표에서 일어나는데 앱이 이름 조각으로 알아맞히고 있었다
///     ('볼파이톤' 은 뱀 칩에 걸리지만 '사바나모니터' 는 어디에도 안 걸린다).
///  3. 같은 분류를 루틴 Step2 와 FAB 가 **서로 다른 키워드 목록**으로 판정했다.
/// 지금은 `speciesId` 하나로 판정한다 ('내 개체' 탭과 같은 방식).
///
/// ## 그룹 칩 (2026-12-06)
/// [onGroupChanged] 를 주면 맨 앞에 `그룹 ▾` 칩이 붙는다. 그룹이 있는 개체가 하나도 없으면
/// 칩 자체가 없다 — 그룹을 안 쓰는 사람의 화면은 전과 똑같다. 그룹은 종 칩을 한 줄 더
/// 늘리지 않으려고 시트로 고른다. 그룹과 종은 **둘 다** 맞는 개체만 남긴다(AND).
/// 그룹을 고르면 종 칩은 그 그룹 안의 종만 보여 준다. 거르기는 [filterPetsByGroup].
class SpeciesFilterChips extends StatelessWidget {
  /// 칩을 뽑아낼 개체 목록 (등장 순서 유지, 중복 제거).
  final List<Pet> pets;

  /// 고른 종의 `speciesId`. null = 전체.
  final int? selectedSpeciesId;
  final ValueChanged<int?> onChanged;

  /// 고른 그룹 id. null = 전체.
  final int? selectedGroupId;

  /// null 이면 그룹 칩을 그리지 않는다.
  final ValueChanged<int?>? onGroupChanged;

  /// 칩에 마리 수를 같이 적는다.
  final bool showCount;

  const SpeciesFilterChips({
    super.key,
    required this.pets,
    required this.selectedSpeciesId,
    required this.onChanged,
    this.selectedGroupId,
    this.onGroupChanged,
    this.showCount = true,
  });

  @override
  Widget build(BuildContext context) {
    final groups = onGroupChanged == null ? const <PetGroupOption>[] : groupOptionsOf(pets);
    final groupId =
        groups.any((g) => g.id == selectedGroupId) ? selectedGroupId : null;
    final scoped = filterPetsByGroup(pets, groupId);

    final species = <int, String>{};
    for (final p in scoped) {
      species.putIfAbsent(p.speciesId, () => p.speciesName);
    }

    // 종이 하나뿐이면 칩 바는 '전체' + 그 종 하나가 되어 고를 것이 없다.
    final showSpecies = species.length >= 2;
    if (!showSpecies && groups.isEmpty) return const SizedBox.shrink();

    final selectedGroup = groups.where((g) => g.id == groupId).firstOrNull;

    return SizedBox(
      height: AppChip.barHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          if (groups.isNotEmpty) ...[
            AppChip(
              label: selectedGroup?.name ?? '그룹',
              selected: selectedGroup != null,
              trailingIcon: Icons.arrow_drop_down,
              onTap: () => _pickGroup(context, groups, groupId),
            ),
            if (showSpecies)
              // 그룹 칩과 종 칩은 고르는 대상이 다르다 — 칸을 한 번 끊어 준다
              Container(
                width: 1,
                margin: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm, vertical: 14),
                color: AppColors.line,
              )
            else
              const SizedBox(width: AppSpacing.sm),
          ],
          if (showSpecies) ...[
            AppChip(
              label: '전체',
              count: showCount ? scoped.length : null,
              selected: selectedSpeciesId == null,
              onTap: () => onChanged(null),
            ),
            const SizedBox(width: AppSpacing.sm),
            ...species.entries.map(
              (e) => Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: AppChip(
                  label: e.value,
                  count: showCount
                      ? scoped.where((p) => p.speciesId == e.key).length
                      : null,
                  selected: selectedSpeciesId == e.key,
                  onTap: () => onChanged(e.key),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _pickGroup(
      BuildContext context, List<PetGroupOption> groups, int? current) async {
    final picked = await showAppSheet<_GroupPick>(
      context: context,
      builder: (_) => _GroupPickSheet(
          groups: groups, current: current, total: pets.length),
    );
    if (picked == null || picked.id == current) return;
    onGroupChanged!(picked.id);
    // 고른 종이 새 그룹에 없으면 종 필터를 풀어 준다 — 아니면 빈 목록이 뜬다
    if (selectedSpeciesId != null &&
        !filterPetsByGroup(pets, picked.id)
            .any((p) => p.speciesId == selectedSpeciesId)) {
      onChanged(null);
    }
  }
}

/// 필터 칩에 띄울 그룹 하나 — 개체 목록에서 뽑는다 (그룹 목록 API 를 따로 안 부른다).
class PetGroupOption {
  final int id;
  final String name;
  final int count;
  const PetGroupOption(this.id, this.name, this.count);
}

/// 개체 목록에 실제로 쓰인 그룹 (처음 나온 순서). 개체가 없는 그룹은 고를 일이 없어 뺀다.
List<PetGroupOption> groupOptionsOf(List<Pet> pets) {
  final names = <int, String>{};
  final counts = <int, int>{};
  for (final p in pets) {
    final id = p.groupId;
    if (id == null) continue;
    names.putIfAbsent(id, () => p.groupName ?? '');
    counts[id] = (counts[id] ?? 0) + 1;
  }
  return [
    for (final e in names.entries) PetGroupOption(e.key, e.value, counts[e.key]!),
  ];
}

/// 그룹으로 거른다. [groupId] null = 전체.
List<Pet> filterPetsByGroup(List<Pet> pets, int? groupId) => groupId == null
    ? pets
    : pets.where((p) => p.groupId == groupId).toList();

/// 시트 결과 — '전체'(id null)와 '안 고르고 닫음'(null 반환)을 구분하려고 감싼다.
class _GroupPick {
  final int? id;
  const _GroupPick(this.id);
}

class _GroupPickSheet extends StatelessWidget {
  final List<PetGroupOption> groups;
  final int? current;
  final int total;

  const _GroupPickSheet(
      {required this.groups, required this.current, required this.total});

  @override
  Widget build(BuildContext context) {
    Widget row(String label, int count, int? id) {
      final selected = current == id;
      return InkWell(
        onTap: () => Navigator.of(context).pop(_GroupPick(id)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? AppColors.brandTintInk : AppColors.ink,
                    )),
              ),
              Text('$count',
                  style: AppTextStyles.mono(13, FontWeight.w600,
                      color: AppColors.ink3)),
              const SizedBox(width: 12),
              Icon(Icons.check,
                  size: 20,
                  color: selected ? AppColors.brandAction : Colors.transparent),
            ],
          ),
        ),
      );
    }

    return AppSheet(
      title: '그룹으로 보기',
      child: SheetCard(
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row('전체', total, null),
            for (final g in groups) ...[
              const Divider(height: 1, color: AppColors.line),
              row(g.name, g.count, g.id),
            ],
          ],
        ),
      ),
    );
  }
}
