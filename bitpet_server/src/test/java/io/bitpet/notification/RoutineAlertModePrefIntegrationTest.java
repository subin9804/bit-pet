package io.bitpet.notification;

import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.service.AuthService;
import io.bitpet.notification.domain.DevicePlatform;
import io.bitpet.notification.domain.RoutineAlertMode;
import io.bitpet.notification.dto.DeviceTokenRegisterRequest;
import io.bitpet.notification.dto.NotificationPrefUpdateRequest;
import io.bitpet.notification.service.DeviceTokenService;
import io.bitpet.notification.service.NotificationPrefService;
import io.bitpet.support.IntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;

/** 루틴 알림 울림 방식 저장 (V3, 2026-12-03). 기본은 무음. */
class RoutineAlertModePrefIntegrationTest extends IntegrationTestBase {

    private static final AtomicInteger SEQ = new AtomicInteger();

    @Autowired private AuthService authService;
    @Autowired private NotificationPrefService prefService;
    @Autowired private DeviceTokenService deviceTokenService;

    @Test
    void 기본은_무음이고_바꾸면_다른_설정은_그대로다() {
        Long user = signup();
        assertThat(prefService.getPref(user).routineAlertMode()).isEqualTo(RoutineAlertMode.SILENT);
        assertThat(prefService.routineAlertMode(user)).isEqualTo(RoutineAlertMode.SILENT);

        prefService.updatePref(user, new NotificationPrefUpdateRequest(false, null, null, null, null));
        assertThat(prefService.routineAlertMode(user)).isEqualTo(RoutineAlertMode.SILENT);

        var after = prefService.updatePref(user,
                new NotificationPrefUpdateRequest(null, null, null, null, RoutineAlertMode.SOUND));
        assertThat(after.routineAlertMode()).isEqualTo(RoutineAlertMode.SOUND);
        assertThat(after.routine()).isFalse();
        assertThat(prefService.routineAlertMode(user)).isEqualTo(RoutineAlertMode.SOUND);
    }

    @Test
    void 기기는_새_앱으로_다시_등록하면_직접_그리기_가능으로_바뀐다() {
        Long user = signup();
        String token = "alert-token-" + SEQ.incrementAndGet();

        deviceTokenService.register(user, new DeviceTokenRegisterRequest(token, DevicePlatform.ANDROID, null, null));
        assertThat(deviceTokenService.findDevicesByUser(user)).singleElement()
                .satisfies(d -> assertThat(d.isAlertCapable()).isFalse());

        deviceTokenService.register(user, new DeviceTokenRegisterRequest(token, DevicePlatform.ANDROID, null, true));
        assertThat(deviceTokenService.findDevicesByUser(user)).singleElement()
                .satisfies(d -> assertThat(d.isAlertCapable()).isTrue());
    }

    private Long signup() {
        int n = SEQ.incrementAndGet();
        return authService.signup(new SignupRequest(
                "alert" + n + "@example.com", "Passw0rd!23", "alertuser" + n, null,
                true, true, true, null, false, null)).id();
    }
}
