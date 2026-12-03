package io.bitpet.pet.share.repository;

import io.bitpet.pet.share.domain.PetAutoShareRls;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;

public interface PetAutoShareRlsRepository extends JpaRepository<PetAutoShareRls, PetAutoShareRls.Key> {

    List<PetAutoShareRls> findAllByOwnerUserId(Long ownerUserId);

    boolean existsByOwnerUserIdAndTargetUserId(Long ownerUserId, Long targetUserId);

    @Modifying
    @Query("DELETE FROM PetAutoShareRls r WHERE r.ownerUserId = :owner AND r.targetUserId = :target")
    void deletePair(@Param("owner") Long ownerUserId, @Param("target") Long targetUserId);

    /** 탈퇴 — 내가 켠 것, 남이 나에게 켠 것 둘 다 */
    @Modifying
    @Query("DELETE FROM PetAutoShareRls r WHERE r.ownerUserId = :userId OR r.targetUserId = :userId")
    void deleteAllInvolving(@Param("userId") Long userId);
}
