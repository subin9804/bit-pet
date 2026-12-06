package io.bitpet.pet.dto;

import io.bitpet.pet.domain.PetGender;
import io.bitpet.pet.domain.PetMst;
import io.bitpet.pet.domain.PetRelationRls;
import io.bitpet.pet.domain.RelationType;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

public record PetResponse(
        Long id,
        String serialNo,
        Long userId,
        Long speciesId,
        String speciesNameKo,
        String speciesCategory,
        /**
         * GECKO / LIZARD / CHAMELEON / SNAKE / TURTLE / FROG / NEWT / SMALL_MAMMAL.
         * 앱이 종별 아이콘을 고르는 데 쓴다 — 이름(nameKo)으로는 무엇을 그릴지 알 수 없다.
         */
        String speciesSubcategory,
        List<MorphCdResponse> morphs,
        String name,
        PetGender gender,
        String colorCode,
        String description,
        LocalDate breedingDate,
        LocalDate hatchingDate,
        String hatchingDatePrecision,
        Boolean hatchingDateApproximate,
        LocalDate adoptionDate,
        Long profilePhotoId,
        String privateYn,
        /** 지정관리 야생동물 보관신고 완료 여부 'Y'/'N' (관할 지자체) */
        String keepingReportYn,
        /** CITES 양도·양수 신고 완료 여부 'Y'/'N' (관할 유역환경청) */
        String citesReportYn,
        LocalDate deceasedAt,
        Double latestWeightG,
        Long fatherRelationId,
        Long fatherId,
        String fatherName,
        Long motherRelationId,
        Long motherId,
        String motherName,
        String profileImageUrl,
        /**
         * 요청자가 이 개체의 소유자(OWNER)인지. 공유받은 개체(KEEPER)면 false.
         * 요청자를 특정할 수 없는 응답(일련번호 공개 조회 등)에서는 null이며,
         * 클라이언트는 null을 "소유"로 간주한다 — 기존 동작 유지.
         */
        Boolean isOwner,
        Instant createdAt,
        Instant updatedAt,
        /** 요청자가 이 개체를 넣은 그룹 (사람마다 따로, V5). 없으면 둘 다 null */
        Long groupId,
        String groupName
) {
    /** 요청자의 그룹을 실어 보낸다 — 그룹은 사람마다 달라 개체만으로는 정할 수 없다 */
    public PetResponse withGroup(Long groupId, String groupName) {
        return new PetResponse(id, serialNo, userId, speciesId, speciesNameKo, speciesCategory,
                speciesSubcategory, morphs, name, gender, colorCode, description, breedingDate,
                hatchingDate, hatchingDatePrecision, hatchingDateApproximate, adoptionDate,
                profilePhotoId, privateYn, keepingReportYn, citesReportYn, deceasedAt, latestWeightG,
                fatherRelationId, fatherId, fatherName, motherRelationId, motherId, motherName,
                profileImageUrl, isOwner, createdAt, updatedAt, groupId, groupName);
    }

    public static PetResponse from(PetMst pet) {
        return from(pet, null, List.of());
    }

    public static PetResponse from(PetMst pet, Double latestWeightG) {
        return from(pet, latestWeightG, List.of());
    }

    public static PetResponse from(PetMst pet, Double latestWeightG, List<PetRelationRls> parentRelations) {
        return from(pet, latestWeightG, parentRelations, null);
    }

    public static PetResponse from(PetMst pet, Double latestWeightG,
                                   List<PetRelationRls> parentRelations, String profileImageUrl) {
        return from(pet, latestWeightG, parentRelations, profileImageUrl, null);
    }

    public static PetResponse from(PetMst pet, Double latestWeightG,
                                   List<PetRelationRls> parentRelations, String profileImageUrl,
                                   Boolean isOwner) {
        Long fatherRelId = null; Long fatherId = null; String fatherName = null;
        Long motherRelId = null; Long motherId = null; String motherName = null;
        for (PetRelationRls r : parentRelations) {
            if (r.getRelationType() == RelationType.FATHER) {
                fatherRelId = r.getId();
                fatherId    = r.getParentPet().getId();
                fatherName  = r.getParentPet().getName();
            } else if (r.getRelationType() == RelationType.MOTHER) {
                motherRelId = r.getId();
                motherId    = r.getParentPet().getId();
                motherName  = r.getParentPet().getName();
            }
        }

        List<MorphCdResponse> morphList = pet.getMorphs().stream()
                .map(rls -> MorphCdResponse.from(rls.getMorph()))
                .toList();
        return new PetResponse(
                pet.getId(),
                pet.getSerialNo(),
                pet.getUserId(),
                pet.getSpecies() != null ? pet.getSpecies().getId() : null,
                pet.getSpecies() != null ? pet.getSpecies().getNameKo() : null,
                pet.getSpecies() != null ? pet.getSpecies().normalizedCategory() : null,
                pet.getSpecies() != null ? pet.getSpecies().getSubcategory() : null,
                morphList,
                pet.getName(),
                pet.getGender(),
                pet.getColorCode(),
                pet.getDescription(),
                pet.getBreedingDate(),
                pet.getHatchingDate(),
                pet.getHatchingDatePrecision() != null ? pet.getHatchingDatePrecision() : "DAY",
                pet.getHatchingDateApproximate() != null ? pet.getHatchingDateApproximate() : false,
                pet.getAdoptionDate(),
                pet.getProfilePhotoId(),
                pet.getPrivateYn(),
                pet.getKeepingReportYn(),
                pet.getCitesReportYn(),
                pet.getDeceasedAt(),
                latestWeightG,
                fatherRelId, fatherId, fatherName,
                motherRelId, motherId, motherName,
                profileImageUrl,
                isOwner,
                pet.getCreatedAt(),
                pet.getUpdatedAt(),
                null, null
        );
    }
}
