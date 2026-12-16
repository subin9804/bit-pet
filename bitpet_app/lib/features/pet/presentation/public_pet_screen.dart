import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/empty_state.dart';
import '../../nfc/presentation/nfc_pet_profile_view.dart';
import '../providers/pet_provider.dart';

/// 남의 공개 개체 화면 — 가계도 부모 카드·사육자 프로필의 개체 목록에서 공개 개체를 눌렀을 때.
///
/// 2026-12-16 사용자 요청으로 **이름표(NFC) 화면과 같은 화면**을 쓴다. 전엔 이 화면만의 '개체 정보'
/// 목록이 따로 있었다. 서버 `GET /pets/{id}/public-profile` 이 이름표 프로필과 같은 응답을 준다 —
/// 카드·최신 체중 하나·사육자·부모·메모. 사육 기록은 없다.
/// 비공개 개체는 서버가 404로 뭉개므로 여기까지 오지 않는다(가계도에서는 바텀시트로 끝난다).
class PublicPetScreen extends ConsumerWidget {
  final int petId;
  const PublicPetScreen({super.key, required this.petId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(publicPetProfileProvider(petId));
    return async.when(
      data: (profile) => NfcPetProfileView(profile: profile, viaTag: false),
      loading: () => const Scaffold(
        backgroundColor: AppColors.canvas,
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(backgroundColor: AppColors.canvas, titleSpacing: 0),
        body: const EmptyState(
          icon: Icons.lock_outline,
          message: '개체 정보를 불러오지 못했어요',
          subMessage: '비공개로 바뀌었거나 삭제된 개체일 수 있어요.',
        ),
      ),
    );
  }
}
