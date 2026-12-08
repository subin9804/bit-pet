import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/auth/data/auth_repository.dart';
import 'package:bitpet_app/features/auth/data/models/auth_models.dart';
import 'package:bitpet_app/features/my/presentation/my_screen.dart';
import 'package:bitpet_app/features/pet/data/models/pet_models.dart';
import 'package:bitpet_app/features/pet/presentation/user_profile_screen.dart';
import 'package:bitpet_app/features/pet/providers/pet_provider.dart';
import 'fakes.dart';
import 'harness.dart';

/// 자기소개 (2026-12-07) — 마이 프로필 카드의 한 덩어리, 수정 시트, 남이 보는 프로필.
const _bio = '레오파드 게코 위주로 10년째 키우고 있어요.\n분양 문의는 인스타 DM 주세요.';

class _BioAuthRepo extends FakeAuthRepo {
  final String? bio;
  _BioAuthRepo(this.bio);
  @override
  Future<UserProfile> getMe() async => UserProfile(
      id: kMe.id, email: kMe.email, name: kMe.name, userType: kMe.userType, bio: bio);
}

void main() {
  testWidgets('마이 — 자기소개 있음', (t) async {
    await shot(t, 'my_bio_filled', const MyScreen(), overrides: [
      ...loggedIn(),
      authRepositoryProvider.overrideWithValue(_BioAuthRepo(_bio)),
    ]);
  });

  testWidgets('마이 — 자기소개 없음 + 시트', (t) async {
    await shot(t, 'my_bio_empty', const MyScreen(), overrides: [
      ...loggedIn(),
      authRepositoryProvider.overrideWithValue(_BioAuthRepo(null)),
    ]);
    await t.tap(find.text('자기소개를 적어 보세요'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/my_bio_sheet.png'));
  });

  testWidgets('남이 보는 프로필 — 자기소개', (t) async {
    await shot(t, 'user_profile_bio', const UserProfileScreen(userId: 7),
        overrides: [
          userProfileProvider(7).overrideWith((ref) async => const PublicUserProfile(
              userId: 7, nickname: '게코하우스', bio: _bio, petsHidden: true)),
        ]);
  });
}
