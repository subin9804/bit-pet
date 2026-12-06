import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_dimens.dart';
import '../../../../core/theme/app_text_styles.dart';

/// 개체가 든 그룹 이름표 (작은 알약). 그룹 없는 개체에는 **아예 그리지 않는다** —
/// 호출부가 `if (pet.groupName != null)` 로 감싼다 (부모 표시와 같은 방식).
class PetGroupTag extends StatelessWidget {
  final String name;
  final double scale;

  /// 사진 위에 얹을 때 — 반투명 흰 바탕. 아니면 틴트 바탕.
  final bool onPhoto;

  const PetGroupTag(this.name,
      {super.key, this.scale = 1, this.onPhoto = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding:
          EdgeInsets.symmetric(horizontal: 6 * scale, vertical: 2 * scale),
      decoration: BoxDecoration(
        color: onPhoto
            ? AppColors.surface.withValues(alpha: 0.88)
            : AppColors.brandTintSoft,
        borderRadius: AppRadius.brPill,
        border: onPhoto ? null : Border.all(color: AppColors.brand200),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.folder_outlined,
              size: 11 * scale, color: AppColors.brandTintInk),
          SizedBox(width: 3 * scale),
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11 * scale,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: AppColors.brandTintInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
