package io.bitpet.routine.service;

import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.pet.domain.PetMst;
import io.bitpet.pet.repository.PetMstRepository;
import io.bitpet.pet.service.PetKeeperService;
import io.bitpet.photo.repository.PhotoDtlRepository;
import io.bitpet.storage.S3Service;
import io.bitpet.record.domain.CleaningDtl;
import io.bitpet.record.domain.CleaningType;
import io.bitpet.record.domain.FeedingDtl;
import io.bitpet.record.domain.WeightDtl;
import io.bitpet.record.domain.WeightSource;
import io.bitpet.record.memo.domain.MemoDtl;
import io.bitpet.record.memo.repository.MemoDtlRepository;
import io.bitpet.record.repository.CleaningDtlRepository;
import io.bitpet.record.repository.FeedingDtlRepository;
import io.bitpet.record.repository.WeightDtlRepository;
import io.bitpet.routine.domain.RoutineCycleMode;
import io.bitpet.routine.domain.RoutineLogDtl;
import io.bitpet.routine.domain.RoutineLogStatus;
import io.bitpet.routine.domain.RoutineMst;
import io.bitpet.routine.domain.RoutinePetRls;
import io.bitpet.routine.domain.RoutineType;
import io.bitpet.routine.dto.RoutineCompleteBatchRequest;
import io.bitpet.routine.dto.RoutineCompleteIndividualRequest;
import io.bitpet.routine.dto.FeedItemRequest;
import io.bitpet.routine.dto.FeedItemResponse;
import io.bitpet.routine.dto.RoutineCreateRequest;
import io.bitpet.routine.dto.RoutineLogResponse;
import io.bitpet.routine.dto.RoutineResponse;
import io.bitpet.routine.dto.TodayRoutineResponse;
import io.bitpet.routine.dto.RoutineUpdateRequest;
import io.bitpet.routine.repository.RoutineLogDtlRepository;
import io.bitpet.routine.repository.RoutineMstRepository;
import io.bitpet.routine.repository.RoutinePetRlsRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class RoutineService {

    private final RoutineMstRepository routineRepository;
    private final RoutinePetRlsRepository routinePetRepository;
    private final RoutineLogDtlRepository routineLogRepository;
    private final PetMstRepository petRepository;
    private final FeedingDtlRepository feedingRepository;
    private final WeightDtlRepository weightRepository;
    private final CleaningDtlRepository cleaningRepository;
    private final MemoDtlRepository memoRepository;
    private final PetKeeperService petKeeper;
    private final RoutineMaintenanceService routineMaintenance;
    private final PhotoDtlRepository photoRepository;
    private final S3Service s3Service;

    /** 개체 대표 사진 id → 표시용 URL (없으면 null) */
    private String resolvePetImageUrl(PetMst pet) {
        if (pet == null || pet.getProfilePhotoId() == null) return null;
        return photoRepository.findById(pet.getProfilePhotoId())
                .map(p -> s3Service.resolveUrl(p.displayKey()))
                .orElse(null);
    }

    // -------------------------------------------------------------------------
    // Routine CRUD (생성자 개인 소유 — 본인이 만든 루틴만 조회·수정 가능)
    // -------------------------------------------------------------------------

    @Transactional(readOnly = true)
    public List<RoutineResponse> listRoutines(Long userId) {
        LocalDate today = LocalDate.now(SEOUL);
        List<RoutineMst> routines = loadRoutines(userId);
        catchUpOverdue(routines, today);
        return routines.stream().map(r -> {
            List<Long> petIds = routinePetRepository.findPetIdsByRoutineId(r.getId());
            return RoutineResponse.from(r, petIds);
        }).toList();
    }

    @Transactional(readOnly = true)
    public RoutineResponse getRoutine(Long userId, Long routineId) {
        RoutineMst routine = findAccessibleRoutine(userId, routineId);
        catchUpOverdue(List.of(routine), LocalDate.now(SEOUL));
        List<Long> petIds = routinePetRepository.findPetIdsByRoutineId(routineId);
        return RoutineResponse.from(routine, petIds);
    }

    /**
     * 예정일이 지난 미완료 루틴을 오늘 이후가 될 때까지 다음 주기로 전진.
     * 자정 배치(rollOverPastDueRoutines)가 서버 다운 등으로 미실행돼도 조회 시점에 자가 치유.
     *
     * <p><b>호출부는 반드시 {@code readOnly = true} 트랜잭션이어야 한다.</b> 여기서 바뀐 값은
     * 응답을 만드는 데만 쓰고 DB 에는 내보내지 않는다 — readOnly 면 Hibernate 가 플러시를
     * 막아서(FlushMode.MANUAL) 이 수정이 UPDATE 로 나가지 않는다. 영속화는 자정 배치의 몫이다.
     *
     * <p>쓰기 트랜잭션에서 부르면 조회 요청마다 같은 {@code routine_mst} 행에 UPDATE 가 나가고,
     * 루틴 탭이 여러 조회를 동시에 때리는 순간 행 락을 서로 기다린다. 실제로 그렇게 돌고 있었다.
     */
    private void catchUpOverdue(List<RoutineMst> routines, LocalDate today) {
        routines.forEach(r -> {
            if (r.getNextDueAt() != null && r.getNextDueAt().isBefore(today)) {
                r.advanceDueDate();
            }
        });
    }

    private static final ZoneId SEOUL = ZoneId.of("Asia/Seoul");

    @Transactional
    public RoutineResponse createRoutine(Long userId, RoutineCreateRequest req) {
        RoutineCycleMode mode = req.cycleMode() != null ? req.cycleMode() : RoutineCycleMode.INTERVAL;
        validateCycle(mode, req.daysOfWeek(), req.daysOfMonth());
        int cycleDays = normalizedCycleDays(mode, req.cycleDays());
        LocalDate nextDueAt;
        if (req.startAt() != null) {
            nextDueAt = req.startAt().atZone(SEOUL).toLocalDate();
        } else if (mode == RoutineCycleMode.INTERVAL) {
            nextDueAt = LocalDate.now(SEOUL).plusDays(cycleDays);
        } else {
            nextDueAt = LocalDate.now(SEOUL);   // 아래 changeCycle 이 오늘 이후 첫 해당일로 맞춘다
        }

        RoutineMst saved = routineRepository.save(RoutineMst.builder()
                .userId(userId)
                .routineType(req.routineType())
                .title(req.title())
                .cycleDays(cycleDays)
                .alarmTime(req.alarmTime())
                .alarmEnabled(req.alarmEnabled())
                .startDate(nextDueAt)   // 시작일 = 사용자가 고른 날 (간격 모드는 첫 예정일과 같다)
                .nextDueAt(nextDueAt)
                .memo(req.memo())
                .build());
        // 요일·날짜 모드면 시작일 이후 첫 해당일로 예정일을 맞춘다 (시작일 자체는 사용자가 고른 날 그대로)
        saved.changeCycle(mode, cycleDays, req.daysOfWeek(), req.daysOfMonth());
        saved.changeRecordEnabled(req.recordEnabled());

        List<Long> petIds = new ArrayList<>();
        if (req.petIds() != null) {
            for (Long petId : req.petIds()) {
                verifyPetAccessible(userId, petId);
                routinePetRepository.save(RoutinePetRls.builder()
                        .routineId(saved.getId())
                        .petId(petId)
                        .build());
                petIds.add(petId);
            }
        }
        return RoutineResponse.from(saved, petIds);
    }

    @Transactional
    public RoutineResponse updateRoutine(Long userId, Long routineId, RoutineUpdateRequest req) {
        RoutineMst routine = findAccessibleRoutine(userId, routineId);
        routine.update(req.routineType(), req.title(), req.cycleDays(),
                req.alarmTime(), req.alarmEnabled(), req.active(), req.memo());
        // 종류를 체중으로 바꾼 경우에도 여기서 다시 켜진다
        routine.changeRecordEnabled(req.recordEnabled());
        // 반복 방식이 오면 바꾸고(실제로 바뀐 경우에만 예정일 재계산), 안 오면 지금 방식을 유지한다
        if (req.cycleMode() != null) {
            validateCycle(req.cycleMode(), req.daysOfWeek(), req.daysOfMonth());
            routine.changeCycle(req.cycleMode(), normalizedCycleDays(req.cycleMode(), req.cycleDays()),
                    req.daysOfWeek(), req.daysOfMonth());
        } else if (routine.getCycleMode() != RoutineCycleMode.INTERVAL) {
            // 방식을 모르는 호출(활성 토글 등)이 보낸 cycleDays 가 요일·날짜 루틴의 주기 길이를 흔들지 않게
            routine.changeCycle(routine.getCycleMode(), normalizedCycleDays(routine.getCycleMode(), req.cycleDays()),
                    routine.getCycleDaysOfWeek(), routine.getCycleDaysOfMonth());
        }
        // 시작일을 바꿨으면 다음 예정일도 함께 옮긴다. 생성과 같은 변환을 쓴다.
        if (req.startAt() != null) {
            routine.reschedule(req.startAt().atZone(SEOUL).toLocalDate());
        }
        if (req.petIds() != null) {
            syncPets(userId, routineId, req.petIds());
        }
        List<Long> petIds = routinePetRepository.findPetIdsByRoutineId(routineId);
        return RoutineResponse.from(routine, petIds);
    }

    /**
     * 수정 화면에서 고른 대상 개체로 연결을 맞춘다. 빠진 개체는 끊고 새 개체는 잇는다.
     * 활성 상태는 연결이 0 ↔ 1 이상으로 바뀔 때만 다시 계산한다 — 사용자가 꺼 둔 루틴을
     * 개체 하나 바꿨다고 다시 켜지 않게.
     */
    private void syncPets(Long userId, Long routineId, List<Long> requested) {
        java.util.LinkedHashSet<Long> wanted = new java.util.LinkedHashSet<>(requested);
        wanted.remove(null);
        if (wanted.isEmpty()) {
            throw new BusinessException(ErrorCode.INVALID_INPUT, "대상 개체를 하나 이상 골라 주세요");
        }
        List<Long> current = routinePetRepository.findPetIdsByRoutineId(routineId);
        boolean wasEmpty = current.isEmpty();
        for (Long petId : current) {
            if (!wanted.contains(petId)) {
                routinePetRepository.deleteByRoutineIdAndPetId(routineId, petId);
            }
        }
        for (Long petId : wanted) {
            if (!current.contains(petId)) {
                verifyPetAccessible(userId, petId);
                routinePetRepository.save(RoutinePetRls.builder()
                        .routineId(routineId)
                        .petId(petId)
                        .build());
            }
        }
        if (wasEmpty) {
            routineMaintenance.refreshActive(routineId);
        }
    }

    /** 요일·날짜 모드는 선택이 하나 이상이고 범위 안이어야 한다 (DB CHECK 와 같은 규칙을 400 으로 먼저 알린다) */
    private static void validateCycle(RoutineCycleMode mode, List<Integer> daysOfWeek, List<Integer> daysOfMonth) {
        if (mode == RoutineCycleMode.WEEKDAY) {
            if (daysOfWeek == null || daysOfWeek.isEmpty()
                    || daysOfWeek.stream().anyMatch(d -> d == null || d < 1 || d > 7)) {
                throw new BusinessException(ErrorCode.INVALID_INPUT, "요일을 하나 이상 골라 주세요 (1=월 … 7=일)");
            }
        } else if (mode == RoutineCycleMode.MONTHDAY) {
            if (daysOfMonth == null || daysOfMonth.isEmpty()
                    || daysOfMonth.stream().anyMatch(d -> d == null || d < 1 || d > RoutineMst.LAST_DAY_OF_MONTH)) {
                throw new BusinessException(ErrorCode.INVALID_INPUT, "날짜를 하나 이상 골라 주세요 (1~31, 32=말일)");
            }
        }
    }

    /**
     * 요일·날짜 모드의 cycleDays 는 서버가 정한다 — 미루기 프리셋의 '한 주기' 길이(주 7 / 월 30)로만 쓰인다.
     * 앱이 보낸 값을 믿으면 예전처럼 1(=매일)이 들어와 목록·미루기 문구가 틀어진다.
     */
    private static int normalizedCycleDays(RoutineCycleMode mode, int requested) {
        return switch (mode) {
            case WEEKDAY  -> 7;
            case MONTHDAY -> 30;
            case INTERVAL -> requested;
        };
    }

    @Transactional
    public void deleteRoutine(Long userId, Long routineId) {
        RoutineMst routine = findAccessibleRoutine(userId, routineId);
        // soft delete — hard delete 시 routine_log_dtl FK(CASCADE)가 실행 기록을 함께 지움
        routine.softDelete();
    }

    /**
     * 미루기 — 다음 예정일을 사용자가 고른 날짜로 옮긴다.
     * ⚠️ 루틴 단위 동작: 연결된 모든 개체의 예정일이 함께 밀린다 (앱에서 사전 고지).
     * 완료 기록은 남기지 않는다 — 실행이 아니라 알림 일정 변경이다.
     */
    @Transactional
    public RoutineResponse postponeRoutine(Long userId, Long routineId, LocalDate newDueDate) {
        RoutineMst routine = findAccessibleRoutine(userId, routineId);
        LocalDate today = LocalDate.now(SEOUL);
        if (newDueDate == null || !newDueDate.isAfter(today)) {
            throw new BusinessException(ErrorCode.ROUTINE_POSTPONE_DATE_INVALID);
        }
        routine.postpone(newDueDate, Instant.now());
        List<Long> petIds = routinePetRepository.findPetIdsByRoutineId(routineId);
        return RoutineResponse.from(routine, petIds);
    }

    /**
     * 미루기 취소 — 직전 예정일로 되돌린다. 미루기와 마찬가지로 <b>루틴 단위</b>다.
     * 되돌릴 수 있는 건 마지막 1회뿐이고, 되돌릴 게 없으면 409 로 알린다
     * (조용히 성공시키면 앱이 "되돌렸다"고 말해놓고 아무것도 안 바뀐다).
     */
    @Transactional
    public RoutineResponse cancelPostpone(Long userId, Long routineId) {
        RoutineMst routine = findAccessibleRoutine(userId, routineId);
        if (routine.isPostponeExpired()) {
            throw new BusinessException(ErrorCode.ROUTINE_POSTPONE_EXPIRED);
        }
        if (!routine.cancelPostpone()) {
            throw new BusinessException(ErrorCode.ROUTINE_NOT_POSTPONED);
        }
        List<Long> petIds = routinePetRepository.findPetIdsByRoutineId(routineId);
        return RoutineResponse.from(routine, petIds);
    }

    // -------------------------------------------------------------------------
    // Pet subscription (routine_pet_rls)
    // -------------------------------------------------------------------------

    @Transactional
    public void subscribePet(Long userId, Long routineId, Long petId) {
        findAccessibleRoutine(userId, routineId);
        verifyPetAccessible(userId, petId);
        if (!routinePetRepository.existsByRoutineIdAndPetId(routineId, petId)) {
            routinePetRepository.save(RoutinePetRls.builder()
                    .routineId(routineId)
                    .petId(petId)
                    .build());
        }
        // 연결된 '내' 개체가 생겼으므로 활성 재계산 (0→1이면 활성화)
        routineMaintenance.refreshActive(routineId);
    }

    @Transactional
    public void unsubscribePet(Long userId, Long routineId, Long petId) {
        findAccessibleRoutine(userId, routineId);
        routinePetRepository.deleteByRoutineIdAndPetId(routineId, petId);
        // 연결이 0개가 되면 비활성화
        routineMaintenance.refreshActive(routineId);
    }

    public List<Long> listSubscribedPets(Long userId, Long routineId) {
        findAccessibleRoutine(userId, routineId);
        return routinePetRepository.findPetIdsByRoutineId(routineId);
    }

    // -------------------------------------------------------------------------
    // Today's routines — completion status per pet
    // -------------------------------------------------------------------------

    @Transactional(readOnly = true)
    public List<TodayRoutineResponse> listTodayRoutines(Long userId) {
        LocalDate today = LocalDate.now(SEOUL);
        Instant[] todayRange = todayRange(today);
        List<RoutineMst> routines = loadActiveRoutines(userId);
        // 자정 스케줄러가 미실행된 경우 즉석 catchup
        catchUpOverdue(routines, today);
        return routines.stream()
                .filter(r -> r.getNextDueAt() != null && isDueOrCompletedToday(r, today))
                .map(r -> {
                    List<Long> petIds = routinePetRepository.findPetIdsByRoutineId(r.getId());
                    return TodayRoutineResponse.from(r, buildPetTodayStatuses(r.getId(), petIds, todayRange[0], todayRange[1]));
                }).toList();
    }

    /** 오늘 예정(nextDueAt == today) 또는 오늘 완료(lastExecutedAt == today) */
    private static boolean isDueOrCompletedToday(RoutineMst r, LocalDate today) {
        boolean dueToday       = today.equals(r.getNextDueAt());
        boolean completedToday = today.equals(r.getLastExecutedAt());
        return dueToday || completedToday;
    }

    public TodayRoutineResponse getTodayRoutineStatus(Long userId, Long routineId) {
        RoutineMst routine = findAccessibleRoutine(userId, routineId);
        LocalDate today = LocalDate.now(SEOUL);
        Instant[] todayRange = todayRange(today);
        List<Long> petIds = routinePetRepository.findPetIdsByRoutineId(routineId);
        return TodayRoutineResponse.from(routine, buildPetTodayStatuses(routineId, petIds, todayRange[0], todayRange[1]));
    }

    private List<TodayRoutineResponse.PetTodayStatus> buildPetTodayStatuses(Long routineId, List<Long> petIds,
                                                                              Instant from, Instant to) {
        if (petIds.isEmpty()) return List.of();
        List<RoutineLogDtl> todayLogs = routineLogRepository.findTodayCompletedLogs(routineId, petIds, from, to);
        Map<Long, RoutineLogDtl> logByPetId = todayLogs.stream()
                .collect(Collectors.toMap(RoutineLogDtl::getPetId, l -> l, (a, b) -> a));
        return petIds.stream().map(petId -> {
            PetMst pet = petRepository.findById(petId).orElse(null);
            String petName     = pet != null ? pet.getName() : "";
            String speciesName = (pet != null && pet.getSpecies() != null)
                    ? pet.getSpecies().getNameKo() : "";
            String colorCode   = pet != null ? pet.getColorCode() : null;
            RoutineLogDtl log  = logByPetId.get(petId);
            return new TodayRoutineResponse.PetTodayStatus(
                    petId, petName, speciesName, colorCode,
                    resolvePetImageUrl(pet),
                    log != null,
                    log != null ? log.getId() : null
            );
        }).toList();
    }

    private static Instant[] todayRange(LocalDate today) {
        Instant from = today.atStartOfDay(SEOUL).toInstant();
        Instant to   = today.plusDays(1).atStartOfDay(SEOUL).toInstant();
        return new Instant[]{from, to};
    }

    // -------------------------------------------------------------------------
    // Pet view: routines with subscription status
    // -------------------------------------------------------------------------

    @Transactional(readOnly = true)
    public List<RoutineWithSubscriptionResponse> listRoutinesForPet(Long userId, Long petId) {
        verifyPetAccessible(userId, petId);
        LocalDate today = LocalDate.now(SEOUL);
        Instant[] todayRange = todayRange(today);
        List<RoutineMst> routines = loadActiveRoutines(userId);
        catchUpOverdue(routines, today);
        return routines.stream()
                .filter(r -> routinePetRepository.existsByRoutineIdAndPetId(r.getId(), petId))
                .map(r -> {
                    List<Long> petIds = routinePetRepository.findPetIdsByRoutineId(r.getId());
                    List<RoutineLogDtl> todayLogs = routineLogRepository.findTodayLogs(
                            r.getId(), petId, todayRange[0], todayRange[1]);
                    RoutineLogDtl todayLog = todayLogs.stream().findFirst().orElse(null);
                    return new RoutineWithSubscriptionResponse(
                            RoutineResponse.from(r, petIds),
                            true,
                            todayLog != null,
                            todayLog != null ? todayLog.getId() : null
                    );
                }).toList();
    }

    public record RoutineWithSubscriptionResponse(
            RoutineResponse routine,
            boolean subscribed,
            boolean todayCompleted,
            Long todayLogId
    ) {}

    // -------------------------------------------------------------------------
    // Routine completion — batch (all pets, same data)
    // -------------------------------------------------------------------------

    @Transactional
    public List<RoutineLogResponse> completeBatch(Long userId, Long routineId,
                                                   RoutineCompleteBatchRequest req) {
        RoutineMst routine = findAccessibleRoutine(userId, routineId);
        List<Long> petIds = routinePetRepository.findPetIdsByRoutineId(routineId);
        if (petIds.isEmpty()) {
            throw new BusinessException(ErrorCode.ROUTINE_NO_PETS);
        }

        Instant executedAt = req.executedAt() != null ? req.executedAt() : Instant.now();
        List<RoutineLogResponse> logs = new ArrayList<>();

        for (Long petId : petIds) {
            RoutineLogResponse log = saveSingleLog(routine, petId,
                    RoutineLogStatus.COMPLETED, executedAt, req);
            logs.add(log);
        }
        routine.markExecuted(executedAt);
        return logs;
    }

    // -------------------------------------------------------------------------
    // Routine completion — individual pet
    // -------------------------------------------------------------------------

    @Transactional
    public RoutineLogResponse completeIndividual(Long userId, Long routineId,
                                                  RoutineCompleteIndividualRequest req) {
        RoutineMst routine = findAccessibleRoutine(userId, routineId);
        verifyPetAccessible(userId, req.petId());

        Instant executedAt = req.executedAt() != null ? req.executedAt() : Instant.now();

        if (req.status() == RoutineLogStatus.REFUSED) {
            // 미완료 — '이 개체 완료'는 안 눌렀지만 유저가 입력한 내용(급여·체중·메모 등)은 모두 저장.
            // 입력한 게 하나도 없으면 남길 것이 없으므로 기록하지 않는다.
            boolean hasData = (req.memo() != null && !req.memo().isBlank())
                    || (req.feedItems() != null && !req.feedItems().isEmpty())
                    || req.weightG() != null
                    || req.cleaningType() != null;
            if (!hasData) return null;
            RoutineCompleteBatchRequest refusedReq = new RoutineCompleteBatchRequest(
                    executedAt, req.feedItems(), req.cleaningType(), req.weightG(), req.memo()
            );
            return saveSingleLog(routine, req.petId(),
                    RoutineLogStatus.REFUSED, executedAt, refusedReq);
        }

        RoutineCompleteBatchRequest batchReq = new RoutineCompleteBatchRequest(
                executedAt, req.feedItems(), req.cleaningType(), req.weightG(), req.memo()
        );
        return saveSingleLog(routine, req.petId(),
                RoutineLogStatus.COMPLETED, executedAt, batchReq);
    }

    // -------------------------------------------------------------------------
    // Routine logs
    // -------------------------------------------------------------------------

    public List<RoutineLogResponse> listLogs(Long userId, Long routineId) {
        findAccessibleRoutine(userId, routineId);
        List<RoutineLogDtl> logs = routineLogRepository.findAllByRoutineId(routineId);
        if (logs.isEmpty()) return List.of();

        List<Long> logIds = logs.stream().map(RoutineLogDtl::getId).toList();

        // 로그별 급여 항목·메모·체중 (routine_log_id 로 연결된 dtl 에서 파생)
        Map<Long, List<FeedItemResponse>> feedByLog = new HashMap<>();
        Map<Long, String> memoByLog = new HashMap<>();
        Map<Long, java.math.BigDecimal> weightByLog = new HashMap<>();
        for (FeedingDtl d : feedingRepository.findByRoutineLogIdIn(logIds)) {
            feedByLog.computeIfAbsent(d.getRoutineLogId(), k -> new ArrayList<>())
                    .add(FeedItemResponse.from(d));
            if (d.getMemo() != null) memoByLog.putIfAbsent(d.getRoutineLogId(), d.getMemo());
        }
        for (WeightDtl d : weightRepository.findByRoutineLogIdIn(logIds)) {
            weightByLog.putIfAbsent(d.getRoutineLogId(), d.getWeightG());
            if (d.getMemo() != null) memoByLog.putIfAbsent(d.getRoutineLogId(), d.getMemo());
        }
        for (CleaningDtl d : cleaningRepository.findByRoutineLogIdIn(logIds)) {
            if (d.getMemo() != null) memoByLog.putIfAbsent(d.getRoutineLogId(), d.getMemo());
        }
        // 미완료·커스텀 메모는 memo_dtl 에 저장됨
        for (MemoDtl d : memoRepository.findByRoutineLogIdIn(logIds)) {
            // 빈 content 는 "메모 미입력" 이므로 루틴 탭에 메모로 띄우지 않는다
            if (d.getContent() == null || d.getContent().isBlank()) continue;
            memoByLog.putIfAbsent(d.getRoutineLogId(), d.getContent());
        }

        return logs.stream()
                .map(l -> RoutineLogResponse.from(l, memoByLog.get(l.getId()),
                        weightByLog.get(l.getId()),
                        feedByLog.getOrDefault(l.getId(), List.of())))
                .toList();
    }

    @Transactional
    public void deleteLog(Long userId, Long logId) {
        RoutineLogDtl log = routineLogRepository.findById(logId)
                .orElseThrow(() -> new BusinessException(ErrorCode.ROUTINE_LOG_NOT_FOUND));
        findAccessibleRoutine(userId, log.getRoutineId());
        // 이 로그에 연결된 짝 기록(급여·체중·청소·메모)도 함께 정리 —
        // 취소 시 기록이 남거나 재저장 시 중복되는 것을 방지
        deletePairedDtl(logId);
        routineLogRepository.delete(log);
    }

    /** routine_log_id 로 연결된 도메인 기록을 soft delete */
    private void deletePairedDtl(Long logId) {
        feedingRepository.findByRoutineLogId(logId).forEach(FeedingDtl::softDelete);
        weightRepository.findByRoutineLogId(logId).forEach(WeightDtl::softDelete);
        cleaningRepository.findByRoutineLogId(logId).forEach(CleaningDtl::softDelete);
        memoRepository.findByRoutineLogId(logId).forEach(MemoDtl::softDelete);
    }

    // -------------------------------------------------------------------------
    // Internal helpers — 생성자 개인 소유 기반 조회·접근제어
    // -------------------------------------------------------------------------

    /** 본인이 만든 루틴 전체 */
    private List<RoutineMst> loadRoutines(Long userId) {
        return routineRepository.findAllByUserIdOrderByCreatedAtDesc(userId);
    }

    /** loadRoutines 의 active=true 버전 */
    private List<RoutineMst> loadActiveRoutines(Long userId) {
        return routineRepository.findAllByUserIdAndActiveOrderByCreatedAtDesc(userId, true);
    }

    /** 접근 가능한 루틴 조회 — 생성자 본인만 */
    private RoutineMst findAccessibleRoutine(Long userId, Long routineId) {
        RoutineMst routine = routineRepository.findById(routineId)
                .orElseThrow(() -> new BusinessException(ErrorCode.ROUTINE_NOT_FOUND));
        if (!routine.getUserId().equals(userId)) {
            throw new BusinessException(ErrorCode.ROUTINE_ACCESS_DENIED);
        }
        return routine;
    }

    /** 접근 가능한 개체인지 검증 — 공유 개체 포함, 사육자(OWNER/KEEPER)면 루틴 적용 가능 */
    private void verifyPetAccessible(Long userId, Long petId) {
        petKeeper.assertKeeper(userId, petId);
    }

    private RoutineLogResponse saveSingleLog(RoutineMst routine, Long petId,
                                              RoutineLogStatus status,
                                              Instant executedAt, RoutineCompleteBatchRequest req) {
        // 체중 실측값은 '완료(COMPLETED)'에서만 필수. 미완료는 값 없으면 체중 기록만 생략.
        if (status == RoutineLogStatus.COMPLETED
                && routine.getRoutineType() == RoutineType.WEIGHT && req.weightG() == null) {
            throw new BusinessException(ErrorCode.ROUTINE_WEIGHT_REQUIRED);
        }

        final Long userId = routine.getUserId();
        final String memo = (req.memo() != null && !req.memo().isBlank()) ? req.memo() : null;

        // 1) 로그를 먼저 저장해 dtl 이 참조할 id 확보 (memo 는 dtl 에 저장)
        RoutineLogDtl log = routineLogRepository.save(RoutineLogDtl.builder()
                .routineId(routine.getId())
                .petId(petId)
                .createdByUserId(userId)
                .status(status)
                .executedAt(executedAt)
                .build());
        Long logId = log.getId();

        // '기록 남기기'를 끈 루틴 — 체크만 남기고 급여·청소·메모 기록은 만들지 않는다.
        // 캘린더·타임라인은 dtl 만 읽으므로 여기서 멈추면 어디에도 뜨지 않는다.
        // (체중 루틴은 엔티티가 항상 켜 두므로 여기 오지 않는다)
        if (!routine.isRecordEnabled()) {
            return RoutineLogResponse.from(log, null, null, List.of());
        }

        List<FeedItemResponse> feedItems = List.of();
        boolean memoStored = false; // 메모를 담은 dtl 이 생성됐는지

        switch (routine.getRoutineType()) {
            case FEEDING -> {
                List<FeedItemRequest> given = req.feedItems() != null ? req.feedItems() : List.of();
                // 먹이를 하나도 적지 않고 '완료'만 눌러도 **급여 기록은 남는다.**
                // 루틴은 할 일을 챙기는 도구일 뿐이고, 수행했다는 사실 자체가 기록이다.
                // 예전엔 이 반복문이 한 바퀴도 안 돌아 feeding_dtl 이 아예 안 생겼고,
                // 그 결과 기록 화면에서 사라지고 수정·삭제도 할 수 없었다.
                //
                // 빈 항목은 food_type='' 로 저장된다 — "뭘 줬는지 아직 안 적음" 이고
                // 거식(refused_yn='Y', food_type IS NULL) 과는 다른 상태다.
                // (DB CHECK ck_feeding_dtl_food_type_by_refused 는 NOT NULL 만 보므로 통과)
                //
                // ⚠️ 빈 행 보충은 **완료(COMPLETED)에서만** 한다. 미완료(REFUSED)는
                // 수행하지 않은 것이므로 입력한 내용이 없으면 남길 기록도 없다.
                List<FeedItemRequest> items = !given.isEmpty()
                        ? given
                        : status == RoutineLogStatus.COMPLETED
                            ? List.of(new FeedItemRequest(null, null, null, null, null, null))
                            : List.<FeedItemRequest>of();
                List<FeedItemResponse> saved = new ArrayList<>();
                for (FeedItemRequest item : items) {
                    FeedingDtl d = feedingRepository.save(FeedingDtl.builder()
                            .petId(petId)
                            .routineId(routine.getId())
                            .routineLogId(logId)
                            .createdByUserId(userId)
                            .refused(item.isRefused())
                            // 거식이면 엔티티가 먹이 정보를 비운다 — 여기서 넘겨도 무시된다
                            .foodType(item.foodType() != null ? item.foodType() : "")
                            .amount(item.amount())
                            .unit(item.unit())
                            .sizeLabel(item.sizeLabel())
                            .supplement(item.supplement())
                            .fedAt(executedAt)
                            .memo(memo)
                            .build());
                    saved.add(FeedItemResponse.from(d));
                }
                feedItems = saved;
                memoStored = !saved.isEmpty(); // 행이 생겼으면 메모는 그 행이 담는다
            }
            case CLEANING -> {
                CleaningType cleaningType = req.cleaningType() != null
                        ? CleaningType.valueOf(req.cleaningType())
                        : CleaningType.FULL;
                cleaningRepository.save(CleaningDtl.builder()
                        .petId(petId)
                        .routineId(routine.getId())
                        .routineLogId(logId)
                        .createdByUserId(userId)
                        .cleaningType(cleaningType)
                        .cleanedAt(executedAt)
                        .memo(memo)
                        .build());
                memoStored = true;
            }
            case WEIGHT -> {
                // 미완료는 값이 없을 수 있음 — 값이 있을 때만 체중 기록
                if (req.weightG() != null) {
                    weightRepository.save(WeightDtl.builder()
                            .petId(petId)
                            .routineId(routine.getId())
                            .routineLogId(logId)
                            .createdByUserId(userId)
                            .weightG(req.weightG())
                            .measuredAt(executedAt)
                            .source(WeightSource.MANUAL)
                            .memo(memo)
                            .build());
                    memoStored = true;
                }
            }
            case CUSTOM -> {
                // 메모를 안 적고 '완료'만 눌러도 **기록은 남는다** — '완료' 자체가 기록이다.
                // content = '' 는 "메모를 아직 안 적음" 이라는 사실 그대로의 상태다
                // (feeding_dtl.food_type = '' 와 같은 취급).
                // 미완료(REFUSED)는 수행하지 않은 것이므로 메모가 없으면 남길 기록도 없다.
                if (memo != null || status == RoutineLogStatus.COMPLETED) {
                    memoRepository.save(MemoDtl.builder()
                            .petId(petId)
                            .routineId(routine.getId())
                            .routineLogId(logId)
                            .createdByUserId(userId)
                            .content(memo != null ? memo : "")
                            .loggedAt(executedAt)
                            .build());
                    memoStored = true;
                }
            }
        }
        // 메모는 있는데 담을 dtl 이 없었으면 memo_dtl 에 보관 (급여항목 없는 완료, 값 없는 체중 미완료 등)
        if (memo != null && !memoStored) {
            memoRepository.save(MemoDtl.builder()
                    .petId(petId).routineId(routine.getId()).routineLogId(logId)
                    .createdByUserId(userId).content(memo).loggedAt(executedAt).build());
        }
        BigDecimal weightG = routine.getRoutineType() == RoutineType.WEIGHT ? req.weightG() : null;
        return RoutineLogResponse.from(log, memo, weightG, feedItems);
    }
}
