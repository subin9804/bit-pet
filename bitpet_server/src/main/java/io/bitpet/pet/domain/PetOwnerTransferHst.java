package io.bitpet.pet.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.EnumType;
import jakarta.persistence.Enumerated;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import lombok.AccessLevel;
import lombok.Getter;
import lombok.NoArgsConstructor;
import org.hibernate.annotations.CreationTimestamp;

import java.time.Instant;

/**
 * 개체 소유권 이전 이력 (V3, 2026-12-03, append-only).
 *
 * <p>{@code pet_mst.user_id} 는 현재 소유자만 들고 있어 이전될 때마다 앞 사람이 사라진다.
 * 분양 초대 행은 개체 영구 삭제·탈퇴 때 같이 지워지므로 따로 남긴다.
 *
 * <p><b>수정·삭제 메서드를 두지 않는다.</b> 고쳐 쓸 수 있는 이력은 증거가 아니다.
 */
@Entity
@Getter
@Table(name = "pet_owner_transfer_hst")
@NoArgsConstructor(access = AccessLevel.PROTECTED)
public class PetOwnerTransferHst {

    public enum Reason { TRANSFER, WITHDRAWAL }

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(name = "pet_id", nullable = false, updatable = false)
    private Long petId;

    @Column(name = "from_user_id", updatable = false)
    private Long fromUserId;

    @Column(name = "to_user_id", nullable = false, updatable = false)
    private Long toUserId;

    @Enumerated(EnumType.STRING)
    @Column(name = "reason", nullable = false, length = 20, updatable = false)
    private Reason reason;

    /** 근거가 된 분양 초대 (TRANSFER 만) */
    @Column(name = "invitation_id", updatable = false)
    private Long invitationId;

    @CreationTimestamp
    @Column(name = "transferred_at", nullable = false, updatable = false)
    private Instant transferredAt;

    private PetOwnerTransferHst(Long petId, Long fromUserId, Long toUserId, Reason reason, Long invitationId) {
        this.petId = petId;
        this.fromUserId = fromUserId;
        this.toUserId = toUserId;
        this.reason = reason;
        this.invitationId = invitationId;
    }

    /** 분양 수락 */
    public static PetOwnerTransferHst transferred(Long petId, Long from, Long to, Long invitationId) {
        return new PetOwnerTransferHst(petId, from, to, Reason.TRANSFER, invitationId);
    }

    /** 소유자 탈퇴로 공동 사육자에게 승계 */
    public static PetOwnerTransferHst handedOverOnWithdrawal(Long petId, Long from, Long to) {
        return new PetOwnerTransferHst(petId, from, to, Reason.WITHDRAWAL, null);
    }
}
