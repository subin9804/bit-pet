import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/api/api_response.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/upload/image_crop_screen.dart';
import '../../../core/upload/image_source_sheet.dart';
import '../../../core/widgets/app_memo_field.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/confirm_modal.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/toast_message.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../../core/widgets/step_shell.dart';
import '../../auth/data/models/auth_models.dart';
import '../../auth/providers/auth_provider.dart';
import '../../pet/share/providers/share_provider.dart';
import 'widgets/menu_group.dart';
import '../../../core/theme/app_icons.dart';

class MyScreen extends ConsumerWidget {
  const MyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(authStateProvider);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      // 헤더는 바디와 같은 캔버스 — 테마 기본(흰색)을 두면 헤더만 띠처럼 떠 보인다.
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        titleSpacing: AppSpacing.xl,
        title: const Text('마이'),
      ),
      body: userAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        // ⛔ 여기서 authStateProvider 를 invalidate 하는 '다시 시도'를 달지 말 것 —
        // 세션 초기화·푸시 등록이 다시 돌고 라우터 리다이렉트가 흔들린다.
        error: (_, _) => const EmptyState(
          icon: Icons.cloud_off_outlined,
          tone: EmptyTone.neutral,
          message: '프로필을 불러오지 못했어요',
          subMessage: '잠시 후 다시 열어 주세요.',
        ),
        data: (user) => ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            // 프로필은 **진한 브랜드 면**에 올린다. 연녹(brandTintSoft)일 때는
            // 캔버스(F4F6F5)와 거의 같은 명도라 카드가 있는 줄도 몰랐다(2026-10-19).
            // 글씨는 흰색 — brandAction 위 흰 글씨 5.39:1 이라 통과한다.
            Container(
              margin: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.xxl,
              ),
              padding: const EdgeInsets.all(AppSpacing.xl),
              decoration: const BoxDecoration(
                color: AppColors.brandAction,
                borderRadius: AppRadius.brLg,
                boxShadow: AppShadows.elev1,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _ProfileAvatar(
                        imageUrl: user?.profileImageUrl,
                        colorKey: user?.profileColor,
                      ),
                      const SizedBox(width: AppSpacing.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 닉네임을 누르면 바꾼다 (2026-11-23). 연필은 눌린다는 표시
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: user == null
                                  ? null
                                  : () => showAppSheet<void>(
                                      context: context,
                                      builder: (_) =>
                                          _NicknameSheet(current: user.name),
                                    ),
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      user?.name ?? '사용자',
                                      style: AppTextStyles.h3.copyWith(
                                        color: Colors.white,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (user != null) ...[
                                    const SizedBox(width: AppSpacing.xs),
                                    const Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                      color: AppColors.brand100,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              user?.displayEmail ?? '',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.brand100,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            // 알약이다. 각진 회색 띠였을 때는 '라벨'이 아니라
                            // 눌리는 버튼처럼 보였다.
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.md,
                                vertical: AppSpacing.xs,
                              ),
                              decoration: const BoxDecoration(
                                color: AppColors.brandTint,
                                borderRadius: AppRadius.brPill,
                              ),
                              child: Text(
                                user?.userType == 'BREEDER' ? '브리더' : '일반',
                                style: AppTextStyles.label.copyWith(
                                  color: AppColors.brandTintInk,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  // 자기소개 — 이름표 웹 페이지의 사육자 프로필에 그대로 나간다 (2026-12-07)
                  if (user != null) _BioLine(bio: user.bio),
                ],
              ),
            ),

            // ── 메뉴를 두 덩어리로 나눈 이유 ───────────────────────
            //
            // 전에는 공유 관리부터 앱 정보까지 **여덟 줄이 한 줄기로 흘렀다.**
            // 그래서 '이름표 관리'(개체에 붙이는 물건)와 '차단 목록'(커뮤니티)이
            // 같은 무게로 붙어 있었고, 찾는 것이 어느 쪽인지 알 수 없어
            // 매번 여덟 줄을 처음부터 읽어야 했다.
            //
            // 기준은 **"개체에 관한 것 / 내 계정에 관한 것"** 이다. 기능의 중요도나
            // 사용 빈도로 나누지 말 것 — 그건 사람마다 달라서 다음에 또 뒤집힌다.
            const MenuGroupTitle('사육'),
            MenuCard(
              children: [
                // 공유 관리 허브 — 공유코드·받은 초대·개체 공유 시작
                const _ShareManageItem(),
                // 개체 그룹 — 이름만 붙이는 묶음. 개체를 고르는 화면마다 그룹 필터가 생긴다
                _MenuItem(
                  icon: Icons.folder_outlined,
                  label: '개체 그룹',
                  onTap: () => context.push('/my/pet-groups'),
                ),
                // NFC 이름표 — 연결 확인·기본 동작 변경·해제
                _MenuItem(
                  icon: Icons.sell_outlined,
                  label: '이름표 관리',
                  onTap: () => context.push('/my/tags'),
                ),
                // [관리자] 빈 태그에 코드를 연속으로 굽는다 — 일반 사용자에겐 안 보인다
                if (user?.isAdmin == true)
                  _MenuItem(
                    icon: Icons.nfc,
                    label: '이름표 굽기 (관리자)',
                    onTap: () => context.push('/my/tag-writer'),
                  ),
                // 가계도 닉네임 공개 — 남의 가계도에 부모로 걸렸을 때 내가 드러날지
                _PedigreeNicknameToggle(
                  value: user?.showNicknameInPedigree ?? true,
                ),
              ],
            ),

            const MenuGroupTitle('계정'),
            MenuCard(
              children: [
                _MenuItem(
                  icon: Icons.notifications_outlined,
                  label: '알림 설정',
                  onTap: () => context.push('/my/notifications'),
                ),
                _MenuItem(
                  icon: Icons.article_outlined,
                  label: '내 게시글',
                  onTap: () => context.push('/my/activity'),
                ),
                // 차단 목록 — 내가 차단한 사람만. 신고로 생긴 차단도 여기서 푼다
                _MenuItem(
                  icon: Icons.block,
                  label: '차단 목록',
                  onTap: () => context.push('/my/blocks'),
                ),
                // 자녀 계정 — 만 14세 미만은 직접 가입할 수 없고 보호자가 여기서 만든다.
                // 자녀 계정에는 보이지 않는다 (서버도 GUARDIAN_NOT_ELIGIBLE 로 막지만,
                // 누를 수 있는 메뉴를 띄워놓고 에러를 주는 건 안내가 아니다)
                if (user?.isChild != true)
                  _MenuItem(
                    icon: Icons.child_care_outlined,
                    label: '자녀 계정',
                    onTap: () => context.push('/my/children'),
                  ),
                // 답장 없는 건의함 — 서버 DB 에만 쌓인다 (메일·답변 없음)
                _MenuItem(
                  icon: Icons.mail_outline,
                  label: '개발자에게 문의하기',
                  onTap: () => context.push('/my/inquiry'),
                ),
                _MenuItem(
                  icon: Icons.info_outline,
                  label: '앱 정보',
                  onTap: () => context.push('/my/about'),
                ),
              ],
            ),

            // 이 둘은 **제목이 없는 따로 선 카드**다. '계정' 카드에 넣으면 설정
            // 항목들과 같은 무게가 되는데, 하나는 세션을 끊고 하나는 계정을 지운다.
            // 면을 떼어놓는 편이 "여기부터는 되돌아오지 않는 영역"으로 읽힌다
            // (예전엔 Divider 한 줄로 떼어놨는데, 메뉴가 카드에 들어간 뒤로는
            //  선이 카드 사이에 떠 있는 군더더기가 된다).
            MenuCard(
              children: [
                _MenuItem(
                  icon: Icons.logout,
                  label: '로그아웃',
                  onTap: () async {
                    final ok = await ConfirmModal.show(
                      context,
                      title: '로그아웃',
                      message: '로그아웃 하시겠어요?',
                      confirmLabel: '로그아웃',
                    );
                    if (ok && context.mounted) {
                      await ref.read(authStateProvider.notifier).logout();
                    }
                  },
                ),
                _MenuItem(
                  icon: Icons.person_remove_outlined,
                  label: '회원 탈퇴',
                  labelColor: AppColors.error,
                  onTap: () => _startWithdraw(context, ref),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 공유 관리 메뉴 — 받은 초대 개수 배지 포함. 탭 시 공유 허브로 이동.
class _ShareManageItem extends ConsumerWidget {
  const _ShareManageItem();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref
        .watch(receivedBatchesProvider)
        .maybeWhen(data: (list) => list.length, orElse: () => 0);

    return InkWell(
      onTap: () => context.push('/share'),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
        child: Row(
          children: [
            const Icon(
              Icons.handshake_outlined,
              size: 20,
              color: AppColors.ink2,
            ),
            const SizedBox(width: 16),
            Expanded(child: Text('공유 관리', style: AppTextStyles.body)),
            if (count > 0)
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.error,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$count',
                  style: AppTextStyles.label.copyWith(color: Colors.white),
                ),
              ),
            const AppIcon(
              AppIcons.chevronRight,
              size: 20,
              color: AppColors.ink3,
            ),
          ],
        ),
      ),
    );
  }
}

// 프로필 아바타 — 탭하면 갤러리에서 골라 업로드
class _ProfileAvatar extends ConsumerStatefulWidget {
  final String? imageUrl;

  /// 프로필 색 팔레트 키. 사진이 없으면 배경, 있으면 3px 테두리가 된다
  final String? colorKey;

  const _ProfileAvatar({this.imageUrl, this.colorKey});

  @override
  ConsumerState<_ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends ConsumerState<_ProfileAvatar> {
  bool _uploading = false;

  Future<void> _pickAndUpload() async {
    if (_uploading) return;
    try {
      final raw = await pickImageWithSource(context, ref);
      if (raw == null || !mounted) return;
      // 개체 프로필과 같은 정사각형 자르기. 자르기에서 취소하면 바꾸지 않는다
      final picked = await cropProfileImage(context, raw);
      if (picked == null || !mounted) return;
      setState(() => _uploading = true);
      await ref.read(authStateProvider.notifier).uploadProfileImage(picked);
      if (mounted)
        showToast(context, '프로필 사진을 변경했어요.', type: ToastType.success);
    } catch (e) {
      if (mounted) showToast(context, '업로드 실패: $e', type: ToastType.error);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _uploading ? null : _pickAndUpload,
      child: Stack(
        children: [
          UserAvatar(
            imageUrl: widget.imageUrl,
            colorKey: widget.colorKey,
            size: 56,
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.all(4),
              // 둥근 아바타 위에 각진 배지가 얹혀 있었다. 같은 형태를 따라간다.
              // 히어로 바탕이 brandAction 이라 흰 테두리가 없으면 배지가 묻힌다.
              decoration: BoxDecoration(
                color: AppColors.brandAction,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: _uploading
                  // 카메라 배지 자리를 대신 차지하므로 아이콘과 같은 크기여야 한다.
                  ? const SizedBox(
                      width: AppIconSize.badge,
                      height: AppIconSize.badge,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.camera_alt, size: 12, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

// ── 회원 탈퇴 ────────────────────────────────────────────────────────────────

/// 탈퇴 시작. 공동 사육자가 있는 개체가 있으면 **넘길지 지울지 먼저 묻는다**.
///
/// 없으면 굳이 선택지를 띄우지 않고 기존 확인 모달로 끝낸다 — 대부분의 유저는
/// 공유 개체가 없어서, 항상 물으면 이해할 필요 없는 질문만 하나 늘어난다.
Future<void> _startWithdraw(BuildContext context, WidgetRef ref) async {
  final notifier = ref.read(authStateProvider.notifier);

  List<SharedPetPreview> shared;
  try {
    shared = await notifier.withdrawPreview();
  } catch (_) {
    // 미리보기 실패로 탈퇴 자체를 막지는 않는다. 다만 선택지를 못 보여주므로
    // 안전한 쪽(넘기기)으로 진행한다 — 지운 건 되돌릴 수 없다
    shared = const [];
  }
  if (!context.mounted) return;

  bool handOver = true;
  if (shared.isNotEmpty) {
    final choice = await showAppSheet<bool>(
      context: context,
      builder: (_) => _SharedPetChoiceSheet(sharedPets: shared),
    );
    if (choice == null || !context.mounted) return; // 취소
    handOver = choice;
  }

  final ok = await ConfirmModal.show(
    context,
    title: '회원 탈퇴',
    // 즉시 삭제된다. 다만 남의 가계도에 부모로 걸린 개체는 이름만 남기고
    // 익명화되므로 "전부 사라진다"고 쓰면 사실과 다르다
    message:
        '탈퇴하면 개체와 사육 기록이 즉시 삭제됩니다.\n'
        '다른 사육자의 가계도에 부모로 등록된 개체는 이름만 남고 '
        '기록·사진은 지워집니다. 정말 탈퇴하시겠어요?',
    confirmLabel: '탈퇴',
    isDangerous: true,
    // 로그아웃 바로 아래라 잘못 누르기 쉽다 — 실제로 로그아웃인 줄 알고 탈퇴한 일이 있었다
    // (2026-11-20). 되돌릴 수 없는 동작이라 개체 삭제와 같이 글자를 직접 쳐야 진행된다
    requireTextConfirmation: '탈퇴',
  );
  if (!ok || !context.mounted) return;

  try {
    await notifier.withdraw(handOverSharedPets: handOver);
  } catch (_) {
    if (context.mounted) {
      ToastMessage.show(context, '탈퇴에 실패했어요. 잠시 후 다시 시도해주세요.');
    }
  }
}

/// 공유 개체 처리 선택 — 넘기기(true) / 모두 삭제(false). 닫으면 null(취소).
///
/// 개체별이 아니라 **일괄 선택**이다. 넘길 대상은 서버가 정한다(가장 먼저 합류한
/// 공동 사육자) — 목록에 누가 받는지 미리 보여줘서 선택의 결과를 감추지 않는다.
class _SharedPetChoiceSheet extends StatefulWidget {
  final List<SharedPetPreview> sharedPets;
  const _SharedPetChoiceSheet({required this.sharedPets});

  @override
  State<_SharedPetChoiceSheet> createState() => _SharedPetChoiceSheetState();
}

class _SharedPetChoiceSheetState extends State<_SharedPetChoiceSheet> {
  bool _handOver = true;

  @override
  Widget build(BuildContext context) {
    final pets = widget.sharedPets;
    // 제목·보조 줄·주 버튼은 AppSheet 슬롯에 맡긴다. 개체 목록은 미리보기라
    // 길지 않아서 ListView 를 쓰지 않는다 — AppSheet 가 이미 스크롤이고,
    // Flexible 은 높이가 무한한 그 안에서 터진다.
    return AppSheet(
      title: '함께 보는 개체가 ${pets.length}마리 있어요',
      subtitle: '탈퇴하면 이 개체들은 어떻게 할까요?',
      primaryLabel: '다음',
      // '모두 삭제'를 고른 상태면 되돌릴 수 없는 길이라 버튼을 경고색으로.
      isDangerous: !_handOver,
      onPrimary: () => Navigator.pop(context, _handOver),
      // 개체 목록과 두 갈래 선택을 **한 카드** 안에 둔다 — 둘은 "이 개체들을
      // 어떻게 할까"라는 한 질문이라 면을 나누면 관계가 끊긴다.
      child: SheetCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...pets.map(
              (p) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    const Text('🦎', style: TextStyle(fontSize: 15)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        p.petName,
                        style: AppTextStyles.body,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      _handOver
                          ? '→ ${p.recipientNickname ?? '함께 보던 사육자'}'
                          : '삭제',
                      style: AppTextStyles.caption.copyWith(
                        color: _handOver ? AppColors.ink2 : AppColors.error,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _ChoiceRow(
              selected: _handOver,
              label: '함께 보던 사육자에게 넘기기',
              caption: '사육 기록과 사진도 함께 넘어가요',
              onTap: () => setState(() => _handOver = true),
            ),
            _ChoiceRow(
              selected: !_handOver,
              label: '넘기지 않고 모두 삭제',
              caption: '함께 보던 사람도 더 이상 볼 수 없어요',
              danger: true,
              onTap: () => setState(() => _handOver = false),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  final bool selected;
  final String label;
  final String caption;
  final bool danger;
  final VoidCallback onTap;

  const _ChoiceRow({
    required this.selected,
    required this.label,
    required this.caption,
    required this.onTap,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        // 좌우 여백은 감싼 카드가 들고 있다 — 여기서 또 주면 행이 카드 안쪽으로 밀린다.
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              size: 20,
              color: selected
                  ? (danger ? AppColors.error : AppColors.brandAction)
                  : AppColors.ink3,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(caption, style: AppTextStyles.caption),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 가계도 닉네임 공개 토글.
///
/// 끄면 남의 가계도에서 내 자리가 '비공개'로 보이고, 서버가 userId 자체를 내려주지
/// 않아 프로필로도 들어올 수 없다. **개체명은 혈통 식별 정보라 이 설정과 무관하게 노출된다** —
/// 그래서 "개체를 숨긴다"가 아니라 "나를 숨긴다"로 설명한다.
class _PedigreeNicknameToggle extends ConsumerStatefulWidget {
  final bool value;
  const _PedigreeNicknameToggle({required this.value});

  @override
  ConsumerState<_PedigreeNicknameToggle> createState() =>
      _PedigreeNicknameToggleState();
}

class _PedigreeNicknameToggleState
    extends ConsumerState<_PedigreeNicknameToggle> {
  bool _saving = false;

  Future<void> _toggle(bool next) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(authStateProvider.notifier)
          .setShowNicknameInPedigree(next);
    } catch (_) {
      if (mounted) ToastMessage.show(context, '설정 변경에 실패했어요.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          const Icon(
            Icons.account_tree_outlined,
            size: 20,
            color: AppColors.ink2,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('가계도에 닉네임 공개', style: AppTextStyles.body),
                const SizedBox(height: 4),
                Text(
                  '끄면 남의 가계도에서 내 닉네임이 “비공개”로 표시돼요',
                  style: AppTextStyles.caption,
                ),
              ],
            ),
          ),
          Switch(value: widget.value, onChanged: _saving ? null : _toggle),
        ],
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? labelColor;
  final VoidCallback onTap;

  const _MenuItem({
    required this.icon,
    required this.label,
    this.labelColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: labelColor ?? AppColors.ink2),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.body.copyWith(color: labelColor),
              ),
            ),
            const AppIcon(
              AppIcons.chevronRight,
              size: 20,
              color: AppColors.ink3,
            ),
          ],
        ),
      ),
    );
  }
}

/// 프로필 카드 아래 자기소개 한 덩어리. 누르면 고친다.
/// 비어 있으면 적어 보라는 안내를 흐리게 둔다 — 이게 없으면 기능이 있는 줄 모른다
class _BioLine extends StatelessWidget {
  final String? bio;
  const _BioLine({required this.bio});

  @override
  Widget build(BuildContext context) {
    final empty = bio == null || bio!.trim().isEmpty;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showAppSheet<void>(
        context: context,
        builder: (_) => _BioSheet(current: bio ?? ''),
      ),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: AppSpacing.lg),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: AppRadius.brMd,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                empty ? '자기소개를 적어 보세요' : bio!,
                style: AppTextStyles.caption.copyWith(
                  color: empty ? AppColors.brand100 : Colors.white,
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            const Icon(
              Icons.edit_outlined,
              size: 14,
              color: AppColors.brand100,
            ),
          ],
        ),
      ),
    );
  }
}

/// 자기소개 변경 시트. 150자(서버 `@Size(max = 150)`). 다 지우고 저장하면 지워진다
class _BioSheet extends ConsumerStatefulWidget {
  final String current;
  const _BioSheet({required this.current});

  @override
  ConsumerState<_BioSheet> createState() => _BioSheetState();
}

class _BioSheetState extends ConsumerState<_BioSheet> {
  static const _max = 150;
  late final _ctrl = TextEditingController(text: widget.current);
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String get _value => _ctrl.text.trim();

  bool get _tooLong => _value.length > _max;

  bool get _canSave => !_busy && !_tooLong && _value != widget.current.trim();

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref.read(authStateProvider.notifier).updateBio(_value);
      if (!mounted) return;
      Navigator.of(context).pop();
      showToast(
        context,
        _value.isEmpty ? '자기소개를 지웠어요' : '자기소개를 저장했어요',
        type: ToastType.success,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showToast(
        context,
        serverMessageOf(e) ?? '저장하지 못했어요',
        type: ToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final len = _value.length;
    return AppSheet(
      title: '자기소개',
      subtitle: '내 프로필과 이름표 페이지에 누구나 볼 수 있게 보여요',
      primaryLabel: '저장',
      onPrimary: _canSave ? _save : null,
      busy: _busy,
      // 메모 입력칸과 같은 칸 (2026-12-08 사용자 요청) — 흰 카드 안에 밑줄 칸을 넣었더니 어색했다
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppMemoField(
            controller: _ctrl,
            hintText: '키우는 종, 사육 경력, 분양 문의 방법 등',
            minLines: 4,
            maxLines: 6,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '$len/$_max',
              style: AppTextStyles.caption.copyWith(
                color: _tooLong ? AppColors.error : AppColors.ink3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 닉네임 변경 시트. 형식은 서버 `NicknamePolicy` 와 같은 규칙으로 먼저 거르고,
/// 중복은 서버가 판정한다(409 메시지를 그대로 토스트로).
class _NicknameSheet extends ConsumerStatefulWidget {
  final String current;
  const _NicknameSheet({required this.current});

  @override
  ConsumerState<_NicknameSheet> createState() => _NicknameSheetState();
}

class _NicknameSheetState extends ConsumerState<_NicknameSheet> {
  static final _pattern = RegExp(r'^[가-힣a-zA-Z0-9_]+$');
  late final _ctrl = TextEditingController(text: widget.current);
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String get _value => _ctrl.text.trim();

  String? get _error {
    final v = _value;
    if (v.isEmpty) return null;
    if (v.length < 2 || v.length > 20) return '2~20자로 입력해 주세요';
    if (!_pattern.hasMatch(v)) return '한글·영문·숫자·밑줄(_)만 쓸 수 있어요';
    return null;
  }

  bool get _canSave =>
      !_busy && _value.isNotEmpty && _error == null && _value != widget.current;

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref.read(authStateProvider.notifier).updateNickname(_value);
      if (!mounted) return;
      Navigator.of(context).pop();
      showToast(context, '닉네임을 바꿨어요', type: ToastType.success);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showToast(
        context,
        serverMessageOf(e) ?? '닉네임을 바꾸지 못했어요',
        type: ToastType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return AppSheet(
      title: '닉네임 변경',
      subtitle: '커뮤니티와 가계도에 보이는 이름이에요',
      primaryLabel: '저장',
      onPrimary: _canSave ? _save : null,
      busy: _busy,
      child: SheetCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            PaleTextField(
              controller: _ctrl,
              placeholder: '2~20자 · 한글, 영문, 숫자, _',
              onChanged: (_) => setState(() {}),
            ),
            if (error != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                error,
                style: AppTextStyles.caption.copyWith(color: AppColors.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
