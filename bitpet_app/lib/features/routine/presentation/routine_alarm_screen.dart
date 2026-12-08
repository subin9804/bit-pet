import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/push/alarm_window.dart';
import '../../../core/push/push_service.dart';
import '../../../core/error/app_error_guard.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_sheet.dart';
import '../data/models/routine_models.dart';
import '../providers/routine_provider.dart';
import 'per_pet_confirm_sheet.dart';

/// 루틴 알람 화면 (2026-12-08).
///
/// 알림만으로는 "어디를 눌러야 꺼지는지" 모르겠다는 사용자 제보로 만든 화면.
/// 알림을 누르거나, 벨소리·진동 방식이면 잠금화면 위로 바로 뜬다(Android 전체화면 알림).
/// **이 화면이 열려 있는 동안만 울림이 이어지고, 어떤 식으로든 닫히면 멈춘다.**
///
/// 색: 어두운 바탕 + 초록은 완료 버튼·작은 포인트에만 (2026-12-08 사용자 요청 — 화면 전체 쨍한
/// 초록은 촌스럽다). 잠금화면·밤에 뜨는 화면이라 눈부시지 않게 어둡게 간다.
/// 남은 개체 이름은 나열하지 않는다 — 개체가 많으면 끝이 없다. 푸시 문구(레오 외 N마리)로 충분
/// ⛔ 바탕을 브랜드 초록으로 되돌리지 말 것
const _bgTop = Color(0xFF17221C);
const _bgBottom = Color(0xFF0C110E);
const _soft = Color(0x14FFFFFF); // 흰 8% — 칩·보조 버튼 면
const _dim = Color(0xA6FFFFFF); // 흰 65% — 보조 글씨

class RoutineAlarmScreen extends ConsumerStatefulWidget {
  /// 푸시 data (routineId, notificationId, title, body …) — 전부 문자열
  final Map<String, dynamic> data;
  const RoutineAlarmScreen({super.key, required this.data});

  @override
  ConsumerState<RoutineAlarmScreen> createState() => _RoutineAlarmScreenState();
}

class _RoutineAlarmScreenState extends ConsumerState<RoutineAlarmScreen> {
  bool _stopped = false;

  int? get _routineId => int.tryParse('${widget.data['routineId']}');

  /// 울림을 멈춘다 — 알림을 지우면 FLAG_INSISTENT 반복도 같이 끝난다
  void _stopRinging({bool unlock = false}) {
    if (_stopped) return;
    _stopped = true;
    cancelRoutineAlert(widget.data);
    unlock ? AlarmWindow.unlock() : AlarmWindow.release();
  }

  @override
  void dispose() {
    _stopRinging();
    super.dispose();
  }

  void _close() {
    _stopRinging();
    final router = ref.read(routerProvider);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go('/home');
    }
  }

  /// 완료는 홈의 개체별 완료 시트를 그대로 연다 — 입력칸·저장 규칙이 한 벌이어야 한다
  void _complete(TodayRoutine? routine) {
    _stopRinging(unlock: true);
    final router = ref.read(routerProvider);
    router.go('/home');
    if (routine == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = rootNavigatorKey.currentContext;
      if (ctx == null) return;
      showAppSheet<void>(
        context: ctx,
        enableDrag: false,
        builder: (_) => PerPetConfirmSheet(routine: routine),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final routines = ref.watch(todayRoutinesProvider).valueOrNull ?? const [];
    final id = _routineId;
    final routine = routines.where((r) => r.id == id).firstOrNull;

    final title = routine?.title ?? '${widget.data['title'] ?? '루틴 알림'}';
    final body = '${widget.data['body'] ?? ''}';
    final now = TimeOfDay.now();
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    return PopScope(
      onPopInvokedWithResult: (_, _) => _stopRinging(),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: _bgBottom,
          body: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [_bgTop, _bgBottom],
              ),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xl, AppSpacing.xxl, AppSpacing.xl, AppSpacing.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 테일로그에서 온 알림인 걸 바로 알게 — 로고를 흰 반투명 한 색으로 작게 (2026-12-08)
                    Center(
                      child: Image.asset(
                        'assets/branding/inapp_logo.png',
                        height: 20,
                        fit: BoxFit.contain,
                        color: Colors.white.withValues(alpha: 0.55),
                        colorBlendMode: BlendMode.srcIn,
                        errorBuilder: (_, _, _) => Text('tailog',
                            style: AppTextStyles.caption.copyWith(color: _dim)),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    Text(time,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.mono(64, FontWeight.w600)
                            .copyWith(color: Colors.white, letterSpacing: -1)),
                    const SizedBox(height: AppSpacing.xs),
                    Text('루틴 알림',
                        textAlign: TextAlign.center,
                        style: AppTextStyles.sub.copyWith(color: AppColors.brand300)),
                    const Spacer(),
                    Text(title,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.display.copyWith(color: Colors.white)),
                    if (body.isNotEmpty && body != title) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(body,
                          textAlign: TextAlign.center,
                          style: AppTextStyles.body.copyWith(color: _dim)),
                    ],
                    const Spacer(),
                    SizedBox(
                      height: 56,
                      child: ElevatedButton(
                        onPressed: () => _complete(routine),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.brand300,
                          foregroundColor: AppColors.brand900,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: AppRadius.brMd),
                        ),
                        child: Text('완료하러 가기',
                            style: AppTextStyles.button
                                .copyWith(color: AppColors.brand900)),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    // 미루기는 두지 않는다 (2026-12-08 사용자 결정 — 단순 알림일 뿐이다). 홈 루틴 카드엔 그대로 있다
                    _GhostButton(label: '끄기', onTap: _close),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GhostButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _GhostButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 56,
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            backgroundColor: _soft,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: AppRadius.brMd),
          ),
          child: Text(label,
              style: AppTextStyles.button.copyWith(color: Colors.white)),
        ),
      );
}
