import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// MainActivity 의 `tailog/alarm` 채널 (Android 전용, 2026-12-08).
///
/// 루틴 알람으로 앱이 열릴 때만 잠금화면 위에 보이게 하고(showWhenLocked·turnScreenOn),
/// 알람 화면이 닫히면 되돌린다. 평소에도 켜 두면 잠긴 폰에서 앱 화면이 그대로 보인다.
class AlarmWindow {
  static const _ch = MethodChannel('tailog/alarm');

  /// 잠금화면 위 표시를 끈다. 알람 화면이 닫힐 때 부른다
  static Future<void> release() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('release');
    } catch (_) {}
  }

  /// 잠금을 풀어 달라고 요청하고 잠금화면 위 표시를 끈다 — 기록 화면은 잠금을 푼 뒤에 들어간다
  static Future<void> unlock() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('unlock');
    } catch (_) {}
  }

  /// 방금 알림으로 열린 게 **전체화면 알림이 저절로 띄운 것**인가 (잠겨 있었거나 화면이 꺼져 있었다).
  /// false 면 사용자가 알림을 누른 것이다. 한 번 읽으면 지워진다
  static Future<bool> takeFullScreenLaunch() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('takeFullScreenLaunch') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 전체화면 알림을 쓸 수 있는가. Android 14+ 에서만 false 가 될 수 있다
  static Future<bool> canUseFullScreen() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _ch.invokeMethod<bool>('canUseFullScreenIntent') ?? true;
    } catch (_) {
      return true;
    }
  }
}
