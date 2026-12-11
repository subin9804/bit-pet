package me.tailog.app

import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 루틴 알람(2026-12-08) — 벨소리·진동 알림은 전체화면 알림으로 잠금화면 위에 알람 화면을 띄운다.
 *
 * 잠금화면 위 표시(showWhenLocked·turnScreenOn)는 **전체화면 알림으로 저절로 열렸을 때만** 켠다.
 * 늘 켜 두면 잠긴 폰에서 누구나 앱을 볼 수 있다. 알람 화면이 닫히면 Dart 가 `release` 로 끈다.
 */
class MainActivity : FlutterActivity() {

    /**
     * 이번 실행이 **전체화면 알림으로 저절로** 열린 것인가 (2026-12-11).
     * 알림을 누른 것과 전체화면으로 뜬 것은 같은 인텐트라 그 자체로는 구분이 안 된다 — 열리는 순간
     * 폰이 잠겨 있었거나 화면이 꺼져 있었으면 전체화면이다(알림을 누를 땐 잠금이 먼저 풀린다).
     * 사용자 결정: 알림을 **누르면** 알람 방식이어도 알람 화면 없이 바로 앱으로 간다
     */
    private var fullScreenLaunch = false

    override fun onCreate(savedInstanceState: Bundle?) {
        markLaunch(intent)
        super.onCreate(savedInstanceState)
        applyAlarmWindow(intent)
    }

    override fun onNewIntent(intent: Intent) {
        markLaunch(intent)
        super.onNewIntent(intent)
        applyAlarmWindow(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tailog/alarm")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "release" -> { setOverLock(false); result.success(null) }
                    "unlock" -> { unlock(); result.success(null) }
                    "canUseFullScreenIntent" -> result.success(canUseFullScreenIntent())
                    // 한 번 읽으면 지운다 — 다음 알림 탭이 이전 실행 값을 물려받지 않게
                    "takeFullScreenLaunch" -> { result.success(fullScreenLaunch); fullScreenLaunch = false }
                    else -> result.notImplemented()
                }
            }
    }

    /** flutter_local_notifications 가 알림·전체화면 인텐트에 싣는 값 (action SELECT_NOTIFICATION, extra payload) */
    private fun isRingingAlarm(intent: Intent?): Boolean {
        if (intent?.action != "SELECT_NOTIFICATION") return false
        val payload = intent.getStringExtra("payload") ?: return false
        return payload.contains("\"alertMode\":\"SOUND\"") || payload.contains("\"alertMode\":\"VIBRATE\"")
    }

    /** 잠금 화면 위 표시를 켜기 전에 봐야 한다 — 켜고 나면 화면이 켜져 판정이 흐려진다 */
    private fun markLaunch(intent: Intent?) {
        if (!isRingingAlarm(intent)) { fullScreenLaunch = false; return }
        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        fullScreenLaunch = km.isKeyguardLocked || !pm.isInteractive
    }

    private fun applyAlarmWindow(intent: Intent?) {
        if (isRingingAlarm(intent) && fullScreenLaunch) setOverLock(true)
    }

    private fun setOverLock(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        } else {
            @Suppress("DEPRECATION")
            val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) window.addFlags(flags) else window.clearFlags(flags)
        }
    }

    /** '완료하러 가기' — 기록 화면은 잠금을 풀어야 들어간다. 풀든 말든 잠금화면 위 표시는 끈다 */
    private fun unlock() {
        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (!km.isKeyguardLocked) { setOverLock(false); return }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            km.requestDismissKeyguard(this, object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() = setOverLock(false)
                override fun onDismissCancelled() = setOverLock(false)
                override fun onDismissError() = setOverLock(false)
            })
        } else {
            setOverLock(false)
        }
    }

    private fun canUseFullScreenIntent(): Boolean {
        if (Build.VERSION.SDK_INT < 34) return true
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return nm.canUseFullScreenIntent()
    }
}
