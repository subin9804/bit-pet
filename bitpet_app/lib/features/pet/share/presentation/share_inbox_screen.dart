import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/api/api_response.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/confirm_modal.dart';
import '../../../../core/widgets/toast_message.dart';
import '../data/models/share_models.dart';
import '../data/share_repository.dart';
import '../providers/share_provider.dart';
import '../../../../core/theme/app_dimens.dart';

/// 받은 공유·입분양 초대함.
/// 여러 개체를 한 번에 받은 경우 배치 카드로 묶어 "○○님이 N마리 초대"로 표시,
/// 한 번에 수락/거절한다.
///
/// [sent] 가 true 면 **보낸 초대함** (2026-12-16) — 같은 배치 카드에 받는 사람 이름과
/// '초대 취소' 하나만 둔다. 개체 화면마다 들어가야 보이던 대기중 초대를 한곳에서 거둔다.
class ShareInboxScreen extends ConsumerWidget {
  final bool sent;
  const ShareInboxScreen({super.key, this.sent = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = sent ? sentBatchesProvider : receivedBatchesProvider;
    final batchesAsync = ref.watch(provider);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: Text(sent ? '보낸 공유 초대' : '받은 공유 초대')),
      body: batchesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => const Center(child: Text('초대를 불러올 수 없어요')),
        data: (list) {
          if (list.isEmpty) {
            return _EmptyInbox(sent: sent);
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(provider),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, i) => sent
                  ? _SentBatchCard(key: ValueKey(list[i].batchId), batch: list[i])
                  : _BatchCard(batch: list[i]),
            ),
          );
        },
      ),
    );
  }
}

class _EmptyInbox extends StatelessWidget {
  final bool sent;
  const _EmptyInbox({this.sent = false});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.mark_email_read_outlined,
              size: 48, color: AppColors.textDisabled),
          const SizedBox(height: 12),
          Text(sent ? '대기 중인 보낸 초대가 없어요' : '받은 초대가 없어요',
              style: AppTextStyles.body),
        ],
      ),
    );
  }
}

class _BatchCard extends ConsumerStatefulWidget {
  final ShareInvitationBatch batch;
  const _BatchCard({required this.batch});

  @override
  ConsumerState<_BatchCard> createState() => _BatchCardState();
}

class _BatchCardState extends ConsumerState<_BatchCard> {
  bool _busy = false;
  bool _expanded = false;

  Future<void> _respond({required bool accept}) async {
    setState(() => _busy = true);
    final repo = ref.read(shareRepositoryProvider);
    final batchId = widget.batch.batchId;
    try {
      if (accept) {
        await repo.acceptBatch(batchId);
      } else {
        await repo.rejectBatch(batchId);
      }
      if (!mounted) return;
      ToastMessage.show(context, accept ? '초대를 수락했어요' : '초대를 거절했어요');
      ref.invalidate(receivedBatchesProvider);
    } on ApiException catch (e) {
      if (!mounted) return;
      ToastMessage.show(context, e.message);
      ref.invalidate(receivedBatchesProvider); // 만료 등 실패해도 갱신
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.batch;
    final isTransfer = b.inviteType == ShareInviteType.transfer;
    final count = b.petCount;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: AppRadius.brLg,
        color: AppColors.card,
        border: Border.all(color: AppColors.paleLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _TypeBadge(isTransfer: isTransfer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${b.inviterName}님',
                  style: AppTextStyles.h3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isTransfer
                ? '${b.inviterName}님이 $count마리를 입분양하려 해요. 수락하면 내가 소유자가 됩니다.'
                : '${b.inviterName}님이 $count마리를 함께 관리하자고 초대했어요.',
            style: AppTextStyles.caption,
          ),
          const SizedBox(height: 8),

          // 개체 목록 (기본 접힘, 3마리 이하는 전체 표시)
          _PetChips(
            pets: b.pets,
            expanded: _expanded || count <= 3,
            onToggle: () => setState(() => _expanded = !_expanded),
          ),

          if (b.expiresAt != null) ...[
            const SizedBox(height: 8),
            Text('만료: ${_fmtDate(b.expiresAt!)}',
                style: AppTextStyles.label
                    .copyWith(color: AppColors.textDisabled)),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _respond(accept: false),
                  child: Text(count > 1 ? '전체 거절' : '거절'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : () => _respond(accept: true),
                  child: Text(_busy
                      ? '처리 중...'
                      : (count > 1 ? '전체 수락' : '수락')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 보낸 초대 배치 카드 — 받는 사람 · 개체 · 만료일 · '초대 취소'
class _SentBatchCard extends ConsumerStatefulWidget {
  final ShareInvitationBatch batch;
  const _SentBatchCard({super.key, required this.batch});

  @override
  ConsumerState<_SentBatchCard> createState() => _SentBatchCardState();
}

class _SentBatchCardState extends ConsumerState<_SentBatchCard> {
  bool _busy = false;
  bool _expanded = false;

  Future<void> _cancel() async {
    final b = widget.batch;
    final ok = await ConfirmModal.show(
      context,
      title: '초대를 취소할까요?',
      message: '${b.inviteeName}님에게 보낸 ${b.petCount}마리 초대를 거둬요.\n상대의 받은 초대함에서도 사라져요.',
      confirmLabel: '초대 취소',
      cancelLabel: '닫기',
      isDangerous: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(shareRepositoryProvider).cancelBatch(widget.batch.batchId);
      if (!mounted) return;
      ToastMessage.show(context, '초대를 취소했어요');
    } on ApiException catch (e) {
      if (!mounted) return;
      ToastMessage.show(context, e.message);
    } finally {
      // 이미 수락·만료된 경우에도 목록을 갱신한다. 개체 공유 화면의 대기 목록도 같이
      ref.invalidate(sentBatchesProvider);
      ref.invalidate(petSentInvitationsProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.batch;
    final isTransfer = b.inviteType == ShareInviteType.transfer;
    final count = b.petCount;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: AppRadius.brLg,
        color: AppColors.card,
        border: Border.all(color: AppColors.paleLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _TypeBadge(isTransfer: isTransfer, sent: true),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${b.inviteeName}님에게',
                    style: AppTextStyles.h3, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isTransfer
                ? '$count마리 분양 초대를 보냈어요. 상대가 수락하면 소유자가 바뀌어요.'
                : '$count마리 함께 키우기 초대를 보냈어요. 상대의 수락을 기다리는 중이에요.',
            style: AppTextStyles.caption,
          ),
          const SizedBox(height: 8),
          _PetChips(
            pets: b.pets,
            expanded: _expanded || count <= 3,
            onToggle: () => setState(() => _expanded = !_expanded),
          ),
          if (b.expiresAt != null) ...[
            const SizedBox(height: 8),
            Text('만료: ${_fmtDate(b.expiresAt!)}',
                style: AppTextStyles.label
                    .copyWith(color: AppColors.textDisabled)),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _busy ? null : _cancel,
              child: Text(_busy
                  ? '처리 중...'
                  : (count > 1 ? '초대 전체 취소' : '초대 취소')),
            ),
          ),
        ],
      ),
    );
  }
}

/// 배치에 포함된 개체 이름 칩 목록
class _PetChips extends StatelessWidget {
  final List<BatchPetItem> pets;
  final bool expanded;
  final VoidCallback onToggle;

  const _PetChips({
    required this.pets,
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final visible = expanded ? pets : pets.take(3).toList();
    final hidden = pets.length - visible.length;

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        ...visible.map((p) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.bg2,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(p.petName, style: AppTextStyles.label),
            )),
        if (pets.length > 3)
          GestureDetector(
            onTap: onToggle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.paleLine),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                expanded ? '접기' : '+$hidden마리',
                style: AppTextStyles.label
                    .copyWith(color: AppColors.textSecondary),
              ),
            ),
          ),
      ],
    );
  }
}

class _TypeBadge extends StatelessWidget {
  final bool isTransfer;
  final bool sent;
  const _TypeBadge({required this.isTransfer, this.sent = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      color: isTransfer ? AppColors.primary : AppColors.bg2,
      child: Text(
        isTransfer ? (sent ? '분양' : '입분양') : '공유',
        style: AppTextStyles.label.copyWith(
          color: isTransfer ? Colors.white : AppColors.textSecondary,
          letterSpacing: 1.0,
        ),
      ),
    );
  }
}

String _fmtDate(DateTime dt) {
  final d = dt.toLocal();
  return '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';
}
