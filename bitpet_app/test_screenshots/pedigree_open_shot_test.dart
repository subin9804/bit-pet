import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/nfc/data/models/tag_models.dart';
import 'package:bitpet_app/features/pet/data/models/pet_models.dart';
import 'package:bitpet_app/features/pet/presentation/public_pet_screen.dart';
import 'package:bitpet_app/features/pet/presentation/widgets/pedigree_parent_card.dart';
import 'package:bitpet_app/features/pet/providers/pet_provider.dart';
import 'harness.dart';

/// 가계도 부모 카드를 눌렀을 때 (2026-12-16).
/// 공개 개체 → 이름표와 같은 화면('개체 정보', 뒤로가기) / 비공개 → 바텀시트(일련번호 없음, 모프 한글).
void main() {
  testWidgets('공개 부모 — 이름표 화면', (t) async {
    final profile = NfcPetProfile(
      pet: PetCard(
        petId: 2, name: '솔', serialNo: 'Q4ZP8M', gender: 'MALE',
        speciesName: '레오파드 게코', speciesCategory: 'R',
        morphs: const [Morph(id: 1, speciesId: 1, nameKo: '마크 스노우', nameEn: 'Mack Snow')],
        privateYn: 'N', hatchingDate: DateTime(2024, 5, 2),
        description: '분양 문의는 프로필 참고해 주세요.',
      ),
      latestWeightG: 71.2,
      owner: const PetOwner(userId: 7, nickname: '게코하우스'),
    );
    await shot(t, 'pedigree_open_public', const PublicPetScreen(petId: 2),
        pushed: true,
        overrides: [publicPetProfileProvider(2).overrideWith((ref) async => profile)]);
  });

  testWidgets('비공개 부모 — 바텀시트', (t) async {
    const card = PetCard(
      petId: 3, name: '모래', serialNo: '', gender: 'FEMALE',
      speciesName: '레오파드 게코', speciesCategory: 'R',
      morphs: [Morph(id: 2, speciesId: 1, nameKo: '트렘퍼 알비노', nameEn: 'Tremper Albino')],
      privateYn: 'Y',
    );
    await shot(
      t,
      'pedigree_open_private',
      Scaffold(
        body: Builder(
          builder: (c) => Center(
            child: TextButton(
                onPressed: () => showPetCardSheet(c, card), child: const Text('open')),
          ),
        ),
      ),
      before: (t) async {
        await t.tap(find.text('open'));
        await t.pumpAndSettle();
      },
    );
  });
}
