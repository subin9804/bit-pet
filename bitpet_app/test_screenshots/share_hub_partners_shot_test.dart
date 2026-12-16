import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/pet/share/data/models/share_models.dart';
import 'package:bitpet_app/features/pet/share/presentation/share_hub_screen.dart';
import 'package:bitpet_app/features/pet/share/providers/share_provider.dart';
import 'harness.dart';

/// 공유 관리 — '함께 키우는 사람' 섹션과 새 개체 자동 공유 토글 (2026-12-03).
void main() {
  testWidgets('공유 관리 · 함께 키우는 사람', (t) async {
    await shot(t, 'share_hub_partners', const ShareHubScreen(), pushed: true, overrides: [
      myShareCodeProvider.overrideWith((ref) async => 'K7M2QX'),
      receivedBatchesProvider.overrideWith((ref) async => const []),
      sentBatchesProvider.overrideWith((ref) async => const []),
      sharePartnersProvider.overrideWith((ref) async => const [
            SharePartner(userId: 2, name: '남편', sharedPetCount: 12, autoShare: true),
            SharePartner(userId: 3, name: '레오파드키우는사람', sharedPetCount: 3, autoShare: false),
            SharePartner(userId: 4, name: '도윤', sharedPetCount: 0, autoShare: true),
          ]),
    ]);
  });
}
