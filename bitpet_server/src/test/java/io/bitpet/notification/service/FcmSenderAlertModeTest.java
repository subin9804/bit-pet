package io.bitpet.notification.service;

import com.google.firebase.messaging.BatchResponse;
import com.google.firebase.messaging.FirebaseMessaging;
import com.google.firebase.messaging.MulticastMessage;
import io.bitpet.common.config.FcmProperties;
import io.bitpet.notification.domain.DevicePlatform;
import io.bitpet.notification.domain.DeviceTokenRls;
import io.bitpet.notification.domain.NotificationLogDtl;
import io.bitpet.notification.domain.NotificationType;
import io.bitpet.notification.domain.RoutineAlertMode;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.beans.factory.ObjectProvider;

import java.lang.reflect.Field;
import java.util.List;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

/**
 * 루틴 알림 울림 방식 (V3, 2026-12-03). 직접 그릴 수 있는 기기에는 data-only + alertMode,
 * 구버전 앱·iOS 에는 예전 그대로 일반 푸시가 간다.
 */
class FcmSenderAlertModeTest {

    private final FirebaseMessaging messaging = mock(FirebaseMessaging.class);
    private final DeviceTokenService tokens = mock(DeviceTokenService.class);
    private final FcmSender sender;

    @SuppressWarnings("unchecked")
    FcmSenderAlertModeTest() throws Exception {
        ObjectProvider<FirebaseMessaging> provider = mock(ObjectProvider.class);
        when(provider.getIfAvailable()).thenReturn(messaging);
        BatchResponse ok = mock(BatchResponse.class);
        when(ok.getResponses()).thenReturn(List.of());
        when(messaging.sendEachForMulticast(any())).thenReturn(ok);
        sender = new FcmSender(provider, tokens, new FcmProperties(true, null, null, null));
    }

    @Test
    void 루틴_알림은_지원_기기엔_직접_그리게_구버전엔_일반_푸시로_간다() throws Exception {
        when(tokens.findDevicesByUser(1L)).thenReturn(List.of(
                device("new-app", true), device("old-app", false)));

        sender.send(log(NotificationType.ROUTINE_ALARM), null, RoutineAlertMode.VIBRATE);

        List<MulticastMessage> sent = captured(2);
        MulticastMessage plain = sent.stream().filter(m -> tokensOf(m).contains("old-app")).findFirst().orElseThrow();
        MulticastMessage drawn = sent.stream().filter(m -> tokensOf(m).contains("new-app")).findFirst().orElseThrow();

        assertThat(field(plain, "notification")).isNotNull();
        assertThat(dataOf(plain)).doesNotContainKey("alertMode");

        assertThat(field(drawn, "notification")).isNull();
        assertThat(dataOf(drawn))
                .containsEntry("alertMode", "VIBRATE")
                .containsEntry("title", "급여 시간")
                .containsEntry("type", "ROUTINE_ALARM");
    }

    @Test
    void 루틴_알림이_아니면_지원_기기에도_일반_푸시다() throws Exception {
        when(tokens.findDevicesByUser(1L)).thenReturn(List.of(device("new-app", true)));

        sender.send(log(NotificationType.COMMUNITY_LIKE), 9L);

        MulticastMessage only = captured(1).get(0);
        assertThat(field(only, "notification")).isNotNull();
        assertThat(dataOf(only)).doesNotContainKey("alertMode");
    }

    // -------------------------------------------------------------------------

    private List<MulticastMessage> captured(int n) throws Exception {
        ArgumentCaptor<MulticastMessage> c = ArgumentCaptor.forClass(MulticastMessage.class);
        verify(messaging, times(n)).sendEachForMulticast(c.capture());
        return c.getAllValues();
    }

    private static DeviceTokenRls device(String token, boolean capable) {
        return DeviceTokenRls.builder().userId(1L).deviceToken(token)
                .platform(DevicePlatform.ANDROID).alertCapable(capable).build();
    }

    private static NotificationLogDtl log(NotificationType type) {
        return NotificationLogDtl.builder().userId(1L).notificationType(type)
                .title("급여 시간").body("레오 외 2마리").build();
    }

    @SuppressWarnings("unchecked")
    private static List<String> tokensOf(MulticastMessage m) {
        return (List<String>) field(m, "tokens");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, String> dataOf(MulticastMessage m) {
        return (Map<String, String>) field(m, "data");
    }

    private static Object field(Object o, String name) {
        try {
            Field f = o.getClass().getDeclaredField(name);
            f.setAccessible(true);
            return f.get(o);
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
    }
}
