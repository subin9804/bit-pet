// 공통 확인 모달 — 센터 다이얼로그.
// 루틴 일괄 완료 모달(bulk_confirm_sheet)과 같은 문법: 헤더 밴드(아이콘 + 모노 라벨 + 제목),
// 본문, 상단 구분선이 있는 푸터(보조 취소 버튼 + 꽉 찬 확인 버튼).
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../theme/app_dimens.dart';

class ConfirmModal extends StatefulWidget {
  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool isDangerous;
  // 입력하지 않으면 일반 확인 모달, 값을 주면 그 문자열을 정확히 입력해야만 확인 가능
  final String? requireTextConfirmation;

  const ConfirmModal({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = '확인',
    this.cancelLabel = '취소',
    this.isDangerous = false,
    this.requireTextConfirmation,
  });

  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = '확인',
    String cancelLabel = '취소',
    bool isDangerous = false,
    String? requireTextConfirmation,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierColor: AppColors.scrim,
      builder: (_) => ConfirmModal(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        isDangerous: isDangerous,
        requireTextConfirmation: requireTextConfirmation,
      ),
    );
    return result ?? false;
  }

  /// 세 갈래 — 확인 `true`, 취소 버튼 `false`, **바깥을 눌러 닫으면 `null`**(아무것도 안 함).
  /// 닫기 전 'n마리 저장할까요?' 처럼 취소 버튼도 동작(저장 안 하고 닫기)인 경우에 쓴다.
  static Future<bool?> showChoice(
    BuildContext context, {
    required String title,
    required String message,
    required String confirmLabel,
    required String cancelLabel,
  }) =>
      showDialog<bool>(
        context: context,
        barrierColor: AppColors.scrim,
        builder: (_) => ConfirmModal(
          title: title,
          message: message,
          confirmLabel: confirmLabel,
          cancelLabel: cancelLabel,
        ),
      );

  @override
  State<ConfirmModal> createState() => _ConfirmModalState();
}

class _ConfirmModalState extends State<ConfirmModal> {
  final _controller = TextEditingController();
  bool _matched = false;

  bool get _requiresText => widget.requireTextConfirmation != null;
  bool get _canConfirm => !_requiresText || _matched;

  // 위험 동작은 연한 코랄 밴드 + 붉은 확인 버튼, 일반은 연한 브랜드 밴드 + 브랜드 버튼.
  // 예전엔 일반 쪽이 회색 밴드 + 먹색 버튼(`AppColors.primary` 는 구 별칭이라 실제로
  // `ink` 다)이었다 — 앱 안에서 눌리는 것은 전부 브랜드 초록이라 여기만 톤이 달랐다.
  Color get _bandColor =>
      widget.isDangerous ? AppColors.petCoral : AppColors.brandTintSoft;
  Color get _bandInk =>
      widget.isDangerous ? AppColors.petCoralInk : AppColors.brandTintInk;
  Color get _confirmColor =>
      widget.isDangerous ? AppColors.error : AppColors.brandAction;
  // 위험 동작 중에서도 '삭제'만 휴지통 — 탈퇴·그만두기 같은 동작에 휴지통이 뜨면 어색하다
  bool get _isDelete =>
      widget.isDangerous && widget.confirmLabel.contains('삭제');
  IconData get _icon => _isDelete
      ? Icons.delete_outline
      : widget.isDangerous
          ? Icons.warning_amber_rounded
          : Icons.help_outline;
  String get _bandLabel =>
      _isDelete ? 'DELETE' : widget.isDangerous ? 'CAUTION' : 'CONFIRM';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    final matched = v == widget.requireTextConfirmation;
    if (matched != _matched) setState(() => _matched = matched);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.bg,
      // elevation 을 여기서 지정하지 않는다 — dialogTheme 의 8 을 그대로 받는다.
      // 예전엔 0 이라, 다이얼로그가 내용 위에 떠 있는 게 아니라 화면에 박힌 것처럼 보였다.
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.brLg),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── 헤더 밴드 ──
            Container(
              color: _bandColor,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              child: Row(
                children: [
                  // 아이콘 판. 예전엔 흰색 62% 였는데, 밴드가 연회색(`paleBgAlt`)일
                  // 때 흰 사각형이 바탕과 거의 같은 밝기라 **씻긴 자국처럼** 보였다.
                  // 밴드 잉크를 옅게 깔면 어느 밴드색 위에서도 같은 관계가 유지된다.
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      borderRadius: AppRadius.brMd,
                      color: _bandInk.withValues(alpha: 0.12),
                    ),
                    child: Icon(_icon, size: AppIconSize.md, color: _bandInk),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _bandLabel,
                          style: AppTextStyles.mono(10, FontWeight.w700,
                              color: _bandInk),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                            letterSpacing: -0.5,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // ── 본문 ──
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.message,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.55,
                        fontWeight: FontWeight.w500,
                        color: AppColors.ink,
                      ),
                    ),
                    if (_requiresText) ...[
                      const SizedBox(height: 20),
                      Text.rich(
                        TextSpan(
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.ink2),
                          children: [
                            const TextSpan(text: '확인하려면 '),
                            TextSpan(
                              text: widget.requireTextConfirmation,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink),
                            ),
                            const TextSpan(text: '을(를) 입력하세요'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _controller,
                        autofocus: true,
                        onChanged: _onChanged,
                        style: const TextStyle(
                            fontSize: 14, color: AppColors.ink),
                        decoration: const InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: AppColors.bgAlt,
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 12),
                          border: OutlineInputBorder(
                              borderRadius: AppRadius.brMd,
                              borderSide:
                                  BorderSide(color: AppColors.line)),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: AppRadius.brMd,
                              borderSide:
                                  BorderSide(color: AppColors.line)),
                          focusedBorder: OutlineInputBorder(
                              borderRadius: AppRadius.brMd,
                              borderSide: BorderSide(
                                  color: AppColors.brandAction, width: 1.5)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // ── 푸터 ──
            Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.line)),
              ),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context, false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 16),
                      decoration: BoxDecoration(
                        borderRadius: AppRadius.brMd,
                        color: AppColors.bgAlt,
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Text(
                        widget.cancelLabel,
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink2),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GestureDetector(
                      onTap: _canConfirm
                          ? () => Navigator.pop(context, true)
                          : null,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        alignment: Alignment.center,
                        // 취소 버튼은 이미 brMd 였는데 확인 버튼만 각져 있었다.
                        // 나란히 선 같은 역할의 둘이 모양이 다르면 한쪽이 깨진 것처럼 보인다.
                        decoration: BoxDecoration(
                          borderRadius: AppRadius.brMd,
                          color:
                              _canConfirm ? _confirmColor : AppColors.toggleOff,
                        ),
                        child: Text(
                          widget.confirmLabel,
                          style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
