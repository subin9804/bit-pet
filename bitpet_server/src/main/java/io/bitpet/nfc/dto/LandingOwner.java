package io.bitpet.nfc.dto;

/**
 * 웹 개체 페이지의 사육자 한 줄 (2026-12-07).
 *
 * <p>가계도와 같은 규칙이다 — 닉네임을 감춘 사람({@code show_nickname_in_pedigree = false})은
 * 이름이 "비공개"로 바뀌고 {@code userId}·사진이 비어 프로필로 넘어갈 수 없다.
 *
 * @param userId       프로필 링크({@code /u/{userId}})용. 비공개면 null
 * @param name         닉네임 또는 "비공개"
 * @param imageUrl     프로필 사진. 없거나 비공개면 null
 * @param profileColor 사진이 없을 때 아바타 배경 팔레트 키 (sage/peach/sky/lilac/butter/coral)
 */
public record LandingOwner(
        Long userId,
        String name,
        String imageUrl,
        String profileColor
) {}
