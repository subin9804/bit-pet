package io.bitpet.nfc.dto;

import java.util.List;

/**
 * 웹 사육자 프로필 페이지({@code /u/{userId}}, 2026-12-07).
 *
 * <p>앱의 공개 프로필(UserProfileResponse)과 같은 범위다 — 닉네임·사진·자기소개와
 * <b>공개 개체만</b>. 닉네임을 감춘 사람은 이 페이지 자체를 열지 않는다(서비스가 empty 를 돌려준다).
 */
public record LandingProfile(
        Long userId,
        String nickname,
        String imageUrl,
        String profileColor,
        String bio,
        List<Pet> pets
) {
    /** 목록 한 칸 — 누르면 공개 개체 페이지({@code /p/{serialNo}})로 간다 */
    public record Pet(
            String serialNo,
            String name,
            String speciesName,
            String genderLabel,
            String imageUrl
    ) {}
}
