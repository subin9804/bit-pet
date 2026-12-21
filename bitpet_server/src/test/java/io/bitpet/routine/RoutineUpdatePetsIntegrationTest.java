package io.bitpet.routine;

import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.service.AuthService;
import io.bitpet.common.exception.BusinessException;
import io.bitpet.pet.domain.PetGender;
import io.bitpet.pet.dto.PetCreateRequest;
import io.bitpet.pet.service.PetService;
import io.bitpet.routine.domain.RoutineType;
import io.bitpet.routine.dto.RoutineCreateRequest;
import io.bitpet.routine.dto.RoutineResponse;
import io.bitpet.routine.dto.RoutineUpdateRequest;
import io.bitpet.routine.service.RoutineService;
import io.bitpet.support.IntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * 루틴 수정으로 대상 개체를 바꾼다 (2026-12-22). 전엔 수정 요청에 petIds 필드가 없어
 * 앱이 보낸 개체 목록을 서버가 버렸다.
 */
class RoutineUpdatePetsIntegrationTest extends IntegrationTestBase {

    private static final AtomicInteger SEQ = new AtomicInteger();

    @Autowired private AuthService authService;
    @Autowired private PetService petService;
    @Autowired private RoutineService routineService;

    @Test
    void 수정에서_고른_개체로_연결이_바뀐다() {
        Long user = signup();
        Long a = createPet(user), b = createPet(user), c = createPet(user);
        RoutineResponse r = create(user, List.of(a, b));

        RoutineResponse updated = routineService.updateRoutine(user, r.id(), update(List.of(b, c)));

        assertThat(updated.petIds()).containsExactlyInAnyOrder(b, c);
        assertThat(routineService.listSubscribedPets(user, r.id())).containsExactlyInAnyOrder(b, c);
    }

    @Test
    void 개체_목록을_안_보내면_연결을_유지한다() {
        Long user = signup();
        Long a = createPet(user), b = createPet(user);
        RoutineResponse r = create(user, List.of(a, b));

        routineService.updateRoutine(user, r.id(), update(null));

        assertThat(routineService.listSubscribedPets(user, r.id())).containsExactlyInAnyOrder(a, b);
    }

    @Test
    void 빈_목록과_남의_개체는_거절하고_아무것도_안_바꾼다() {
        Long user = signup();
        Long other = signup();
        Long a = createPet(user);
        Long foreign = createPet(other);
        RoutineResponse r = create(user, List.of(a));

        assertThatThrownBy(() -> routineService.updateRoutine(user, r.id(), update(List.of())))
                .isInstanceOf(BusinessException.class);
        assertThatThrownBy(() -> routineService.updateRoutine(user, r.id(), update(List.of(foreign))))
                .isInstanceOf(BusinessException.class);

        assertThat(routineService.listSubscribedPets(user, r.id())).containsExactly(a);
    }

    private RoutineResponse create(Long user, List<Long> pets) {
        return routineService.createRoutine(user, new RoutineCreateRequest(
                RoutineType.CLEANING, "루틴", 3, null, false, pets, null, null, null, null, null, null));
    }

    private static RoutineUpdateRequest update(List<Long> pets) {
        return new RoutineUpdateRequest(RoutineType.CLEANING, "루틴", 3, null, false, null, null, null,
                null, null, null, null, pets);
    }

    private Long signup() {
        int n = SEQ.incrementAndGet();
        return authService.signup(new SignupRequest(
                "rtpets" + n + "@example.com", "Passw0rd!23", "rtpets" + n, null,
                true, true, true, null, false, null)).id();
    }

    private Long createPet(Long userId) {
        return petService.create(userId, new PetCreateRequest(
                "개체" + SEQ.incrementAndGet(), null, null, PetGender.MALE, null, null, null, null, null, null, null,
                120.0, null, null, null, null)).id();
    }
}
