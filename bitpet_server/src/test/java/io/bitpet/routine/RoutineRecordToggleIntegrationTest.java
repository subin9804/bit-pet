package io.bitpet.routine;

import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.service.AuthService;
import io.bitpet.pet.domain.PetGender;
import io.bitpet.pet.dto.PetCreateRequest;
import io.bitpet.pet.service.PetService;
import io.bitpet.routine.domain.RoutineLogStatus;
import io.bitpet.routine.domain.RoutineType;
import io.bitpet.routine.dto.RoutineCompleteBatchRequest;
import io.bitpet.routine.dto.RoutineCompleteIndividualRequest;
import io.bitpet.routine.dto.RoutineCreateRequest;
import io.bitpet.routine.dto.RoutineResponse;
import io.bitpet.routine.dto.RoutineUpdateRequest;
import io.bitpet.routine.service.RoutineService;
import io.bitpet.support.IntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;

import java.time.Instant;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * '기록 남기기' 스위치 (V4, 2026-12-04). 끈 루틴은 완료해도 오늘 할 일 체크(routine_log_dtl)만 남고
 * 급여·청소·메모 기록은 생기지 않는다 — 캘린더·타임라인은 dtl 만 읽으므로 어디에도 뜨지 않는다.
 */
class RoutineRecordToggleIntegrationTest extends IntegrationTestBase {

    private static final AtomicInteger SEQ = new AtomicInteger();
    // 오늘 할 일 판정을 거치므로 고정 날짜를 쓰면 다음 날부터 깨진다 — 지금 시각으로 완료한다
    private static final Instant AT = Instant.now().truncatedTo(java.time.temporal.ChronoUnit.SECONDS);

    @Autowired private AuthService authService;
    @Autowired private PetService petService;
    @Autowired private RoutineService routineService;
    @Autowired private JdbcTemplate jdbc;

    @Test
    void 따로_정하지_않으면_기록을_남긴다() {
        Long user = signup();
        Long pet = createPet(user);
        RoutineResponse r = create(user, RoutineType.CLEANING, List.of(pet), null);
        assertThat(r.recordEnabled()).isTrue();

        routineService.completeBatch(user, r.id(), new RoutineCompleteBatchRequest(AT, null, null, null, null));
        assertThat(count("cleaning_dtl", pet)).isEqualTo(1);
    }

    @Test
    void 끈_루틴은_완료해도_체크만_남고_기록은_없다() {
        Long user = signup();
        Long a = createPet(user);
        Long b = createPet(user);
        RoutineResponse cleaning = create(user, RoutineType.CLEANING, List.of(a, b), false);
        RoutineResponse feeding  = create(user, RoutineType.FEEDING,  List.of(a), false);
        RoutineResponse custom   = create(user, RoutineType.CUSTOM,   List.of(a), false);

        routineService.completeBatch(user, cleaning.id(), new RoutineCompleteBatchRequest(AT, null, null, null, null));
        routineService.completeIndividual(user, feeding.id(), new RoutineCompleteIndividualRequest(
                a, RoutineLogStatus.COMPLETED, AT, null, null, null, null));
        // 앱이 입력을 보내더라도 기록을 만들지 않는다
        routineService.completeIndividual(user, custom.id(), new RoutineCompleteIndividualRequest(
                a, RoutineLogStatus.COMPLETED, AT, null, null, null, "물그릇 확인"));

        assertThat(jdbc.queryForObject("SELECT COUNT(*) FROM routine_log_dtl WHERE pet_id IN (?, ?)",
                Integer.class, a, b)).isEqualTo(4);
        for (String t : List.of("cleaning_dtl", "feeding_dtl", "memo_dtl")) {
            assertThat(count(t, a)).as(t).isZero();
            assertThat(count(t, b)).as(t).isZero();
        }
        // 오늘 할 일에서는 완료로 보인다
        assertThat(routineService.getTodayRoutineStatus(user, cleaning.id()).completedPetCount()).isEqualTo(2);
        assertThat(routineService.getTodayRoutineStatus(user, cleaning.id()).recordEnabled()).isFalse();
    }

    @Test
    void 체중_루틴은_끌_수_없다() {
        Long user = signup();
        Long pet = createPet(user);
        RoutineResponse weight = create(user, RoutineType.WEIGHT, List.of(pet), false);
        assertThat(weight.recordEnabled()).isTrue();

        // 끈 메모 루틴을 체중으로 바꿔도 다시 켜진다
        RoutineResponse custom = create(user, RoutineType.CUSTOM, List.of(pet), false);
        RoutineResponse changed = routineService.updateRoutine(user, custom.id(),
                update(RoutineType.WEIGHT, false));
        assertThat(changed.recordEnabled()).isTrue();
    }

    @Test
    void 수정에서_값을_안_보내면_그대로_두고_보내면_바뀐다() {
        Long user = signup();
        Long pet = createPet(user);
        RoutineResponse r = create(user, RoutineType.CLEANING, List.of(pet), false);

        assertThat(routineService.updateRoutine(user, r.id(), update(RoutineType.CLEANING, null))
                .recordEnabled()).isFalse();
        assertThat(routineService.updateRoutine(user, r.id(), update(RoutineType.CLEANING, true))
                .recordEnabled()).isTrue();

        routineService.completeBatch(user, r.id(), new RoutineCompleteBatchRequest(AT, null, null, null, null));
        assertThat(count("cleaning_dtl", pet)).isEqualTo(1);
    }

    // -------------------------------------------------------------------------

    private RoutineResponse create(Long user, RoutineType type, List<Long> pets, Boolean recordEnabled) {
        return routineService.createRoutine(user, new RoutineCreateRequest(
                type, "루틴", 3, null, false, pets, null, null, null, null, null, recordEnabled));
    }

    private static RoutineUpdateRequest update(RoutineType type, Boolean recordEnabled) {
        return new RoutineUpdateRequest(type, "루틴", 3, null, false, null, null, null,
                null, null, null, recordEnabled, null);
    }

    private int count(String table, Long pet) {
        return jdbc.queryForObject("SELECT COUNT(*) FROM " + table + " WHERE pet_id = ?", Integer.class, pet);
    }

    private Long signup() {
        int n = SEQ.incrementAndGet();
        return authService.signup(new SignupRequest(
                "rectoggle" + n + "@example.com", "Passw0rd!23", "rectoggle" + n, null,
                true, true, true, null, false, null)).id();
    }

    private Long createPet(Long userId) {
        return petService.create(userId, new PetCreateRequest(
                "개체" + SEQ.incrementAndGet(), null, null, PetGender.MALE, null, null, null, null, null, null, null,
                120.0, null, null, null, null)).id();
    }
}
