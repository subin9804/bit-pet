package io.bitpet.pet.share.dto;

/**
 * 함께 키우는 사람 — 내 개체를 하나 이상 공유받은 사람 (공유 관리 화면, 2026-12-03).
 *
 * @param sharedPetCount 그 사람이 공유받은 내 개체 수
 * @param autoShare      새 개체도 자동으로 공유하는지
 */
public record SharePartnerResponse(
        Long userId,
        String name,
        String profileImageUrl,
        int sharedPetCount,
        boolean autoShare
) {}
