package io.bitpet.auth.dto;

import jakarta.validation.constraints.Size;

/**
 * 내 프로필 수정 — 전달된 필드만 반영(부분 수정).
 * profileImageKey: 프로필 이미지 presign으로 업로드한 S3 key. 빈 문자열이면 제거.
 */
public record UpdateMeRequest(
        @Size(min = 1, max = 50) String nickname,
        String profileImageKey,
        /** 프로필 색 팔레트 키. 사진이 있으면 테두리 색이 된다 */
        @Size(max = 20) String profileColor,
        /** 가계도·개체 카드에 내 닉네임을 노출할지. false 면 '비공개'로 치환되고 프로필 이동 불가 */
        Boolean showNicknameInPedigree,
        /** 자기소개 (V6). null 이면 그대로, 빈 문자열이면 지운다. 공개 프로필에 보인다 */
        @Size(max = 150) String bio
) {}
