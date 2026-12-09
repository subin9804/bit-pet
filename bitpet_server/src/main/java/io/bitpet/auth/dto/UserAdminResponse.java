package io.bitpet.auth.dto;

import java.time.Instant;
import java.util.List;

/**
 * 관리 페이지 회원 목록 한 줄 (2026-12-09).
 *
 * <p>🔒 이메일은 서버에서 가린 값만 내려간다({@code ma***@gmail.com}) — 원문은 브라우저에 오지 않는다.
 * 탈퇴 회원은 이메일·닉네임이 이미 자리표시자로 지워져 있어 둘 다 null.
 *
 * @param loginProviders 소셜 로그인 (GOOGLE·APPLE…). 비어 있으면 이메일 가입
 * @param petCount       소유 중인 개체 (지운 개체 제외)
 * @param postCount      쓴 글 (지운 글 제외)
 * @param commentCount   쓴 댓글 (지운 댓글 제외)
 * @param reportedCount  이 회원의 글·댓글이 신고당한 횟수 (처리 상태 무관)
 * @param suspended      지금 정지 중인가
 * @param guardian       자녀 계정이면 보호자, 아니면 null
 * @param children       보호자로 연결된 자녀 계정 (해제·탈퇴한 자녀 제외)
 */
public record UserAdminResponse(
        Long id,
        String nickname,
        String maskedEmail,
        String userType,
        List<String> loginProviders,
        Instant createdAt,
        Instant lastLoginAt,
        Instant deletedAt,
        long petCount,
        long postCount,
        long commentCount,
        long reportedCount,
        boolean suspended,
        Link guardian,
        List<Link> children
) {
    /** 다른 회원을 가리키는 짧은 표시 — 닉네임과 번호만 */
    public record Link(Long id, String nickname) {}
}
