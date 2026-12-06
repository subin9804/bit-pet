package io.bitpet.pet.domain;

import io.bitpet.common.entity.BaseTimeEntity;
import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import lombok.AccessLevel;
import lombok.Getter;
import lombok.NoArgsConstructor;

/**
 * 개체 그룹 (V5, 2026-12-06). 사용자가 이름만 붙이는 묶음이다 — 용도는 정하지 않는다.
 * 사람마다 따로라 개체와의 연결은 {@link PetKeeperRls#getGroupId()} 에 있다 (1개체 1그룹).
 */
@Entity
@Getter
@Table(name = "pet_group_mst")
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class PetGroupMst extends BaseTimeEntity {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "user_id", nullable = false)
    private Long userId;

    @Column(nullable = false, length = 20)
    private String name;

    @Column(name = "sort_order", nullable = false)
    private int sortOrder;

    public static PetGroupMst of(Long userId, String name, int sortOrder) {
        PetGroupMst g = new PetGroupMst();
        g.userId = userId;
        g.name = name;
        g.sortOrder = sortOrder;
        return g;
    }

    public void rename(String name) { this.name = name; }
}
