package io.bitpet.pet.share.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.IdClass;
import jakarta.persistence.Table;
import lombok.AccessLevel;
import lombok.AllArgsConstructor;
import lombok.EqualsAndHashCode;
import lombok.Getter;
import lombok.NoArgsConstructor;

import java.io.Serializable;
import java.time.Instant;

/**
 * 새 개체 자동 공유 (V2, 2026-12-03). 행이 있으면 켜짐 — 끄면 행을 지운다.
 * owner 가 새 개체를 갖게 되면 target 이 그 개체의 KEEPER 로 바로 붙는다 ({@code PetKeeperService.registerOwner}).
 */
@Entity
@Getter
@Table(name = "pet_auto_share_rls")
@IdClass(PetAutoShareRls.Key.class)
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class PetAutoShareRls {

    @Id
    @Column(name = "owner_user_id")
    private Long ownerUserId;

    @Id
    @Column(name = "target_user_id")
    private Long targetUserId;

    @Column(name = "created_at", nullable = false, updatable = false)
    private Instant createdAt;

    public static PetAutoShareRls of(Long ownerUserId, Long targetUserId) {
        PetAutoShareRls r = new PetAutoShareRls();
        r.ownerUserId = ownerUserId;
        r.targetUserId = targetUserId;
        r.createdAt = Instant.now();
        return r;
    }

    @Getter
    @EqualsAndHashCode
    @NoArgsConstructor
    @AllArgsConstructor
    public static class Key implements Serializable {
        private Long ownerUserId;
        private Long targetUserId;
    }
}
