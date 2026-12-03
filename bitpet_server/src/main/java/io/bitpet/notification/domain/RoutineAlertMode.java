package io.bitpet.notification.domain;

/**
 * 루틴 알림 울림 방식 (V3, 2026-12-03). 마이페이지 > 알림 설정.
 *
 * <p>소리·진동은 앱이 알림을 직접 그리면서 정한다 — 서버는 이 값을 푸시 data 의
 * {@code alertMode} 로 실어 보낼 뿐이다. 끌 때까지 반복은 일반 푸시로는 안 되기 때문이다.
 */
public enum RoutineAlertMode {
    /** 알람 소리 + 진동, 끌 때까지 반복 */
    SOUND,
    /** 진동만, 끌 때까지 반복 */
    VIBRATE,
    /** 화면에만. 기본값 */
    SILENT
}
