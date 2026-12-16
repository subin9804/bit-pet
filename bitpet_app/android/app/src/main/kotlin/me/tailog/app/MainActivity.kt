package me.tailog.app

import io.flutter.embedding.android.FlutterActivity

/**
 * 루틴 알람 화면(잠금화면 전체화면 · showWhenLocked)은 2026-12-17 걷어냈다 — 루틴 알림은 일반 푸시 하나.
 * 폰을 쓰는 중엔 OS 가 배너를 몇 초 만에 접어(삼성·Android 15, 전체화면 권한 허용 상태에서도),
 * 배너를 놓친 사람에겐 이유 모를 반복 진동만 남았다.
 */
class MainActivity : FlutterActivity()
