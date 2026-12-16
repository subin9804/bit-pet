import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../data/models/pet_models.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_dimens.dart';
import '../../../../core/widgets/app_network_image.dart';
import '../../../../core/widgets/app_sheet.dart';
import '../../../../core/widgets/sex_icon.dart';

/// 가계도 부모 카드 — 좌측 썸네일 + 우측 2줄.
///
/// 부모는 **소유자와 무관하게** 걸 수 있고 승인·차단 절차가 없다. 대신 남의 개체라는 사실을
/// 소유자 줄로 드러내서 사칭을 억제한다 — 그래서 이 카드의 1줄은 장식이 아니라 정책의 일부다.
///
/// 탭 타겟: **카드 전체 → 개체 상세** 또는 최소 정보 시트 (2026-11-09 — 이름 글자만 눌리던 게 불편했다).
/// 소유자 줄(@닉네임)만 예외로 프로필로 간다 — 안쪽 GestureDetector 가 제스처 경쟁에서 이긴다.
///
/// [isMe]인 개체는 소유자 줄을 **아예 그리지 않는다**. 대부분이 본인 개체라 매번 내 닉네임이
/// 붙으면 노이즈일 뿐이고, 반대로 "유저명이 보인다 = 남의 개체"라는 신호가 사라진다.
class PedigreeParentCard extends StatelessWidget {
  final PetCard card;

  /// 부모 자리면 true — 성별 아이콘을 관계(FATHER/MOTHER)로 그린다.
  /// 자식 카드의 relationType 은 **가운데 개체의** 역할이라 그 개체 자신의 성별로 그려야 한다.
  final bool asParent;

  const PedigreeParentCard({
    super.key,
    required this.card,
    this.asParent = true,
  });

  Color get _identityColor {
    // 개체 지정색은 걷어냈다 — 저장된 hex 를 그대로 칠하던 자리다.
    // 자세한 이유는 core/theme/pale_palette.dart 주석 참고.
    return AppColors.bg2;
  }

  void _openPet(BuildContext context) {
    if (card.isKeeper) {
      // 내가 사육하는 개체(소유자 또는 공유받은 KEEPER) — 기록까지 있는 전체 상세
      context.push('/pets/${card.petId}');
    } else if (card.canOpenDetail) {
      // 남의 공개 개체 — 사육 기록이 빠진 공개 화면
      context.push('/pets/${card.petId}/public');
    } else {
      // 비공개 개체. 서버가 상세를 내주지 않으므로 이 카드에 담긴 것만 보여준다
      showPetCardSheet(context, card);
    }
  }

  @override
  Widget build(BuildContext context) {
    final owner = card.owner;
    final showOwnerLine = !owner.isMe;

    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.brLg,
        side: const BorderSide(color: AppColors.paleLine),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openPet(context),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _Thumbnail(
                url: card.profileImageUrl,
                color: _identityColor,
                subcategory: card.speciesSubcategory,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showOwnerLine) ...[
                      _OwnerLine(owner: owner),
                      const SizedBox(height: 4),
                    ],
                    // 2줄 — 개체명. 탭은 카드 전체(InkWell)가 받는다
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SexIcon(
                            asParent
                                ? (card.isFather ? PetSex.male : PetSex.female)
                                : petSexFrom(card.gender),
                            size: 13,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              card.name,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (card.isDeceased) ...[
                            const SizedBox(width: 4),
                            const Text('🕊', style: TextStyle(fontSize: 12)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 1줄 — 소유자. isMe면 이 위젯 자체가 만들어지지 않는다.
class _OwnerLine extends StatelessWidget {
  final PetOwner owner;
  const _OwnerLine({required this.owner});

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 12, color: AppColors.textSecondary);

    // 탈퇴 익명화 — 갈 곳이 없으니 탭 불가. 개체명은 2줄에 그대로 남는다
    if (owner.isOrphaned) {
      return const Text(
        '정보 없음',
        style: TextStyle(
          fontSize: 12,
          color: AppColors.textSecondary,
          fontStyle: FontStyle.italic,
        ),
      );
    }

    // 닉네임 비공개 — 주인은 있지만 서버가 userId를 내리지 않는다(프로필 이동 불가).
    // '정보 없음'(주인 없음)과는 다른 상태라 표시도 구분한다.
    if (owner.userId == null) {
      return Text(
        owner.nickname ?? '비공개',
        style: style,
        overflow: TextOverflow.ellipsis,
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => context.push('/users/${owner.userId}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          '@${owner.nickname ?? ''}',
          style: style,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  final String? url;
  final Color color;

  /// 사진이 없을 때 그 종의 실루엣을 그리기 위한 것. 없으면 도마뱀으로 떨어진다.
  final String? subcategory;
  const _Thumbnail({required this.url, required this.color, this.subcategory});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        borderRadius: AppRadius.brMd,
        color: color,
        border: Border.all(color: AppColors.paleLine),
      ),
      clipBehavior: Clip.hardEdge,
      child: url != null
          ? AppNetworkImage(
              url,
              fit: BoxFit.cover,
              memWidth: 150,
              placeholder: _ThumbFallback(subcategory),
            )
          : _ThumbFallback(subcategory),
    );
  }
}

class _ThumbFallback extends StatelessWidget {
  final String? subcategory;
  const _ThumbFallback(this.subcategory);

  @override
  Widget build(BuildContext context) => Center(
    child: AppIcon(
      AppIcons.species(subcategory),
      size: 20,
      color: AppColors.paleInk2,
    ),
  );
}

/// 비공개 개체용 최소 정보 시트 — 개체명·종·모프·성별·해칭일이 전부다.
///
/// 상세로 못 들어가는 개체라 여기서 보여주는 것 이상은 서버도 내려주지 않는다
/// (사육 기록·메모·체중은 애초에 [PetCard]에 없다).
Future<void> showPetCardSheet(BuildContext context, PetCard card) {
  return showAppSheet<void>(
    context: context,
    builder: (_) => _PetCardSheet(card: card),
  );
}

class _PetCardSheet extends StatelessWidget {
  final PetCard card;
  const _PetCardSheet({required this.card});

  String get _genderLabel => switch (card.gender) {
    'MALE' => '수컷',
    'FEMALE' => '암컷',
    _ => '미구분',
  };

  String get _hatchLabel {
    final d = card.hatchingDate;
    if (d == null) return '-';
    final base = card.hatchingDatePrecision == 'MONTH'
        ? '${d.year}.${d.month.toString().padLeft(2, '0')}'
        : '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';
    return card.hatchingDateApproximate ? '$base (부정확)' : base;
  }

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: card.name,
      // 'PRIVATE' 라벨이 제목 위에 있었다. 왜 짧은지는 맨 아래 한 줄이
      // 이미 말해주므로 보조 줄은 비워 둔다.
      child: Column(
        children: [
          _SheetRow(
            label: '종',
            value: card.speciesName.isEmpty ? '-' : card.speciesName,
          ),
          _SheetRow(
            label: '모프',
            // 모프는 한글 이름으로 (2026-12-16 사용자 요청 — morphLabel 은 영문 우선이다)
            value: card.morphs.isEmpty
                ? '-'
                : card.morphs.map((m) => m.nameKo).join(' · '),
          ),
          _SheetRow(label: '성별', value: _genderLabel),
          _SheetRow(label: card.terms.hatchDate, value: _hatchLabel),
          const SizedBox(height: 16),
          const Text(
            '비공개 개체라 여기까지만 볼 수 있어요',
            style: TextStyle(fontSize: 12, color: AppColors.paleInk3),
          ),
        ],
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  final String label;
  final String value;
  const _SheetRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 58,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.paleInk3,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
