package io.bitpet.record.timeline.service;

import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.pet.domain.PetMst;
import io.bitpet.pet.repository.PetMstRepository;
import io.bitpet.record.calendar.dto.RecordCategory;
import io.bitpet.record.timeline.dto.RecordTimelineItem;
import io.bitpet.record.timeline.dto.TimelineResponse;
import lombok.RequiredArgsConstructor;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.sql.Timestamp;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class TimelineService {

    private static final int DEFAULT_LIMIT = 20;
    private static final int MAX_LIMIT      = 100;
    private static final ZoneId SEOUL       = ZoneId.of("Asia/Seoul");

    private final JdbcTemplate jdbc;
    private final PetMstRepository petRepo;
    private final io.bitpet.pet.service.PetKeeperService petKeeper;

    public TimelineResponse getTimeline(Long petId, Long userId,
                                         LocalDate date,
                                         LocalDate from, LocalDate to,
                                         List<RecordCategory> categories,
                                         Integer limit) {
        loadOwnedPet(userId, petId);

        int effectiveLimit = (limit == null || limit <= 0) ? DEFAULT_LIMIT
                           : Math.min(limit, MAX_LIMIT);

        List<RecordCategory> targets = (categories == null || categories.isEmpty())
                ? List.of(RecordCategory.values()) : categories;

        Instant fromInst = null;
        Instant toInst   = null;

        // 날짜 경계는 한국시간 기준 — 캘린더 버킷(Asia/Seoul)과 일치시켜야
        // 자정 근처 기록이 하루 어긋나지 않는다.
        if (date != null) {
            fromInst = date.atStartOfDay(SEOUL).toInstant();
            toInst   = date.plusDays(1).atStartOfDay(SEOUL).toInstant().minusMillis(1);
        } else {
            if (from != null) fromInst = from.atStartOfDay(SEOUL).toInstant();
            if (to   != null) toInst   = to.plusDays(1).atStartOfDay(SEOUL).toInstant().minusMillis(1);
        }

        List<RecordTimelineItem> items = new ArrayList<>();

        for (RecordCategory cat : targets) {
            String sql = buildSql(cat, fromInst, toInst, effectiveLimit);
            final Instant finalFromInst = fromInst;
            final Instant finalToInst   = toInst;
            final boolean isMating      = cat == RecordCategory.MATING;

            jdbc.query(sql,
                    ps -> {
                        int idx = 1;
                        ps.setLong(idx++, petId);
                        if (isMating) {
                            // 파트너 CASE + WHERE 의 female_pet_id — 합쳐서 petId 3회
                            ps.setLong(idx++, petId);
                            ps.setLong(idx++, petId);
                        }
                        if (finalFromInst != null) ps.setTimestamp(idx++, Timestamp.from(finalFromInst));
                        if (finalToInst   != null) ps.setTimestamp(idx++, Timestamp.from(finalToInst));
                    },
                    rs -> {
                        long id = rs.getLong("id");
                        Instant loggedAt = rs.getTimestamp("logged_at").toInstant();
                        String summary = rs.getString("summary");
                        String routineTitle = rs.getString("routine_title");

                        items.add(new RecordTimelineItem(
                                cat,
                                id,
                                loggedAt,
                                summary,
                                routineTitle,
                                null,
                                buildDetailUrl(cat, id)
                        ));
                    });
        }

        // ⛔ 루틴 완료 로그는 여기에 끌어오지 않는다.
        // 타임라인·캘린더에 보이는 것은 **기록뿐**이다 (2026-10-07 확정).
        // 루틴은 할 일을 챙기게 하고 했는지 확인하는 도구이고, 루틴의 날짜는
        // "알림이 갈 날짜"일 뿐 수행한 날짜가 아니다 — 그래서 기록의 날짜를
        // 옮겨도 루틴 로그는 따라가지 않고, 둘을 같이 보여주면 어긋난다.

        // 전체 시간 역순 정렬 후 limit 적용
        List<RecordTimelineItem> sorted = withMemoTags(items.stream()
                .sorted((a, b) -> b.loggedAt().compareTo(a.loggedAt()))
                .limit(effectiveLimit)
                .toList());

        return new TimelineResponse(sorted, sorted.size());
    }

    /**
     * 메모에 분류 코드(VET/SHED/POOP…)를 채운다. 홈 날짜 시트만 분류가 보이고 개체 상세
     * 캘린더엔 안 보이던 문제 (2026-11-05 사용자 지적) — 여기서 늘 null 을 내려보냈다.
     * 한 번의 IN 쿼리로 푼다.
     */
    private List<RecordTimelineItem> withMemoTags(List<RecordTimelineItem> items) {
        List<Long> memoIds = items.stream()
                .filter(i -> i.category() == RecordCategory.MEMO)
                .map(RecordTimelineItem::recordId)
                .toList();
        if (memoIds.isEmpty()) return items;

        String in = String.join(",", Collections.nCopies(memoIds.size(), "?"));
        Map<Long, List<String>> tagsByMemo = new HashMap<>();
        jdbc.query("SELECT r.memo_id, c.code FROM memo_tag_rls r "
                        + "JOIN memo_tag_cd c ON c.id = r.tag_id "
                        + "WHERE r.memo_id IN (" + in + ") ORDER BY c.display_order",
                rs -> {
                    tagsByMemo.computeIfAbsent(rs.getLong("memo_id"), k -> new ArrayList<>())
                            .add(rs.getString("code"));
                },
                memoIds.toArray());
        if (tagsByMemo.isEmpty()) return items;

        return items.stream()
                .map(i -> i.category() != RecordCategory.MEMO ? i
                        : new RecordTimelineItem(i.category(), i.recordId(), i.loggedAt(), i.summary(),
                                i.routineTitle(), tagsByMemo.getOrDefault(i.recordId(), List.of()),
                                i.detailUrl()))
                .toList();
    }

    private String buildSql(RecordCategory cat, Instant from, Instant to, int limit) {
        String table, timeCol, summaryExpr;
        switch (cat) {
            case WEIGHT -> {
                table = "weight_dtl"; timeCol = "measured_at";
                summaryExpr = "CONCAT(weight_g, 'g')";
            }
            case FEEDING -> {
                table = "feeding_dtl"; timeCol = "fed_at";
                summaryExpr = """
                        CASE WHEN refused_yn = 'Y' THEN '거식' ELSE
                        CONCAT(
                            CASE food_type
                                WHEN 'CRICKET'      THEN '귀뚜라미'
                                WHEN 'MEALWORM'     THEN '밀웜'
                                WHEN 'FRUIT_FLY'    THEN '초파리'
                                WHEN 'SUPERFOOD'    THEN '슈퍼푸드'
                                WHEN 'PELLET'       THEN '사료'
                                WHEN 'VEGETABLES'   THEN '야채/과일'
                                WHEN 'FROZEN_VEGE'  THEN '냉짱'
                                WHEN 'FROZEN_MOUSE' THEN '마우스'
                                WHEN 'FROZEN_RAT'   THEN '래트'
                                ELSE COALESCE(NULLIF(food_type, ''), '급여')
                            END,
                            CASE WHEN size_label IS NOT NULL AND size_label <> ''
                                 THEN CONCAT(' ', size_label)
                                 ELSE ''
                            END,
                            CASE WHEN amount IS NOT NULL
                                 THEN CONCAT(' ', TRIM(TRAILING '0' FROM TRIM(TRAILING '.' FROM TO_CHAR(amount, 'FM999999990.99'))),
                                             CASE unit WHEN 'PIECE' THEN '마리' WHEN 'ML' THEN 'ml' ELSE COALESCE(unit, '') END)
                                 ELSE ''
                            END,
                            CASE supplement
                                WHEN 'CALCIUM'   THEN ' + 칼슘'
                                WHEN 'PROBIOTIC' THEN ' + 유산균'
                                WHEN 'VITAMIN'   THEN ' + 비타민'
                                WHEN 'OTHER'     THEN ' + 영양제'
                                ELSE ''
                            END
                        ) END""";
            }
            case CLEANING -> {
                table = "cleaning_dtl"; timeCol = "cleaned_at";
                summaryExpr = "CASE cleaning_type WHEN 'FULL' THEN '전체 청소' WHEN 'PARTIAL' THEN '부분 청소' ELSE '물 교체' END";
            }
            case MEMO -> {
                table = "memo_dtl"; timeCol = "logged_at";
                // 빈 content = 메모 없이 완료한 CUSTOM 루틴 기록 → '[루틴이름] 완료' (2026-10-15 사용자 결정).
                // 루틴을 못 찾으면 '메모 미입력'. r = 아래 LEFT JOIN routine_mst
                summaryExpr = "COALESCE(NULLIF(SUBSTRING(t.content, 1, 20), ''), '[' || r.title || '] 완료', '메모 미입력')";
            }
            case MATING -> {
                // mating_dtl has male_pet_id / female_pet_id, not pet_id
                //
                // 상대가 없는 '합사'는 요약이 아니라 그냥 분류명이다. 이 화면에서
                // 알고 싶은 건 "누구와" 이므로 파트너 이름을 붙인다. 파트너는
                // **조회 중인 개체의 반대쪽**이라 CASE 로 고른다(우리 개체면 pet_mst
                // 이름, 외부 개체면 external_partner_text, 둘 다 없으면 생략).
                String matingSummary = """
                        CONCAT('합사',
                            CASE WHEN COALESCE(p.name, m.external_partner_text) IS NOT NULL
                                 THEN CONCAT(' · ', COALESCE(p.name, m.external_partner_text))
                                 ELSE '' END,
                            CASE WHEN m.duration_minutes IS NOT NULL
                                 THEN CONCAT(' — ', m.duration_minutes, '분')
                                 ELSE '' END)""";
                StringBuilder ms = new StringBuilder();
                ms.append("SELECT m.id, m.tried_at AS logged_at, ")
                  .append(matingSummary).append(" AS summary, NULL AS routine_title ")
                  .append("FROM mating_dtl m ")
                  // ⚠️ 이 JOIN 의 ? 가 WHERE 보다 앞에 있다 — 바인딩 순서(petId 3회)를 맞출 것
                  .append("LEFT JOIN pet_mst p ON p.id = CASE WHEN m.male_pet_id = ? ")
                  .append("THEN m.female_pet_id ELSE m.male_pet_id END AND p.deleted_at IS NULL ")
                  .append("WHERE (m.male_pet_id = ? OR m.female_pet_id = ?) AND m.deleted_at IS NULL");
                if (from != null) ms.append(" AND m.tried_at >= ?");
                if (to   != null) ms.append(" AND m.tried_at <= ?");
                ms.append(" ORDER BY logged_at DESC LIMIT ").append(limit);
                return ms.toString();
            }
            case LAYING -> {
                table = "laying_dtl"; timeCol = "laid_at";
                summaryExpr = "CONCAT('총 ', egg_count_total, '개', CASE WHEN egg_count_fertile IS NOT NULL THEN CONCAT(' (유정 ', egg_count_fertile, ')') ELSE '' END)";
            }
            default -> throw new IllegalArgumentException("Unknown category: " + cat);
        }

        // laying_dtl은 routine_id가 없음 — 나머지는 루틴 제목 LEFT JOIN
        boolean hasRoutineId = cat != RecordCategory.LAYING;

        StringBuilder sb = new StringBuilder();
        sb.append("SELECT t.id, t.").append(timeCol).append(" AS logged_at, ")
          .append(summaryExpr).append(" AS summary, ")
          .append(hasRoutineId ? "r.title" : "NULL").append(" AS routine_title ")
          .append("FROM ").append(table).append(" t ");
        if (hasRoutineId) {
            sb.append("LEFT JOIN routine_mst r ON r.id = t.routine_id ");
        }
        sb.append("WHERE t.pet_id = ? AND t.deleted_at IS NULL");

        if (from != null) sb.append(" AND t.").append(timeCol).append(" >= ?");
        if (to   != null) sb.append(" AND t.").append(timeCol).append(" <= ?");

        sb.append(" ORDER BY logged_at DESC LIMIT ").append(limit);
        return sb.toString();
    }

    /**
     * dtl 기록 없이 완료만 된 루틴 로그 조회 — 루틴 제목을 summary로 표시.
     * (먹이 정보 없는 FEEDING 완료 → FEEDING, 메모 없는 CUSTOM 완료 → MEMO)
     * dtl과 동시 저장된 로그는 NOT EXISTS로 제외해 중복 표시를 막는다.
     */

    private String buildDetailUrl(RecordCategory cat, long id) {
        return switch (cat) {
            case WEIGHT   -> "/api/v1/weights/"  + id;
            case FEEDING  -> "/api/v1/feedings/" + id;
            case CLEANING -> "/api/v1/cleanings/"+ id;
            case MEMO     -> "/api/v1/memos/"    + id;
            case MATING   -> "/api/v1/matings/"  + id;
            case LAYING   -> "/api/v1/layings/"  + id;
        };
    }

    private PetMst loadOwnedPet(Long userId, Long petId) {
        // 공유 개체 포함 — 사육자(OWNER/KEEPER)면 조회 가능
        return petKeeper.assertKeeper(userId, petId);
    }
}
