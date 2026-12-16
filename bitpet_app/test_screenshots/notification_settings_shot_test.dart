import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/features/notification/data/models/notification_models.dart';
import 'package:bitpet_app/features/notification/data/notification_repository.dart';
import 'package:bitpet_app/features/notification/presentation/notification_settings_screen.dart';
import 'harness.dart';

/// 알림 설정 — 종류별 수신 토글 (2026-12-17 루틴 울림 방식 칸 제거).
class _FakeRepo implements NotificationRepository {
  @override
  Future<NotificationPref> getPref() async => const NotificationPref(
      routine: true, comment: true, postLike: false, system: true, marketing: false);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('알림 설정', (t) async {
    await shot(t, 'notification_settings', const NotificationSettingsScreen(), pushed: true,
        overrides: [notificationRepositoryProvider.overrideWithValue(_FakeRepo())]);
  });
}
