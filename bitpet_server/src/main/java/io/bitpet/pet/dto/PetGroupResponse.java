package io.bitpet.pet.dto;

/** 개체 그룹. petCount = 내가 이 그룹에 넣은 개체 수 (지운 개체 제외) */
public record PetGroupResponse(Long id, String name, long petCount) {}
