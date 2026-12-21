        // 급여로 되돌리는/먹이를 지우는 수정에 종류가 없으면 food_type = '' (먹이 미입력).
        // 예전엔 400 이었다 — 먹이 없이 완료한 급여 기록의 메모·날짜를 고치면 앱이
        // foodType '' 를 보내서 **수정이 통째로 실패**했다
        // 거식이면 먹이 정보 없이 메모만 남는다 (엔티티가 나머지를 비운다).
        // 먹이 종류 없이 보내면 "급여함, 뭘 줬는지는 안 적음" (food_type = '') 이다 —
        // 빠르게 급여 사실만 남기는 FAB 저장 (2026-10-28). 빈 값 정규화는 엔티티가 한다
package io.bitpet.record.service;

import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.pet.domain.PetMst;
import io.bitpet.pet.repository.PetMstRepository;
import io.bitpet.record.domain.CleaningDtl;
import io.bitpet.record.domain.CleaningType;
import io.bitpet.record.domain.FeedingDtl;
import io.bitpet.record.domain.WeightDtl;
import io.bitpet.record.dto.CleaningCreateRequest;
import io.bitpet.record.dto.CleaningResponse;
import io.bitpet.record.dto.CleaningUpdateRequest;
import io.bitpet.record.dto.FeedingCreateRequest;
import io.bitpet.record.dto.FeedingResponse;
import io.bitpet.record.dto.FeedingUpdateRequest;
import io.bitpet.record.dto.RecentRecordResponse;
import io.bitpet.record.dto.WeightCreateRequest;
import io.bitpet.record.dto.WeightResponse;
import io.bitpet.record.laying.domain.LayingDtl;
import io.bitpet.record.laying.repository.LayingDtlRepository;
import io.bitpet.record.mating.domain.MatingDtl;
import io.bitpet.record.mating.repository.MatingDtlRepository;
import io.bitpet.record.memo.domain.MemoDtl;
import io.bitpet.record.memo.repository.MemoDtlRepository;
import io.bitpet.record.repository.CleaningDtlRepository;
import io.bitpet.record.repository.FeedingDtlRepository;
import io.bitpet.record.repository.WeightDtlRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.PageRequest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class RecordService {

    private static final ZoneId SEOUL = ZoneId.of("Asia/Seoul");

    private final PetMstRepository petRepository;
    private final io.bitpet.pet.service.PetKeeperService petKeeper;
    private final WeightDtlRepository weightRepository;
    private final FeedingDtlRepository feedingRepository;
    private final CleaningDtlRepository cleaningRepository;
    private final MemoDtlRepository memoRepository;
    private final MatingDtlRepository matingRepository;
    private final LayingDtlRepository layingRepository;
    private final io.bitpet.record.memo.repository.MemoTagRlsRepository memoTagRlsRepository;
    private final io.bitpet.record.memo.repository.MemoTagCdRepository memoTagCdRepository;
    private final JdbcTemplate jdbc;

    /** 메모 id → 분류 코드 목록. 하루치 메모를 두 번의 쿼리로 한꺼번에 푼다. */
    private Map<Long, List<String>> loadMemoTagCodes(List<MemoDtl> memos) {
        if (memos.isEmpty()) return Map.of();
        List<io.bitpet.record.memo.domain.MemoTagRls> links = memoTagRlsRepository
                .findByMemoIdIn(memos.stream().map(MemoDtl::getId).toList());
        if (links.isEmpty()) return Map.of();
        Map<Long, io.bitpet.record.memo.domain.MemoTagCd> tagById = memoTagCdRepository
                .findAllById(links.stream().map(io.bitpet.record.memo.domain.MemoTagRls::getTagId)
                        .distinct().toList())
                .stream().collect(Collectors.toMap(io.bitpet.record.memo.domain.MemoTagCd::getId,
                        t -> t));
        return links.stream()
                .filter(l -> tagById.containsKey(l.getTagId()))
                .sorted(Comparator.comparingInt(l -> tagById.get(l.getTagId()).getDisplayOrder()))
                .collect(Collectors.groupingBy(io.bitpet.record.memo.domain.MemoTagRls::getMemoId,
                        Collectors.mapping(l -> tagById.get(l.getTagId()).getCode(),
                                Collectors.toList())));
    }


    // -------------------------------------------------------------------------
    // Weight
    // -------------------------------------------------------------------------

    public List<WeightResponse> listWeights(Long userId, Long petId) {
        verifyPetOwnership(userId, petId);
        return weightRepository.findAllByPetIdOrderByMeasuredAtDesc(petId)
                .stream().map(WeightResponse::from).toList();
    }

    @Transactional
    public WeightResponse addWeight(Long userId, Long petId, WeightCreateRequest req) {
        verifyPetOwnership(userId, petId);
        WeightDtl saved = weightRepository.save(WeightDtl.builder()
                .petId(petId)
                .createdByUserId(userId)
                .weightG(req.weightG())
                .measuredAt(req.measuredAt())
                .source(req.source())
                .memo(req.memo())
                .build());
        return WeightResponse.from(saved);
    }

    @Transactional
    public void deleteWeight(Long userId, Long weightId) {
        WeightDtl weight = weightRepository.findById(weightId)
                .orElseThrow(() -> new BusinessException(ErrorCode.WEIGHT_NOT_FOUND));
        verifyPetOwnership(userId, weight.getPetId());
        weightRepository.delete(weight); // hard delete
    }

    // -------------------------------------------------------------------------
    // Feeding
    // -------------------------------------------------------------------------

    public List<FeedingResponse> listFeedings(Long userId, Long petId) {
        verifyPetOwnership(userId, petId);
        List<FeedingDtl> rows = feedingRepository.findAllByPetIdOrderByFedAtDesc(petId);

        // 루틴發 기록에는 루틴 제목을 붙여 "직접 적은 것"과 구분되게 한다
        Map<Long, String> titles = findRoutineTitles(rows.stream()
                .map(FeedingDtl::getRoutineId).filter(java.util.Objects::nonNull)
                .collect(Collectors.toSet()));

        return rows.stream()
                .map(f -> FeedingResponse.from(f, f.getRoutineId() == null
                        ? null                            // 직접 적은 기록 — 붙일 제목이 없다
                        : titles.get(f.getRoutineId())))
                .toList();
    }

    /** 루틴 id → 제목 (soft delete된 루틴도 기록 표시를 위해 조회) */
    private Map<Long, String> findRoutineTitles(Set<Long> routineIds) {
        // ⛔ Map.of() 를 쓰지 말 것 — 불변 빈 맵은 get(null) 에서 NPE 를 던진다.
        //    루틴發 기록이 하나도 없는 개체(= 직접 적은 기록만 있는 개체)에서
        //    급여 목록 전체가 500 으로 죽던 원인이다.
        if (routineIds.isEmpty()) return java.util.Collections.emptyMap();
        String in = routineIds.stream().map(id -> "?").collect(Collectors.joining(","));
        List<Object> args = new ArrayList<>(routineIds);
        return jdbc.query("SELECT id, title FROM routine_mst WHERE id IN (" + in + ")",
                        args.toArray(),
                        (rs, i) -> Map.entry(rs.getLong("id"), rs.getString("title")))
                .stream().collect(Collectors.toMap(Map.Entry::getKey, Map.Entry::getValue));
    }

    @Transactional
    public FeedingResponse addFeeding(Long userId, Long petId, FeedingCreateRequest req) {
        verifyPetOwnership(userId, petId);
        // 거식이면 먹이 정보 없이 메모만 남는다 (엔티티가 나머지를 비운다).
        // 먹이 종류 없이 오면 "급여는 했고 뭘 줬는지 안 적음"(food_type = '') 이다 —
        // FAB 에서 급여 사실만 빠르게 남기는 저장 (2026-10-28). 빈 값 정규화는 엔티티가 한다
        FeedingDtl saved = feedingRepository.save(FeedingDtl.builder()
                .petId(petId)
                .createdByUserId(userId)
                .refused(req.isRefused())
                .foodType(req.foodType())
                .amount(req.amount())
                .unit(req.unit())
                .sizeLabel(req.sizeLabel())
                .supplement(req.supplement())
                .fedAt(req.fedAt())
                .memo(req.memo())
                .build());
        return FeedingResponse.from(saved);
    }

    @Transactional
    public FeedingResponse updateFeeding(Long userId, Long feedingId, FeedingUpdateRequest req) {
        FeedingDtl feeding = feedingRepository.findById(feedingId)
                .orElseThrow(() -> new BusinessException(ErrorCode.FEEDING_NOT_FOUND));
        verifyPetOwnership(userId, feeding.getPetId());
        // 급여 모드 수정에 먹이 종류가 없으면 food_type = '' (먹이 미입력) 로 저장된다.
        // 예전엔 400 이었다 — 먹이 없이 완료한 급여 기록의 메모·날짜를 고치면 앱이
        // foodType '' 를 보내서 수정이 통째로 실패했다
        feeding.update(req.foodType(), req.amount(), req.unit(), req.sizeLabel(),
                req.supplement(), req.fedAt(), req.memo(), req.refused());
        return FeedingResponse.from(feeding);
    }

    @Transactional
    public void deleteFeeding(Long userId, Long feedingId) {
        FeedingDtl feeding = feedingRepository.findById(feedingId)
                .orElseThrow(() -> new BusinessException(ErrorCode.FEEDING_NOT_FOUND));
        verifyPetOwnership(userId, feeding.getPetId());
        feedingRepository.delete(feeding); // hard delete
    }

    // -------------------------------------------------------------------------
    // Cleaning
    // -------------------------------------------------------------------------

    public List<CleaningResponse> listCleanings(Long userId, Long petId) {
        verifyPetOwnership(userId, petId);
        return cleaningRepository.findAllByPetIdOrderByCleanedAtDesc(petId)
                .stream().map(CleaningResponse::from).toList();
    }

    @Transactional
    public CleaningResponse addCleaning(Long userId, Long petId, CleaningCreateRequest req) {
        verifyPetOwnership(userId, petId);
        CleaningDtl saved = cleaningRepository.save(CleaningDtl.builder()
                .petId(petId)
                .createdByUserId(userId)
                .cleaningType(req.cleaningType())
                .cleanedAt(req.cleanedAt())
                .memo(req.memo())
                .build());
        return CleaningResponse.from(saved);
    }

    @Transactional
    public CleaningResponse updateCleaning(Long userId, Long cleaningId, CleaningUpdateRequest req) {
        CleaningDtl cleaning = cleaningRepository.findById(cleaningId)
                .orElseThrow(() -> new BusinessException(ErrorCode.CLEANING_NOT_FOUND));
        verifyPetOwnership(userId, cleaning.getPetId());
        cleaning.update(req.cleaningType(), req.cleanedAt(), req.memo());
        return CleaningResponse.from(cleaning);
    }

    @Transactional
    public void deleteCleaning(Long userId, Long cleaningId) {
        CleaningDtl cleaning = cleaningRepository.findById(cleaningId)
                .orElseThrow(() -> new BusinessException(ErrorCode.CLEANING_NOT_FOUND));
        verifyPetOwnership(userId, cleaning.getPetId());
        cleaningRepository.delete(cleaning); // hard delete
    }

    // -------------------------------------------------------------------------
    // 날짜만 옮기기 — 홈 캘린더 일괄 날짜 변경 ({@link RecordBulkService})
    //
    // 시각(한국시간)은 그대로 두고 날짜만 바꾼다. 날짜를 잘못 고른 채 여러 마리를
    // 한꺼번에 적은 경우를 되돌리는 용도라, 그날 몇 시에 했는지는 맞는 값이다.
    // -------------------------------------------------------------------------

    @Transactional
    public void moveFeeding(Long userId, Long feedingId, LocalDate date) {
        FeedingDtl feeding = feedingRepository.findById(feedingId)
                .orElseThrow(() -> new BusinessException(ErrorCode.FEEDING_NOT_FOUND));
        verifyPetOwnership(userId, feeding.getPetId());
        feeding.update(null, null, null, null, null,
                RecordDates.onDate(feeding.getFedAt(), date), null, null);
    }

    @Transactional
    public void moveWeight(Long userId, Long weightId, LocalDate date) {
        WeightDtl weight = weightRepository.findById(weightId)
                .orElseThrow(() -> new BusinessException(ErrorCode.WEIGHT_NOT_FOUND));
        verifyPetOwnership(userId, weight.getPetId());
        weight.update(null, RecordDates.onDate(weight.getMeasuredAt(), date), null, null);
    }

    @Transactional
    public void moveCleaning(Long userId, Long cleaningId, LocalDate date) {
        CleaningDtl cleaning = cleaningRepository.findById(cleaningId)
                .orElseThrow(() -> new BusinessException(ErrorCode.CLEANING_NOT_FOUND));
        verifyPetOwnership(userId, cleaning.getPetId());
        cleaning.update(null, RecordDates.onDate(cleaning.getCleanedAt(), date), null);
    }

    // -------------------------------------------------------------------------
    // Recent records — aggregated feed
    // -------------------------------------------------------------------------

    public List<RecentRecordResponse> getRecentRecords(Long userId, int limit) {
        // 공유받은 개체(KEEPER)도 내 개체다 — 소유자(pet_mst.user_id)로 보면 빠진다 (2026-11-25)
        List<PetMst> pets = petRepository.findAllKeptBy(userId);
        if (pets.isEmpty()) return List.of();

        List<Long> petIds = pets.stream().map(PetMst::getId).toList();
        Map<Long, String> petNameMap  = pets.stream()
                .collect(Collectors.toMap(PetMst::getId, PetMst::getName));
        Map<Long, String> petColorMap = pets.stream()
                .collect(Collectors.toMap(PetMst::getId,
                        p -> p.getColorCode() != null ? p.getColorCode() : ""));

        PageRequest page = PageRequest.of(0, limit);
        List<RecentRecordResponse> all = new ArrayList<>();

        feedingRepository.findAllByPetIdInOrderByFedAtDesc(petIds, page).forEach(f ->
                all.add(RecentRecordResponse.of("FEEDING", f.getId(), f.getPetId(),
                        petNameMap.getOrDefault(f.getPetId(), ""),
                        petColorMap.get(f.getPetId()),
                        f.getFedAt(), buildFeedingSummary(f), f.getMemo())));

        weightRepository.findAllByPetIdInOrderByMeasuredAtDesc(petIds, page).forEach(w ->
                all.add(RecentRecordResponse.of("WEIGHT", w.getId(), w.getPetId(),
                        petNameMap.getOrDefault(w.getPetId(), ""),
                        petColorMap.get(w.getPetId()),
                        w.getMeasuredAt(), w.getWeightG() + "g", w.getMemo())));

        cleaningRepository.findAllByPetIdInOrderByCleanedAtDesc(petIds, page).forEach(c ->
                all.add(RecentRecordResponse.of("CLEANING", c.getId(), c.getPetId(),
                        petNameMap.getOrDefault(c.getPetId(), ""),
                        petColorMap.get(c.getPetId()),
                        c.getCleanedAt(), cleaningTypeKo(c.getCleaningType()), c.getMemo())));

        List<MemoDtl> recentMemos = memoRepository.findAllByPetIdInOrderByLoggedAtDesc(petIds, page);
        Map<Long, String> recentTitles = routineTitles(recentMemos);
        recentMemos.forEach(m ->
                all.add(RecentRecordResponse.of("MEMO", m.getId(), m.getPetId(),
                        petNameMap.getOrDefault(m.getPetId(), ""),
                        petColorMap.get(m.getPetId()),
                        m.getLoggedAt(),
                        isBlank(m.getContent()) ? emptyMemoLabel(m, recentTitles) : truncate(m.getContent(), 50),
                        m.getContent())));

        all.sort(Comparator.comparing(RecentRecordResponse::createdAt).reversed());
        return all.subList(0, Math.min(limit, all.size()));
    }

    public List<RecentRecordResponse> getRecordsByDate(Long userId, LocalDate date) {
        // 공유받은 개체(KEEPER)도 내 개체다 — 소유자(pet_mst.user_id)로 보면 빠진다 (2026-11-25)
        List<PetMst> pets = petRepository.findAllKeptBy(userId);
        if (pets.isEmpty()) return List.of();

        List<Long> petIds = pets.stream().map(PetMst::getId).toList();
        Set<Long> petIdSet = Set.copyOf(petIds);
        Map<Long, String> petNameMap  = pets.stream()
                .collect(Collectors.toMap(PetMst::getId, PetMst::getName));
        Map<Long, String> petColorMap = pets.stream()
                .collect(Collectors.toMap(PetMst::getId,
                        p -> p.getColorCode() != null ? p.getColorCode() : ""));

        // 날짜 경계는 한국시간 기준 — 캘린더 버킷(Asia/Seoul)과 일치시켜
        // 자정 근처(예: 00:00 KST) 기록이 전날로 새지 않게 한다.
        Instant from = date.atStartOfDay(SEOUL).toInstant();
        Instant to   = date.plusDays(1).atStartOfDay(SEOUL).toInstant();

        List<RecentRecordResponse> all = new ArrayList<>();

        // FEEDING: feeding_dtl (루틴 완료 + 단독 모두 포함)
        feedingRepository.findDay(petIds, from, to)
                .forEach(f -> all.add(RecentRecordResponse.of(
                        "FEEDING", f.getId(), f.getPetId(),
                        petNameMap.getOrDefault(f.getPetId(), ""),
                        petColorMap.get(f.getPetId()),
                        f.getFedAt(), buildFeedingSummary(f), f.getMemo())));

        // WEIGHT: weight_dtl (루틴 완료 + 단독 모두 포함)
        weightRepository.findDay(petIds, from, to)
                .forEach(w -> all.add(RecentRecordResponse.of(
                        "WEIGHT", w.getId(), w.getPetId(),
                        petNameMap.getOrDefault(w.getPetId(), ""),
                        petColorMap.get(w.getPetId()),
                        w.getMeasuredAt(), w.getWeightG() + "g", w.getMemo())));

        // CLEANING: cleaning_dtl (루틴 완료 + 단독 모두 포함 — routine_id 유무로 구분 가능)
        cleaningRepository.findDay(petIds, from, to)
                .forEach(c -> all.add(RecentRecordResponse.of(
                        "CLEANING", c.getId(), c.getPetId(),
                        petNameMap.getOrDefault(c.getPetId(), ""),
                        petColorMap.get(c.getPetId()),
                        c.getCleanedAt(),
                        cleaningTypeKo(c.getCleaningType()),
                        c.getMemo())));

        // MEMO: memo_dtl (루틴 CUSTOM 완료 메모 + 단독 메모 모두 포함 — routine_id 유무로 구분 가능)
        List<MemoDtl> memos = memoRepository.findDay(petIds, from, to);
        Map<Long, List<String>> memoTags = loadMemoTagCodes(memos);
        Map<Long, String> memoRoutineTitles = routineTitles(memos);
        memos.forEach(m -> all.add(RecentRecordResponse.of(
                        "MEMO", m.getId(), m.getPetId(),
                        petNameMap.getOrDefault(m.getPetId(), ""),
                        petColorMap.get(m.getPetId()),
                        m.getLoggedAt(),
                        // 빈 content 는 memo 칸이 비므로 요약 쪽에 라벨을 둔다
                        isBlank(m.getContent()) ? emptyMemoLabel(m, memoRoutineTitles) : "",
                        m.getContent(),
                        memoTags.getOrDefault(m.getId(), List.of()))));

        // MATING: **내 개체마다 한 줄씩** — 이름 자리엔 그 개체, 요약엔 상대를 적는다.
        //
        // 전엔 한 교배를 'A × B' 한 줄로 내리고 petId 는 대표 하나만 실었다. 보기는 좋았지만
        // 눌렀을 때 어느 개체로 가는지 알 수 없었다(2026-11-23 사용자 지적). 같은 기록이
        // 두 줄이 되므로 id 가 겹친다 — 앱이 선택·삭제·날짜 변경에서 id 로 한 번만 다룬다.
        List<MatingDtl> matings = matingRepository.findByPetIdsAndDateRange(petIds, from, to);
        // 상대가 남의 개체(일련번호로 찾은)면 내 목록에 이름이 없다 — 한 번에 불러온다
        Set<Long> foreignIds = matings.stream()
                .flatMap(m -> java.util.stream.Stream.of(m.getMalePetId(), m.getFemalePetId()))
                .filter(id -> id != null && !petIdSet.contains(id))
                .collect(Collectors.toSet());
        Map<Long, String> foreignNames = foreignIds.isEmpty() ? Map.of()
                : petRepository.findAllById(foreignIds).stream()
                        .collect(Collectors.toMap(PetMst::getId, PetMst::getName));
        matings.forEach(m -> {
            for (Long self : new Long[]{m.getMalePetId(), m.getFemalePetId()}) {
                if (self == null || !petIdSet.contains(self)) continue;
                Long other = self.equals(m.getMalePetId()) ? m.getFemalePetId() : m.getMalePetId();
                String partner = other != null
                        ? petNameMap.getOrDefault(other, foreignNames.get(other))
                        : m.getExternalPartnerText();
                String summary = partner == null || partner.isBlank()
                        ? "교배" : "교배 · " + partner;
                all.add(RecentRecordResponse.of("MATING", m.getId(), self,
                        petNameMap.getOrDefault(self, ""), petColorMap.get(self),
                        m.getTriedAt(), summary, m.getMemo()));
            }
        });

        // LAYING
        layingRepository.findByPetIdsAndDateRange(petIds, from, to).forEach(l -> {
            String summary = l.getEggCountTotal() + "개 산란";
            all.add(RecentRecordResponse.of("LAYING", l.getId(), l.getPetId(),
                    petNameMap.getOrDefault(l.getPetId(), ""),
                    petColorMap.get(l.getPetId()),
                    l.getLaidAt(), summary, l.getMemo()));
        });

        // ⛔ 루틴 완료 로그는 최근 기록에 끌어오지 않는다 (2026-10-07 확정).
        // 보이는 것은 **기록뿐**이다. 루틴의 날짜는 "알림이 갈 날짜"이고 실제 수행한
        // 날짜가 아니라서, 기록의 날짜를 옮기면 루틴 로그와 반드시 어긋난다 —
        // 여기 있던 짝 맞추기(f.fed_at = l.executed_at)가 그래서 끊겨, 날짜를 수정하면
        // 옛 날짜에 "[루틴제목] 완료" 유령이 남았다.

        all.sort(Comparator.comparing(RecentRecordResponse::createdAt).reversed());
        return all;
    }

    private static final Map<String, String> FOOD_TYPE_KO = Map.of(
            "CRICKET",      "귀뚜라미",
            "MEALWORM",     "밀웜",
            "FRUIT_FLY",    "초파리",
            "SUPERFOOD",    "슈퍼푸드",
            "PELLET",       "사료",
            "VEGETABLES",   "야채/과일",
            "FROZEN_VEGE",  "냉짱",
            "FROZEN_MOUSE", "마우스",
            "FROZEN_RAT",   "래트"
    );
    private static final Map<String, String> SUPPLEMENT_KO = Map.of(
            "CALCIUM",   "칼슘",
            "PROBIOTIC", "유산균",
            "VITAMIN",   "비타민",
            "OTHER",     "영양제"
    );

    private static String cleaningTypeKo(CleaningType type) {
        if (type == null) return "청소";
        return switch (type) {
            case FULL         -> "전체 청소";
            case PARTIAL      -> "부분 청소";
            case WATER_CHANGE -> "물 교체";
        };
    }

    private String buildFeedingSummary(FeedingDtl f) {
        if (f.isRefused()) return "거식";
        // food_type 이 빈 문자열이면 "뭘 줬는지 아직 안 적음" (루틴을 먹이 없이 완료)
        String typeKo = f.getFoodType() != null && !f.getFoodType().isBlank()
                ? FOOD_TYPE_KO.getOrDefault(f.getFoodType(), f.getFoodType())
                : "급여";
        StringBuilder sb = new StringBuilder(typeKo);
        if (f.getSizeLabel() != null && !f.getSizeLabel().isBlank()) {
            sb.append(" ").append(f.getSizeLabel());
        }
        if (f.getAmount() != null) {
            sb.append(" ").append(f.getAmount().stripTrailingZeros().toPlainString());
            sb.append(unitKo(f.getUnit()));
        }
        if (f.getSupplement() != null) {
            String supKo = SUPPLEMENT_KO.getOrDefault(f.getSupplement().name(), f.getSupplement().name());
            sb.append(" + ").append(supKo);
        }
        return sb.toString().trim();
    }

    /** 저장 단위 코드 → 표시 단위. PIECE=마리, ML=ml, 그 외(레거시 '마리' 등)는 그대로. */
    private static String unitKo(String unit) {
        if (unit == null) return "";
        return switch (unit) {
            case "PIECE" -> "마리";
            case "ML" -> "ml";
            default -> unit;
        };
    }

    private static String truncate(String s, int max) {
        if (s == null) return "";
        return s.length() > max ? s.substring(0, max) + "…" : s;
    }

    // -------------------------------------------------------------------------
    // Internal helpers
    // -------------------------------------------------------------------------

    private void verifyPetOwnership(Long userId, Long petId) {
        // 공유 개체 포함 — 사육자(OWNER/KEEPER)면 기록 작성·조회 가능
        petRepository.findById(petId)
                .orElseThrow(() -> new BusinessException(ErrorCode.PET_NOT_FOUND));
        if (!petKeeper.isKeeper(userId, petId)) {
            throw new BusinessException(ErrorCode.RECORD_ACCESS_DENIED);
        }
    }

    // ── 메모 없이 완료한 루틴 기록의 표시 ───────────────────────────────────────
    //
    // 내용이 빈 메모는 메모 없이 완료한 CUSTOM 루틴이다 — '[루틴이름] 완료' 로 적는다
    // (2026-10-15 사용자 결정, 앱 Memo.displayContent 와 같은 규칙). '메모 미입력' 만으로는
    // 빠뜨린 것처럼 읽힌다. 루틴 이름을 못 찾으면(직접 쓴 빈 메모) '메모 미입력'.
    // ⚠️ 내용이 있는 메모에는 루틴 이름을 붙이지 않는다 — 기록은 루틴에 종속되지 않는다.

    private static boolean isBlank(String s) {
        return s == null || s.isBlank();
    }

    private static String emptyMemoLabel(MemoDtl m, Map<Long, String> titles) {
        String title = m.getRoutineId() == null ? null : titles.get(m.getRoutineId());
        return title != null ? "[" + title + "] 완료" : "메모 미입력";
    }

    /** 빈 메모들이 가리키는 루틴 제목. 지운 루틴(soft delete)도 이름은 남아 있으니 같이 찾는다. */
    private Map<Long, String> routineTitles(List<MemoDtl> memos) {
        List<Long> ids = memos.stream()
                .filter(m -> isBlank(m.getContent()) && m.getRoutineId() != null)
                .map(MemoDtl::getRoutineId).distinct().toList();
        if (ids.isEmpty()) return Map.of();
        String marks = String.join(",", java.util.Collections.nCopies(ids.size(), "?"));
        Map<Long, String> out = new java.util.HashMap<>();
        jdbc.query("SELECT id, title FROM routine_mst WHERE id IN (" + marks + ")",
                (rs, i) -> out.put(rs.getLong("id"), rs.getString("title")), ids.toArray());
        return out;
    }
}
