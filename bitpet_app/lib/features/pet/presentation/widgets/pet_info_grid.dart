import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/constants/feature_flags.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../data/models/pet_models.dart';
import '../../providers/pet_provider.dart';
import 'pedigree_parent_card.dart';
import 'pet_memo_block.dart';
import '../../../../core/theme/app_dimens.dart';

class PetInfoGrid extends ConsumerStatefulWidget {
  final Pet pet;
  final int petId;

  const PetInfoGrid({super.key, required this.pet, required this.petId});

  @override
  ConsumerState<PetInfoGrid> createState() => _PetInfoGridState();
}

class _PetInfoGridState extends ConsumerState<PetInfoGrid> {
  @override
  Widget build(BuildContext context) {
    final pet = widget.pet;
    final hatch = pet.hatchingDate;
    final precision = pet.hatchingDatePrecision;
    final approx = pet.hatchingDateApproximate;
    final adopt = pet.adoptionDate;

    // 부모 카드는 소유자 정보(@닉네임 / 정보 없음)까지 같이 그려야 해서 가계도를 따로 읽는다.
    // Pet 안의 fatherName/motherName 은 이름뿐이라 남의 개체인지 알 수 없다.
    final genealogy = ref.watch(genealogyProvider(widget.petId));
    final father = genealogy.valueOrNull?.father;
    final mother = genealogy.valueOrNull?.mother;
    final hasParents = father != null || mother != null;

    return Container(
      // 바로 위 통계 3칸과 같은 `cardRaised` — 한 줄 위는 떠 있고 이 카드만
      // 선으로만 그려져 있어서, 두 카드가 다른 재질처럼 보였다.
      decoration: AppDecor.cardRaised,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        children: [
          // 날짜 두 개를 **첫 줄**에 나란히. 이 카드에서 가장 자주 찾는 값이고,
          // 둘은 같은 종류(날짜)라 한 줄에 묶이는 게 자연스럽다.
          //
          // ⚠️ 여기 '나이' 칸이 있었다 — 바로 위 통계 카드에 이미 있는 값이라 뺐다.
          // 해칭일에서 계산되는 값이니 같은 줄에 두는 게 맞다고 봤던 건데, 같은
          // 화면에 두 번 나오는 쪽의 비용이 더 컸다. ⛔ 되살리지 말 것.
          Row(
            children: [
              _Cell(
                label: pet.terms.hatchDate,
                value: _fmtDate(hatch, precision),
                mono: true,
                chip: approx ? '부정확' : null,
              ),
              const SizedBox(width: AppSpacing.md),
              _Cell(label: '입양일', value: _fmtDate(adopt), mono: true),
            ],
          ),
          // 이별한 날 — 날짜 줄 바로 아래, 같은 반 칸 폭으로 (빈 짝을 채워 열을 맞춘다)
          if (pet.deceasedAt != null) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                _Cell(
                  label: '이별한 날 🌈',
                  value: _fmtDate(pet.deceasedAt),
                  mono: true,
                ),
                const SizedBox(width: AppSpacing.md),
                const Expanded(child: SizedBox()),
              ],
            ),
          ],
          // 모프는 날짜 줄 아래, 부모 위다 (2026-10-16 사용자 요청으로 부모를 모프 밑으로). 한때 맨 위였는데, 윗자리는 해칭일·입양일
          // 처럼 자주 확인하는 값에 양보하는 게 맞다 — 모프는 한 번 알면 다시 볼
          // 일이 드물고, 개체가 여러 개를 물고 있으면 높이가 들쭉날쭉해 그 아래
          // 줄들이 개체마다 다른 자리에서 시작한다.
          //
          // **한 줄 전체**를 쓰는 건 그대로 유지한다. 2열 그리드의 반쪽에 두면 폭이
          // 모자라 모프 이름 하나가 단어 중간에서 잘려 다음 줄로 넘어간다
          // ('슈퍼 마카로니' → '슈퍼 마카로' / '니'). 칩이면 이름 단위로만 접힌다.
          //
          // 그룹 — 넣어 둔 그룹이 있을 때만 (부모와 같은 방식). 모프 줄 **오른쪽 반 칸**
          // (입양일 열과 같은 자리)에 둔다 — 줄을 따로 두면 반 칸짜리 값 하나 때문에 카드가
          // 한 줄 길어졌다 (2026-12-06 사용자 요청). 이때 모프는 왼쪽 반 칸에서 이름 단위로
          // 아래로 접힌다. 그룹이 없으면 모프가 위 설명대로 한 줄 전체를 쓴다.
          // 그룹은 사람마다 따로라 공유받은 개체면 **내가** 넣은 그룹이다.
          // 바꾸는 곳은 개체 수정 폼·마이 > 개체 그룹.
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MorphRow(
                names: pet.morphs.isNotEmpty
                    ? pet.morphs.map((m) => m.nameKo).toList()
                    : (pet.morphName != null ? [pet.morphName!] : const []),
              ),
              if (pet.groupName != null) ...[
                const SizedBox(width: AppSpacing.md),
                _Cell(label: '그룹', value: pet.groupName!),
              ],
            ],
          ),

          // 부모 — 등록된 부모가 있을 때만 영역을 그린다. 등록·수정은 전부
          // **개체 수정 폼의 '부모 개체' 단계** 하나로 모았다 (예전엔 여기 '수정' 아이콘과
          // 상단 더보기 '부모 등록'이 따로 있어 같은 일을 하는 입구가 셋이었다).
          // 가계도 로딩 중에도 숨긴다: '없음'을 잠깐 띄웠다 사라지는 것보다 늦게 나타나는 게 덜 거슬린다.
          if (hasParents) ...[
            const SizedBox(height: AppSpacing.md),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('부모', style: AppTextStyles.paleGridLabel),
                const SizedBox(height: AppSpacing.xs),
                // 부·모는 **한 줄에 반씩**. 카드 하나가 썸네일 44 + 이름 한 줄뿐이라
                // 전체 폭을 주면 오른쪽 절반이 통째로 빈다. 한쪽만 등록돼 있어도
                // 빈 칸으로 짝을 채워 카드 폭을 고정한다 — 부모를 추가했을 때
                // 남아 있던 카드가 절반으로 줄어드는 게 더 어색하다.
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: father != null
                            ? PedigreeParentCard(card: father)
                            : const SizedBox(),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: mother != null
                            ? PedigreeParentCard(card: mother)
                            : const SizedBox(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],

          // 개체 메모 — 부모 밑, 카드 맨 아래 (2026-12-16). 비었으면 안 그린다
          PetMemoBlock(memo: pet.description),

          // 야생생물법 신고 — **지금은 화면에서 가려 둔다**
          // (`kShowLegalReportFields`). 앱이 신고를 거들 수 있는 게 없어서
          // 체크박스만 남아 있으면 실제보다 엄격한 의무로 읽힌다.
          //
          // 되살릴 때를 위해 접힌 줄 자체는 그대로 남겨 둔다. ⛔ 목록 카드나
          // 히어로에 배지로 올리지 말 것 — 1년에 한 번 들춰 보는 값이다.
          if (kShowLegalReportFields) ...[
            const SizedBox(height: AppSpacing.md),
            const Divider(height: 1, color: AppColors.bgAlt),
            _ReportSection(
              keepingReported: pet.keepingReportYn == 'Y',
              citesReported: pet.citesReportYn == 'Y',
            ),
          ],
        ],
      ),
    );
  }

  String _fmtDate(DateTime? d, [String precision = 'DAY']) {
    if (d == null) return '-';
    return precision == 'MONTH'
        ? '${d.year}.${d.month.toString().padLeft(2, '0')}'
        : '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';
  }
}

/// 모프 한 줄. 여러 개여도 **이름 단위로만** 접힌다.
///
/// 칩은 표시 전용이라 테두리를 주지 않는다 — 이 화면에서 테두리 있는 둥근 박스는
/// 부모 카드처럼 누르면 어디론가 가는 것들이고, 모프는 아무 데도 가지 않는다.
class _MorphRow extends StatelessWidget {
  final List<String> names;
  const _MorphRow({required this.names});

  /// 부모 Row 안에서 남은 폭을 다 쓴다 (그룹이 있으면 반 칸).
  @override
  Widget build(BuildContext context) {
    return Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('모프', style: AppTextStyles.paleGridLabel),
              const SizedBox(height: AppSpacing.sm),
              if (names.isEmpty)
                Text('-', style: AppTextStyles.paleGridValue)
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: names
                      .map((n) => Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                                vertical: AppSpacing.xs),
                            // ℹ️ 모프는 이 개체의 **성질**이라 선택색
                            // (brandTint)을 쓰지 않는다 — 고른 것도, 누르는
                            // 것도 아니다. 회색 틴트에 진한 글씨로 둔다.
                            decoration: const BoxDecoration(
                              color: AppColors.bgAlt,
                              borderRadius: AppRadius.brPill,
                            ),
                            child: Text(
                              n,
                              style: AppTextStyles.caption.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.ink),
                            ),
                          ))
                      .toList(),
                ),
            ],
          ),
    );
  }
}

class _Cell extends StatelessWidget {
  final String label;
  final String value;
  final bool mono;
  final String? chip;

  const _Cell({required this.label, required this.value, this.mono = false, this.chip});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTextStyles.paleGridLabel),
          const SizedBox(height: AppSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  value,
                  style: mono
                      ? AppTextStyles.mono(13, FontWeight.w600)
                      : AppTextStyles.paleGridValue,
                ),
              ),
              if (chip != null) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm, vertical: 2),
                  decoration: BoxDecoration(
                    borderRadius: AppRadius.brPill,
                    color: AppColors.petPeach,
                    border: Border.all(
                        color: AppColors.petPeachInk.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    chip!,
                    style: AppTextStyles.label.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0,
                        color: AppColors.petPeachInk),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// 야생생물법 신고 여부 — 접힌 줄.
///
/// 닫혀 있을 때는 **상태를 내보이지 않는다**. '미신고'라고 적어 두면 신고 대상이
/// 아닌 종(대부분)에서도 빨간 글씨처럼 읽혀 매번 거슬린다. 종별 대상 판정이
/// 들어오기 전까지는 '안 함'과 '해당 없음'을 구별할 근거도 없다.
class _ReportSection extends StatefulWidget {
  final bool keepingReported;
  final bool citesReported;

  const _ReportSection({
    required this.keepingReported,
    required this.citesReported,
  });

  @override
  State<_ReportSection> createState() => _ReportSectionState();
}

class _ReportSectionState extends State<_ReportSection> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Row(
              children: [
                Text('법정 신고', style: AppTextStyles.paleGridLabel),
                const Spacer(),
                Icon(_open ? Icons.expand_less : Icons.expand_more,
                    size: 18, color: AppColors.paleInk3),
              ],
            ),
          ),
        ),
        if (_open) ...[
          _ReportLine(
            label: '보관신고',
            sub: '지정관리 야생동물 · 관할 지자체',
            done: widget.keepingReported,
          ),
          const SizedBox(height: AppSpacing.md),
          _ReportLine(
            label: 'CITES 양도·양수',
            sub: '국제적 멸종위기종 · 관할 유역환경청',
            done: widget.citesReported,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            '신고 여부는 직접 체크한 값이에요. 개체 수정에서 바꿀 수 있어요.',
            style: AppTextStyles.label,
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
      ],
    );
  }
}

class _ReportLine extends StatelessWidget {
  final String label;
  final String sub;
  final bool done;

  const _ReportLine({required this.label, required this.sub, required this.done});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTextStyles.paleGridValue),
              const SizedBox(height: 2),
              Text(sub, style: AppTextStyles.label),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Container(
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md, vertical: AppSpacing.xs),
          decoration: BoxDecoration(
            borderRadius: AppRadius.brPill,
            color: done ? AppColors.brandTintSoft : AppColors.bgAlt,
            border: done ? Border.all(color: AppColors.brandTint) : null,
          ),
          child: Text(
            done ? '신고 완료' : '기록 없음',
            style: AppTextStyles.label.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0,
                color: done ? AppColors.brandAction : AppColors.paleInk3),
          ),
        ),
      ],
    );
  }
}
