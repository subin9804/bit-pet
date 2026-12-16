import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/toast_message.dart';
import '../providers/share_provider.dart';
import '../../../../core/theme/app_icons.dart';
import '../../../../core/theme/app_dimens.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../data/models/share_models.dart';
import '../data/share_repository.dart';

/// 공유 허브 — 공유코드·받은 초대·시작 안내를 한 곳에 모은 진입 화면.
/// 마이페이지 '공유 관리'에서 진입.
class ShareHubScreen extends ConsumerWidget {
  const ShareHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receivedCount = ref.watch(receivedBatchesProvider).maybeWhen(
          data: (list) => list.length,
          orElse: () => 0,
        );
    final sentCount = ref.watch(sentBatchesProvider).maybeWhen(
          data: (list) => list.length,
          orElse: () => 0,
        );

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('공유 관리')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(receivedBatchesProvider);
          ref.invalidate(sentBatchesProvider);
          ref.invalidate(myShareCodeProvider);
          ref.invalidate(sharePartnersProvider);
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 시작 안내 + CTA
            _StartCard(),
            const SizedBox(height: 20),

            // 내 공유코드
            Text('내 공유코드', style: AppTextStyles.h3),
            const SizedBox(height: 4),
            Text('상대방이 이 코드로 나를 공유·입분양 대상으로 지정해요.',
                style: AppTextStyles.caption),
            const SizedBox(height: 8),
            const _ShareCodeCard(),
            const SizedBox(height: 24),

            // 받은 초대
            _InboxRow(count: receivedCount),
            const SizedBox(height: 8),
            // 보낸 초대 — 대기 중인 초대를 한곳에서 취소 (2026-12-16)
            _InboxRow(count: sentCount, sent: true),

            // 함께 키우는 사람 — 내 개체를 공유받은 사람이 있을 때만
            const _PartnersSection(),
          ],
        ),
      ),
    );
  }
}

/// 개체 공유·분양 시작 안내 카드 → 개체 관리 탭으로 이동
class _StartCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: AppRadius.brMd,
        color: AppColors.primary.withValues(alpha: 0.06),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.handshake_outlined,
                  color: AppColors.primary, size: 20),
              const SizedBox(width: 8),
              Text('개체 공유·분양 시작하기', style: AppTextStyles.h3),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '내 개체 관리에서 개체를 선택한 뒤 "함께 키우기" 또는 "분양 보내기"를 누르면, 여러 마리를 한 번에 보낼 수 있어요.',
            style: AppTextStyles.caption,
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => context.go('/pets'),
              icon: const AppIcon(AppIcons.petLine, size: 20),
              label: const Text('내 개체 관리로 이동'),
            ),
          ),
        ],
      ),
    );
  }
}

/// 받은 초대 요약 행 → 초대함으로 이동
class _InboxRow extends StatelessWidget {
  final int count;
  final bool sent;
  const _InboxRow({required this.count, this.sent = false});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => context.push(sent ? '/share/sent' : '/share/inbox'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          borderRadius: AppRadius.brLg,
          color: AppColors.surface,
          border: Border.all(color: AppColors.paleLine),
        ),
        child: Row(
          children: [
            Icon(sent ? Icons.outbox_outlined : Icons.mail_outline,
                size: 20, color: AppColors.textSecondary),
            const SizedBox(width: 16),
            Expanded(
                child: Text(sent ? '보낸 공유 초대' : '받은 공유 초대',
                    style: AppTextStyles.body)),
            if (count > 0)
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: sent ? AppColors.bg2 : AppColors.error,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('$count',
                    style: AppTextStyles.label.copyWith(
                        color: sent ? AppColors.textSecondary : Colors.white)),
              ),
            const AppIcon(AppIcons.chevronRight,
                size: 20, color: AppColors.textDisabled),
          ],
        ),
      ),
    );
  }
}

/// 내 공유코드 카드 — 조회 시 서버가 없으면 발급. 복사 지원.
class _ShareCodeCard extends ConsumerWidget {
  const _ShareCodeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final codeAsync = ref.watch(myShareCodeProvider);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: AppRadius.brMd,
        color: AppColors.bg2,
        border: Border.all(color: AppColors.paleLine),
      ),
      child: Row(
        children: [
          codeAsync.when(
            loading: () => Text('발급 중...', style: AppTextStyles.h2),
            error: (_, __) => Text('불러오기 실패', style: AppTextStyles.caption),
            data: (code) => Text(
              code,
              style: AppTextStyles.h2.copyWith(
                letterSpacing: 3.0,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const Spacer(),
          codeAsync.maybeWhen(
            data: (code) => IconButton(
              tooltip: '공유 코드 복사',
              icon: const Icon(Icons.copy, size: 20),
              color: AppColors.textSecondary,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (context.mounted) {
                  ToastMessage.show(context, '공유코드를 복사했어요');
                }
              },
            ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

/// 함께 키우는 사람 — 내 개체를 하나라도 공유받은 사람 목록과 '새 개체도 자동으로 공유' 토글.
/// 아무도 없으면 섹션을 통째로 숨긴다 (초대부터 해야 켤 수 있는 기능이라).
class _PartnersSection extends ConsumerWidget {
  const _PartnersSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final partners = ref.watch(sharePartnersProvider).valueOrNull ?? const [];
    if (partners.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Text('함께 키우는 사람', style: AppTextStyles.h3),
        const SizedBox(height: 4),
        Text('자동 공유를 켜면 앞으로 등록하는 개체가 초대 없이 바로 공유돼요. 지금 있는 개체는 그대로예요.',
            style: AppTextStyles.caption),
        const SizedBox(height: 8),
        Container(
          decoration: AppDecor.cardRaised,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < partners.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, indent: 68, color: AppColors.paleLine),
                _PartnerRow(key: ValueKey(partners[i].userId), partner: partners[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PartnerRow extends ConsumerStatefulWidget {
  final SharePartner partner;
  const _PartnerRow({super.key, required this.partner});

  @override
  ConsumerState<_PartnerRow> createState() => _PartnerRowState();
}

class _PartnerRowState extends ConsumerState<_PartnerRow> {
  late bool _value = widget.partner.autoShare;
  bool _saving = false;

  Future<void> _toggle(bool v) async {
    setState(() {
      _value = v;
      _saving = true;
    });
    try {
      await ref.read(shareRepositoryProvider).setAutoShare(widget.partner.userId, v);
      if (!mounted) return;
      showToast(
          context,
          v
              ? '이제 새 개체는 ${widget.partner.name} 님에게도 바로 공유돼요'
              : '새 개체 자동 공유를 껐어요');
    } catch (e) {
      if (!mounted) return;
      setState(() => _value = !v);
      showToast(context, '설정을 바꾸지 못했어요. 잠시 후 다시 시도해주세요.',
          type: ToastType.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.partner;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
      child: Column(
        children: [
          Row(
            children: [
              UserAvatar(imageUrl: p.profileImageUrl, size: 40, borderWidth: 0),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name,
                        style: AppTextStyles.body,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(
                      p.sharedPetCount > 0
                          ? '개체 ${p.sharedPetCount}마리 함께 키우는 중'
                          : '함께 키우는 개체 없음',
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 52),
            child: Row(
              children: [
                Expanded(
                    child: Text('새 개체도 자동으로 공유',
                        style: AppTextStyles.body)),
                Switch(value: _value, onChanged: _saving ? null : _toggle),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
