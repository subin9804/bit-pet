import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/push/alarm_window.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/toast_message.dart';
import '../../my/presentation/widgets/menu_group.dart';
import '../data/models/notification_models.dart';
import '../providers/notification_provider.dart';

/// 알림 설정 — 종류별 수신 토글.
///
/// 여기서 끄는 것은 <b>푸시</b>다. 끈 알림도 앱 내 알림함에는 그대로 쌓인다.
/// 사용자가 원하는 건 폰이 안 울리는 것이지 무슨 일이 있었는지 모르는 게 아니다.
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends ConsumerState<NotificationSettingsScreen> with WidgetsBindingObserver {
  /// OS 알림 권한. null 이면 아직 확인 전.
  ///
  /// 이걸 보여주지 않으면 앱 안에서 토글을 다 켜놓고도 알림이 안 와서
  /// 앱이 고장난 줄 알게 된다. 실제 원인은 OS 권한인데 앱 화면에는 단서가 없다.
  bool? _osAllowed;

  /// 잠금화면 위 알람 화면(전체 화면 알림)을 띄울 수 있는가. Android 14+ 에서만 false 가 될 수 있다
  bool _fullScreenOk = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkOsPermission();
    _checkFullScreen();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 휴대폰 설정에서 켜고 돌아왔을 때 안내를 바로 걷는다
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkOsPermission();
      _checkFullScreen();
    }
  }

  Future<void> _checkFullScreen() async {
    final ok = await AlarmWindow.canUseFullScreen();
    if (mounted && ok != _fullScreenOk) setState(() => _fullScreenOk = ok);
  }

  /// 시스템의 '전체 화면 알림' 설정 화면을 연다 (플러그인이 Android 14+ 에서만 연다)
  Future<void> _requestFullScreen() async {
    try {
      await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestFullScreenIntentPermission();
    } catch (_) {}
    await _checkFullScreen();
  }

  Future<void> _checkOsPermission() async {
    try {
      final settings = await FirebaseMessaging.instance.getNotificationSettings();
      if (!mounted) return;
      setState(() {
        _osAllowed =
            settings.authorizationStatus != AuthorizationStatus.denied &&
                settings.authorizationStatus != AuthorizationStatus.notDetermined;
      });
    } catch (_) {
      // Firebase 미초기화(iOS 등)면 배너를 감춘다. 확인 못 한 것을
      // '권한 없음'으로 보여주면 멀쩡한 상태에 경고를 띄우게 된다.
      if (mounted) setState(() => _osAllowed = true);
    }
  }

  Future<void> _requestOsPermission() async {
    try {
      await FirebaseMessaging.instance
          .requestPermission(alert: true, badge: true, sound: true);
    } catch (_) {
      // 무시 — 아래 재확인 결과로 판단한다
    }
    await _checkOsPermission();
    if (!mounted) return;
    if (_osAllowed != true) {
      // 한 번 거부한 뒤에는 OS 가 다이얼로그를 다시 띄우지 않는다.
      showToast(context, '휴대폰 설정 > 앱 > tailog > 알림 에서 켜주세요',
          type: ToastType.warning);
    }
  }

  Future<void> _toggle(Future<String?> Function() action) async {
    final error = await action();
    if (error != null && mounted) {
      showToast(context, error, type: ToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefState = ref.watch(notificationPrefProvider);
    final notifier = ref.read(notificationPrefProvider.notifier);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        titleSpacing: 0,
        title: const Text('알림 설정'),
      ),
      body: prefState.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(
          icon: Icons.cloud_off_outlined,
          tone: EmptyTone.neutral,
          message: '알림 설정을 불러오지 못했어요',
          subMessage: '잠시 후 다시 시도해 주세요.',
          actionLabel: '다시 시도',
          onAction: notifier.load,
        ),
        data: (pref) => ListView(
          padding: const EdgeInsets.only(top: AppSpacing.sm),
          children: [
            if (_osAllowed == false) _OsPermissionBanner(onTap: _requestOsPermission),

            const MenuGroupTitle('사육 기록'),
            MenuCard(children: [
              _ToggleRow(
                icon: Icons.alarm,
                label: '루틴 알림',
                description: '급여·체중·청소 예정 알림',
                value: pref.routine,
                onChanged: (v) => _toggle(() => notifier.setRoutine(v)),
              ),
              // 울림 방식은 앱이 알림을 직접 그리는 Android 만 (iOS 는 일반 푸시)
              if (pref.routine && !Platform.isIOS)
                _AlertModeRow(
                  value: pref.routineAlertMode,
                  onChanged: (m) => _toggle(() => notifier.setRoutineAlertMode(m)),
                ),
              if (pref.routine &&
                  Platform.isAndroid &&
                  pref.routineAlertMode != RoutineAlertMode.silent &&
                  !_fullScreenOk)
                _FullScreenHint(onTap: _requestFullScreen),
            ]),

            const MenuGroupTitle('커뮤니티'),
            MenuCard(children: [
              _ToggleRow(
                icon: Icons.mode_comment_outlined,
                label: '댓글 알림',
                description: '내 글에 달린 댓글',
                value: pref.comment,
                onChanged: (v) => _toggle(() => notifier.setComment(v)),
              ),
              _ToggleRow(
                icon: Icons.favorite_border,
                label: '좋아요 알림',
                description: '내 글을 좋아한 사람',
                value: pref.postLike,
                onChanged: (v) => _toggle(() => notifier.setPostLike(v)),
              ),
            ]),

            const MenuGroupTitle('기타'),
            MenuCard(children: [
              // 끌 수 없는 항목이지만 목록에서 빼지 않는다. 없으면 "공지도 껐는데 왜 오지"가
              // 되고, 있으면 끌 수 없다는 사실이 그 자리에서 설명된다.
              const _FixedOnRow(
                icon: Icons.campaign_outlined,
                label: '공지사항',
                description: '점검·업데이트 안내 · 끌 수 없어요',
              ),
              _ToggleRow(
                icon: Icons.local_offer_outlined,
                label: '마케팅·이벤트',
                description: '신기능·굿즈 소식',
                value: pref.marketing,
                onChanged: (v) => _toggle(() => notifier.setMarketing(v)),
              ),
            ]),

            const _MarketingNotice(),
            const _PushOnlyNotice(),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

/// 루틴 알림 울림 방식 (2026-12-03). 벨소리·진동은 알림을 누르거나 밀 때까지 반복해서 울린다.
class _AlertModeRow extends StatelessWidget {
  final RoutineAlertMode value;
  final ValueChanged<RoutineAlertMode> onChanged;

  const _AlertModeRow({required this.value, required this.onChanged});

  static String _caption(RoutineAlertMode m) => switch (m) {
        RoutineAlertMode.sound => '끌 때까지 알람 소리가 울리고, 잠금화면에 알람 화면이 떠요. 무음 모드에서도 들려요',
        RoutineAlertMode.vibrate => '끌 때까지 진동이 울리고, 잠금화면에 알람 화면이 떠요',
        RoutineAlertMode.silent => '소리·진동 없이 화면에만 떠요',
      };

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.lg),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.notifications_active_outlined, size: 20, color: AppColors.ink2),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('울림 방식', style: AppTextStyles.body),
                  const SizedBox(height: AppSpacing.md),
                  Row(
                    children: [
                      for (final m in RoutineAlertMode.values) ...[
                        if (m != RoutineAlertMode.values.first) const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: AppChip(
                            label: m.label,
                            selected: m == value,
                            centered: true,
                            onTap: m == value ? null : () => onChanged(m),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(_caption(value), style: AppTextStyles.caption),
                ],
              ),
            ),
          ],
        ),
      );
}

/// Android 14+ 에서 '전체 화면 알림'이 꺼져 있으면 잠금화면에 알람 화면이 안 뜬다 —
/// 알림은 오지만 상단 배너로만 보인다. 켜는 곳이 깊이 숨어 있어 여기서 바로 보낸다
class _FullScreenHint extends StatelessWidget {
  final VoidCallback onTap;
  const _FullScreenHint({required this.onTap});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg + 36, 0, AppSpacing.lg, AppSpacing.lg),
        child: Material(
          color: AppColors.warning.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('잠금화면에 알람 화면이 안 떠요',
                            style: AppTextStyles.bodyBold.copyWith(fontSize: 14)),
                        const SizedBox(height: 2),
                        Text("눌러서 '전체 화면 알림'을 허용해 주세요",
                            style: AppTextStyles.caption),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 20, color: AppColors.ink3),
                ],
              ),
            ),
          ),
        ),
      );
}

class _ToggleRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String description;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ToggleRow({
    required this.icon,
    required this.label,
    required this.description,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.lg),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppColors.ink2),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: AppTextStyles.body),
                    const SizedBox(height: 4),
                    Text(description, style: AppTextStyles.caption),
                  ],
                ),
              ),
              Switch(
                value: value,
                onChanged: onChanged,
                activeTrackColor: AppColors.toggleOn,
                inactiveTrackColor: AppColors.toggleOff,
              ),
            ],
          ),
        ),
      );
}

/// 끌 수 없는 항목. 스위치를 비활성 상태로 두는 대신 텍스트로 대체한다 —
/// 회색 스위치는 "지금 꺼져 있음"으로 읽히기 쉬운데 사실은 정반대다.
class _FixedOnRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String description;

  const _FixedOnRow({
    required this.icon,
    required this.label,
    required this.description,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.lg),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.ink2),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppTextStyles.body),
                  const SizedBox(height: 4),
                  Text(description, style: AppTextStyles.caption),
                ],
              ),
            ),
            Text('항상 켜짐',
                style: AppTextStyles.caption
                    .copyWith(color: AppColors.ink3)),
          ],
        ),
      );
}

class _OsPermissionBanner extends StatelessWidget {
  final VoidCallback onTap;
  const _OsPermissionBanner({required this.onTap});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.xl),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Icon(Icons.notifications_off_outlined,
                    size: 20, color: AppColors.warning),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('휴대폰 알림이 꺼져 있어요',
                          style: AppTextStyles.bodyBold),
                      const SizedBox(height: 4),
                      Text('아래 설정과 상관없이 알림이 오지 않아요. 눌러서 켜주세요.',
                          style: AppTextStyles.caption),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _MarketingNotice extends StatelessWidget {
  const _MarketingNotice();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
        child: Text(
          '마케팅·이벤트 수신 동의는 변경 시각이 기록으로 남아요. '
          '동의하지 않아도 서비스 이용에는 제한이 없어요.',
          style: AppTextStyles.caption.copyWith(color: AppColors.ink3),
        ),
      );
}

class _PushOnlyNotice extends StatelessWidget {
  const _PushOnlyNotice();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        child: Text(
          '끈 알림도 알림함에는 그대로 쌓여요. 휴대폰이 울리지 않을 뿐이에요.',
          style: AppTextStyles.caption.copyWith(color: AppColors.ink3),
        ),
      );
}
