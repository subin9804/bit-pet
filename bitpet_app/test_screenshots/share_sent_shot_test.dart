import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/pet/share/data/models/share_models.dart';
import 'package:bitpet_app/features/pet/share/presentation/share_hub_screen.dart';
import 'package:bitpet_app/features/pet/share/presentation/share_inbox_screen.dart';
import 'package:bitpet_app/features/pet/share/providers/share_provider.dart';
import 'harness.dart';

/// 보낸 공유 초대함 (2026-12-16).
BatchPetItem _p(int id, String name) => BatchPetItem(
    invitationId: id, petId: id, petName: name, status: ShareInviteStatus.pending);

final _batches = [
  ShareInvitationBatch(
    batchId: 'b1', inviterUserId: 1, inviterName: '나', inviteeUserId: 2, inviteeName: '남편',
    inviteType: ShareInviteType.share, createdAt: DateTime(2026, 12, 15),
    expiresAt: DateTime(2026, 12, 22),
    pets: [_p(1, '까망이'), _p(2, '노을이'), _p(3, '새싹이'), _p(4, '모카'), _p(5, '보리')],
  ),
  ShareInvitationBatch(
    batchId: 'b2', inviterUserId: 1, inviterName: '나', inviteeUserId: 3, inviteeName: '레오파드키우는사람',
    inviteType: ShareInviteType.transfer, createdAt: DateTime(2026, 12, 16),
    expiresAt: DateTime(2026, 12, 23),
    pets: [_p(6, '루나')],
  ),
];

void main() {
  testWidgets('보낸 공유 초대', (t) async {
    await shot(t, 'share_sent', const ShareInboxScreen(sent: true), pushed: true, overrides: [
      sentBatchesProvider.overrideWith((ref) async => _batches),
    ]);
  });
  testWidgets('공유 관리 — 보낸 초대 줄', (t) async {
    await shot(t, 'share_hub_sent_row', const ShareHubScreen(), pushed: true, overrides: [
      myShareCodeProvider.overrideWith((ref) async => 'K7M2QX'),
      receivedBatchesProvider.overrideWith((ref) async => const []),
      sentBatchesProvider.overrideWith((ref) async => _batches),
      sharePartnersProvider.overrideWith((ref) async => const []),
    ]);
  });
}
