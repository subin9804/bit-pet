package io.bitpet.notification.service;

import com.google.firebase.messaging.AndroidConfig;
import com.google.firebase.messaging.AndroidNotification;
import com.google.firebase.messaging.ApnsConfig;
import com.google.firebase.messaging.Aps;
import com.google.firebase.messaging.BatchResponse;
import com.google.firebase.messaging.FirebaseMessaging;
import com.google.firebase.messaging.FirebaseMessagingException;
import com.google.firebase.messaging.MessagingErrorCode;
import com.google.firebase.messaging.MulticastMessage;
import com.google.firebase.messaging.Notification;
import com.google.firebase.messaging.SendResponse;
import io.bitpet.common.config.FcmProperties;
import io.bitpet.notification.domain.NotificationLogDtl;
import io.bitpet.notification.domain.DeviceTokenRls;
import io.bitpet.notification.domain.NotificationType;
import io.bitpet.notification.domain.RoutineAlertMode;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * FCM 푸시 발송.
 *
 * <p>{@link FirebaseMessaging} 빈이 없으면(= 서비스 계정 키 미설정) 발송을 건너뛴다.
 * 알림 자체는 항상 notification_log_dtl 에 남으므로 앱 내 알림함은 정상 동작한다.
 */
@Slf4j
@Component
@RequiredArgsConstructor
public class FcmSender {

    private final ObjectProvider<FirebaseMessaging> firebaseMessagingProvider;
    private final DeviceTokenService deviceTokenService;
    private final FcmProperties fcmProperties;

    /**
     * 알림 로그 1건을 해당 유저의 모든 디바이스로 발송.
     *
     * @return 발송 성공 건수. 비활성화·토큰 없음·실패 시 0
     */
    public int send(NotificationLogDtl notificationLog) {
        return send(notificationLog, null);
    }

    /** @param postId 탭하면 열 게시글. 댓글 알림은 referenceId 가 commentId 라 호출부가 넘겨 준다 — 댓글은
     *               아직 커밋 전(알림은 REQUIRES_NEW)이라 여기서 다시 조회하면 안 보인다. */
    public int send(NotificationLogDtl notificationLog, Long postId) {
        return send(notificationLog, postId, null);
    }

    /**
     * @param alertMode 루틴 알림 울림 방식. null 이 아니면(= 루틴 알림) 그걸 지원하는 기기에는
     *                  <b>data-only</b> 로 보내 앱이 직접 알림을 그리게 한다 — 끌 때까지 반복은
     *                  OS 가 대신 띄우는 일반 푸시로는 만들 수 없다. 지원하지 않는 기기(구버전 앱·iOS)는
     *                  data-only 를 받으면 아무것도 안 뜨므로 예전 그대로 일반 푸시를 받는다.
     */
    public int send(NotificationLogDtl notificationLog, Long postId, RoutineAlertMode alertMode) {
        FirebaseMessaging messaging = firebaseMessagingProvider.getIfAvailable();
        if (messaging == null) {
            return 0;
        }

        List<DeviceTokenRls> devices = deviceTokenService.findDevicesByUser(notificationLog.getUserId());
        if (devices.isEmpty()) {
            return 0;
        }
        List<String> drawn = new ArrayList<>();
        List<String> plain = new ArrayList<>();
        for (DeviceTokenRls d : devices) {
            (alertMode != null && d.isAlertCapable() ? drawn : plain).add(d.getDeviceToken());
        }

        Map<String, String> data = buildData(notificationLog, postId);
        int sent = 0;
        if (!plain.isEmpty()) {
            sent += dispatch(messaging, notificationLog, plain, plainMessage(notificationLog, plain, data));
        }
        if (!drawn.isEmpty()) {
            Map<String, String> drawnData = new HashMap<>(data);
            drawnData.put("title", notificationLog.getTitle());
            drawnData.put("body", notificationLog.getBody());
            drawnData.put("alertMode", alertMode.name());
            sent += dispatch(messaging, notificationLog, drawn, MulticastMessage.builder()
                    .addAllTokens(drawn)
                    .putAllData(drawnData)
                    .setAndroidConfig(AndroidConfig.builder()
                            .setPriority(AndroidConfig.Priority.HIGH)
                            .build())
                    .build());
        }
        return sent;
    }

    private int dispatch(FirebaseMessaging messaging, NotificationLogDtl notificationLog,
                         List<String> tokens, MulticastMessage message) {
        try {
            BatchResponse response = messaging.sendEachForMulticast(message);
            cleanUpInvalidTokens(tokens, response);
            return response.getSuccessCount();
        } catch (FirebaseMessagingException e) {
            log.warn("[FCM] 발송 실패 (userId={}, notificationId={}): {}",
                    notificationLog.getUserId(), notificationLog.getId(), e.getMessage());
            return 0;
        }
    }

    /** OS 가 바로 띄우는 일반 푸시 */
    private MulticastMessage plainMessage(NotificationLogDtl notificationLog, List<String> tokens,
                                          Map<String, String> data) {
        return MulticastMessage.builder()
                .addAllTokens(tokens)
                .setNotification(Notification.builder()
                        .setTitle(notificationLog.getTitle())
                        .setBody(notificationLog.getBody())
                        .build())
                .putAllData(data)
                .setAndroidConfig(AndroidConfig.builder()
                        .setPriority(AndroidConfig.Priority.HIGH)
                        .setNotification(AndroidNotification.builder()
                                .setChannelId(fcmProperties.androidChannelId())
                                .setClickAction("FLUTTER_NOTIFICATION_CLICK")
                                .build())
                        .build())
                .setApnsConfig(ApnsConfig.builder()
                        .setAps(Aps.builder().setSound("default").build())
                        .build())
                .build();
    }

    /** 앱이 알림을 탭했을 때 어디로 보낼지 판단할 수 있도록 타입·참조 ID 를 data 로 함께 전달 */
    private Map<String, String> buildData(NotificationLogDtl notificationLog, Long postId) {
        Map<String, String> data = new HashMap<>();
        data.put("notificationId", String.valueOf(notificationLog.getId()));
        data.put("type", notificationLog.getNotificationType().name());
        putIfNotNull(data, "petId", notificationLog.getPetId());
        putIfNotNull(data, "routineId", notificationLog.getRoutineId());
        putIfNotNull(data, "referenceId", notificationLog.getReferenceId());
        putIfNotNull(data, "petCount", notificationLog.getPetCount());
        putIfNotNull(data, "postId", postId != null ? postId
                : notificationLog.getNotificationType() == NotificationType.COMMUNITY_LIKE
                        ? notificationLog.getReferenceId() : null);
        return data;
    }

    private void putIfNotNull(Map<String, String> data, String key, Object value) {
        if (value != null) {
            data.put(key, String.valueOf(value));
        }
    }

    /** UNREGISTERED / INVALID_ARGUMENT 응답 토큰은 더 이상 유효하지 않으므로 삭제 */
    private void cleanUpInvalidTokens(List<String> tokens, BatchResponse response) {
        List<SendResponse> responses = response.getResponses();
        List<String> invalid = new ArrayList<>();

        for (int i = 0; i < responses.size(); i++) {
            SendResponse each = responses.get(i);
            if (each.isSuccessful()) {
                continue;
            }
            FirebaseMessagingException error = each.getException();
            MessagingErrorCode code = error != null ? error.getMessagingErrorCode() : null;
            if (code == MessagingErrorCode.UNREGISTERED || code == MessagingErrorCode.INVALID_ARGUMENT) {
                invalid.add(tokens.get(i));
            }
        }

        deviceTokenService.deleteInvalidTokens(invalid);
    }
}
