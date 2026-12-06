package io.bitpet.pet.repository;

import io.bitpet.pet.domain.PetGroupMst;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface PetGroupMstRepository extends JpaRepository<PetGroupMst, Long> {

    List<PetGroupMst> findAllByUserIdOrderBySortOrderAscIdAsc(Long userId);

    Optional<PetGroupMst> findByIdAndUserId(Long id, Long userId);

    boolean existsByUserIdAndName(Long userId, String name);

    long countByUserId(Long userId);

    @Query("SELECT COALESCE(MAX(g.sortOrder), -1) FROM PetGroupMst g WHERE g.userId = :userId")
    int findMaxSortOrder(@Param("userId") Long userId);
}
