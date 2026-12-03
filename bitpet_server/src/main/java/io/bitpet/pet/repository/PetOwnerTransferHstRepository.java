package io.bitpet.pet.repository;

import io.bitpet.pet.domain.PetOwnerTransferHst;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

public interface PetOwnerTransferHstRepository extends JpaRepository<PetOwnerTransferHst, Long> {

    /** 한 개체의 이력, 오래된 것부터 (브리더 → 1차 입양자 → 재분양 순) */
    List<PetOwnerTransferHst> findAllByPetIdOrderByIdAsc(Long petId);
}
