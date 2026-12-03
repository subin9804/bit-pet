package io.bitpet.notification.dto;

import io.bitpet.notification.domain.DevicePlatform;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

public record DeviceTokenRegisterRequest(
        @NotBlank @Size(max = 255) String deviceToken,
        @NotNull DevicePlatform platform,
        @Size(max = 255) String deviceInfo,
        /** 루틴 알림을 직접 그리는 앱 버전이면 true. 구버전 앱은 안 보낸다(null → false). */
        Boolean alertCapable
) {}
