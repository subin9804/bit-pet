import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimens.dart';
import '../../../../core/theme/app_text_styles.dart';

/// 개체 메모 — 정보 카드 맨 아래 한 칸 (2026-12-16).
///
/// 개체 폼 5단계에서 적는 메모(`pet_mst.description`)가 어디에도 안 보여 적는 의미가 없었다.
/// 내 개체 정보 카드 · 남의 공개 개체 · 이름표 화면이 같이 쓴다. 남에게는 **공개 개체일 때만**
/// 서버가 값을 내려준다. 비었으면 칸 자체를 그리지 않는다(부모·그룹과 같은 원칙).
/// 적은 줄바꿈은 그대로 보인다.
class PetMemoBlock extends StatelessWidget {
  final String? memo;
  const PetMemoBlock({super.key, required this.memo});

  static bool hasMemo(String? memo) => memo != null && memo.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    if (!hasMemo(memo)) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.md),
        const Divider(height: 1, color: AppColors.bgAlt),
        const SizedBox(height: AppSpacing.md),
        Text('메모', style: AppTextStyles.paleGridLabel),
        const SizedBox(height: AppSpacing.xs),
        SizedBox(
          width: double.infinity,
          child: Text(
            memo!.trim(),
            style: AppTextStyles.body.copyWith(color: AppColors.ink, height: 1.5),
          ),
        ),
      ],
    );
  }
}
