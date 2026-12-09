package io.bitpet.auth.service;

import io.bitpet.auth.dto.UserAdminResponse;
import io.bitpet.auth.dto.UserAdminResponse.Link;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.Pageable;
import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

/**
 * 관리 페이지 회원 목록 — 읽기 전용 (2026-12-09).
 *
 * <p>개수(개체·글·댓글·신고)는 한 쿼리의 서브쿼리로 센다 — 회원마다 따로 부르면 한 페이지에 20×4 번이 된다.
 * 자녀 계정만 페이지 단위로 한 번 더 읽는다.
 *
 * <p>검색어 q: {@code #12} 는 회원 번호, {@code @} 가 들어가면 이메일 <b>완전 일치</b>(부분 검색은 막는다 —
 * 가린 이메일을 한 글자씩 맞혀 보는 데 쓰일 수 있다), 그 밖에는 닉네임 부분 일치.
 */
@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class UserAdminService {

    private final NamedParameterJdbcTemplate jdbc;

    public Page<UserAdminResponse> list(String q, boolean includeWithdrawn, Pageable pageable) {
        MapSqlParameterSource p = new MapSqlParameterSource()
                .addValue("withdrawn", includeWithdrawn)
                .addValue("size", pageable.getPageSize())
                .addValue("offset", pageable.getOffset());
        String where = "WHERE (:withdrawn OR u.deleted_at IS NULL)" + search(q, p);

        Long total = jdbc.queryForObject("SELECT count(*) FROM user_mst u " + where, p, Long.class);
        if (total == null || total == 0) return Page.empty(pageable);

        List<Row> rows = jdbc.query("""
                SELECT u.id, u.name, u.email, u.user_type, u.created_at, u.last_login_at, u.deleted_at,
                       CASE WHEN u.guardian_released_at IS NULL THEN u.guardian_user_id END AS guardian_id,
                       g.name AS guardian_name,
                       (SELECT string_agg(DISTINCT o.provider, ',') FROM user_oauth_rls o WHERE o.user_id = u.id) AS providers,
                       (SELECT count(*) FROM pet_keeper_rls k JOIN pet_mst pm ON pm.id = k.pet_id
                         WHERE k.user_id = u.id AND k.role = 'OWNER' AND pm.deleted_at IS NULL) AS pets,
                       (SELECT count(*) FROM post_mst po WHERE po.user_id = u.id AND po.deleted_at IS NULL) AS posts,
                       (SELECT count(*) FROM post_comment_dtl c WHERE c.user_id = u.id AND c.deleted_at IS NULL) AS comments,
                       (SELECT count(*) FROM post_report_dtl r WHERE r.target_user_id = u.id) AS reported,
                       EXISTS (SELECT 1 FROM user_suspension_dtl s WHERE s.user_id = u.id AND s.released_at IS NULL
                                 AND (s.ends_at IS NULL OR s.ends_at > now())) AS suspended
                  FROM user_mst u
                  LEFT JOIN user_mst g ON g.id = u.guardian_user_id AND u.guardian_released_at IS NULL
                """ + where + " ORDER BY u.id DESC LIMIT :size OFFSET :offset", p, UserAdminService::row);

        Map<Long, List<Link>> children = children(rows.stream().map(Row::id).toList());
        List<UserAdminResponse> content = rows.stream().map(r -> r.toResponse(
                children.getOrDefault(r.id(), List.of()))).toList();
        return new PageImpl<>(content, pageable, total);
    }

    /** 검색 조건을 붙이고 파라미터를 채운다. 빈 검색어면 조건 없음 */
    private static String search(String q, MapSqlParameterSource p) {
        if (q == null || q.isBlank()) return "";
        String s = q.trim();
        if (s.matches("#\\d{1,18}")) {
            p.addValue("id", Long.parseLong(s.substring(1)));
            return " AND u.id = :id";
        }
        if (s.matches("\\d{1,18}")) {
            // 숫자만 넣었으면 번호이거나 숫자가 든 닉네임일 수 있다 — 둘 다 찾는다
            p.addValue("id", Long.parseLong(s));
            p.addValue("like", "%" + s + "%");
            return " AND (u.id = :id OR u.name ILIKE :like)";
        }
        if (s.contains("@")) {
            p.addValue("email", s.toLowerCase());
            return " AND lower(u.email) = :email";
        }
        p.addValue("like", "%" + escapeLike(s) + "%");
        return " AND u.name ILIKE :like ESCAPE '\\'";
    }

    private static String escapeLike(String s) {
        return s.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_");
    }

    /** 보호자 연결이 살아 있는 자녀만 (만 14세 해제·탈퇴 제외) */
    private Map<Long, List<Link>> children(List<Long> guardianIds) {
        if (guardianIds.isEmpty()) return Map.of();
        return jdbc.query("""
                        SELECT id, name, guardian_user_id FROM user_mst
                         WHERE guardian_user_id IN (:ids) AND guardian_released_at IS NULL AND deleted_at IS NULL
                         ORDER BY id""",
                        new MapSqlParameterSource("ids", guardianIds),
                        (rs, i) -> Map.entry(rs.getLong("guardian_user_id"), new Link(rs.getLong("id"), rs.getString("name"))))
                .stream().collect(Collectors.groupingBy(Map.Entry::getKey,
                        Collectors.mapping(Map.Entry::getValue, Collectors.toCollection(ArrayList::new))));
    }

    /**
     * {@code marylin@gmail.com} → {@code ma***@gmail.com}. 앞 두 글자(한두 글자짜리 아이디면 한 글자)와 도메인만 남긴다.
     * 도메인은 가리지 않는다 — gmail/naver 정도는 문의 응대에 쓸모가 있고 사람을 특정하지 못한다.
     */
    static String maskEmail(String email) {
        if (email == null) return null;
        int at = email.indexOf('@');
        if (at <= 0) return "***";
        String local = email.substring(0, at);
        int keep = local.length() <= 2 ? 1 : 2;
        return local.substring(0, keep) + "***" + email.substring(at);
    }

    private static Row row(ResultSet rs, int i) throws SQLException {
        long guardianId = rs.getLong("guardian_id");
        return new Row(rs.getLong("id"), rs.getString("name"), rs.getString("email"), rs.getString("user_type"),
                rs.getString("providers"), instant(rs, "created_at"), instant(rs, "last_login_at"),
                instant(rs, "deleted_at"),
                rs.getLong("pets"), rs.getLong("posts"), rs.getLong("comments"), rs.getLong("reported"),
                rs.getBoolean("suspended"),
                guardianId == 0 ? null : new Link(guardianId, rs.getString("guardian_name")));
    }

    private static Instant instant(ResultSet rs, String col) throws SQLException {
        Timestamp t = rs.getTimestamp(col);
        return t == null ? null : t.toInstant();
    }

    private record Row(Long id, String name, String email, String userType, String providers,
                       Instant createdAt, Instant lastLoginAt, Instant deletedAt,
                       long pets, long posts, long comments, long reported, boolean suspended, Link guardian) {

        UserAdminResponse toResponse(List<Link> children) {
            boolean withdrawn = deletedAt != null;
            List<String> logins = providers == null ? List.of() : Arrays.asList(providers.split(","));
            return new UserAdminResponse(id, withdrawn ? null : name, withdrawn ? null : maskEmail(email),
                    userType, logins, createdAt, lastLoginAt, deletedAt,
                    pets, posts, comments, reported, suspended, guardian, children);
        }
    }
}
