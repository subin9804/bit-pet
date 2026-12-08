import 'package:flutter/material.dart';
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
import 'routine_postpone_sheet.dart';

/// 루틴 알람 화면 (2026-12-08).
///
/// 알림만으로는 "어디를 눌러야 꺼지는지" 모르겠다는 사용자 제보로 만든 화면.
/// 알림을 누르거나, 벨소리·진동 방식이면 잠금화면 위로 바로 뜬다(Android 전체화면 알림).
/// **이 화면이 열려 있는 동안만 울림이 이어지고, 어떤 식으로든 닫히면 멈춘다.**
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

  Future<void> _postpone(TodayRoutine routine) async {
    _stopRinging();
    final done = await showRoutinePostponeSheet(context, routine);
    if (done && mounted) _close();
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
    final pending =
        routine?.petStatuses.where((p) => !p.isCompleted).toList() ?? const [];

    return PopScope(
      onPopInvokedWithResult: (_, _) => _stopRinging(),
      child: Scaffold(
        backgroundColor: AppColors.brandAction,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl, AppSpacing.xxl, AppSpacing.xl, AppSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(time,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.mono(56, FontWeight.w700)
                        .copyWith(color: Colors.white)),
                const SizedBox(height: AppSpacing.xs),
                Text('루틴 알림',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.sub.copyWith(color: AppColors.brand100)),
                const Spacer(),
                Container(
                  width: 72,
                  height: 72,
                  alignment: Alignment.center,
                  margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.alarm, size: 36, color: Colors.white),
                ),
                Text(title,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.display.copyWith(color: Colors.white)),
                if (body.isNotEmpty && body != title) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(body,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.body.copyWith(color: AppColors.brand100)),
                ],
                if (pending.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final p in pending.take(8))
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: AppRadius.brPill,
                          ),
                          child: Text(p.petName,
                              style: AppTextStyles.caption
                                  .copyWith(color: Colors.white)),
                        ),
                      if (pending.length > 8)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text('외 ${pending.length - 8}마리',
                              style: AppTextStyles.caption
                                  .copyWith(color: AppColors.brand100)),
                        ),
                    ],
                  ),
                ],
                const Spacer(),
                SizedBox(
                  height: 56,
                  child: ElevatedButton(
                    onPressed: () => _complete(routine),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.brandAction,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: AppRadius.brMd),
                    ),
                    child: Text('완료하러 가기',
                        style: AppTextStyles.button
                            .copyWith(color: AppColors.brandAction)),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    if (routine != null && !routine.isAllCompleted) ...[
                      Expanded(
                        child: _GhostButton(
                            label: '미루기', onTap: () => _postpone(routine)),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    Expanded(child: _GhostButton(label: '끄기', onTap: _close)),
                  ],
                ),
              ],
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
            backgroundColor: Colors.white.withValues(alpha: 0.14),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: AppRadius.brMd),
          ),
          child: Text(label,
              style: AppTextStyles.button.copyWith(color: Colors.white)),
        ),
      );
}
