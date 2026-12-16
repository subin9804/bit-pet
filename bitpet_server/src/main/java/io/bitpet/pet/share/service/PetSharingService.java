package io.bitpet.pet.share.service;

import io.bitpet.auth.domain.UserMst;
import io.bitpet.auth.repository.UserMstRepository;
import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.pet.domain.PetKeeperRls;
import io.bitpet.pet.domain.PetMst;
import io.bitpet.pet.repository.PetKeeperRlsRepository;
import io.bitpet.pet.repository.PetMstRepository;
import io.bitpet.pet.service.PetKeeperService;
import io.bitpet.pet.share.domain.PetShareInvitation;
import io.bitpet.pet.share.domain.ShareInviteStatus;
import io.bitpet.pet.share.domain.ShareInviteType;
import io.bitpet.pet.share.dto.BulkShareInviteRequest;
import io.bitpet.pet.share.dto.KeeperResponse;
import io.bitpet.pet.share.dto.ShareCodeResponse;
import io.bitpet.pet.share.dto.ShareInvitationBatchResponse;
import io.bitpet.pet.share.dto.ShareInviteRequest;
import io.bitpet.pet.share.dto.ShareInvitationResponse;
import io.bitpet.pet.share.repository.PetShareInvitationRepository;
import io.bitpet.routine.service.RoutineMaintenanceService;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;

/**
 * 개체 공유(SHARE)·입분양(TRANSFER) 초대 처리.
 * - SHARE   : 대상이 KEEPER로 추가됨 (소유자 유지)
 * - TRANSFER: 대상이 OWNER로 승격, 기존 소유자·기존 KEEPER 는 모두 빠짐 (2026-11-25 — 깨끗한 인계)
 * 수락·입분양은 단일 @Transactional로 처리한다.
 */
@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class PetSharingService {

    private final PetMstRepository petRepository;
    private final UserMstRepository userRepository;
    private final PetKeeperRlsRepository keeperRepository;
    private final PetShareInvitationRepository invitationRepository;
    private final PetKeeperService petKeeper;
    private final RoutineMaintenanceService routineMaintenance;
    private final ShareCodeGenerator shareCodeGenerator;
    private final io.bitpet.pet.share.repository.PetAutoShareRlsRepository autoShareRepository;
    private final io.bitpet.pet.repository.PetOwnerTransferHstRepository transferHistory;

    // -------------------------------------------------------------------------
    // 보호자 → 자녀 일괄 공유 (2026-11-18)
    // -------------------------------------------------------------------------

    /**
     * 내가 소유한 개체 전부를 {@code targetUserId} 에게 KEEPER 로 붙인다. <b>초대·수락 없이 바로</b>.
     *
     * <p>지금은 보호자가 자기 자녀 계정에만 부른다 (호출부 {@code GuardianService} 가 관계를 확인한다).
     * 자녀 계정은 보호자가 만든 것이라 "받을지 말지" 묻는 단계가 의미가 없다.
     *
     * <p>여러 번 눌러도 된다 — 이미 사육자인 개체는 건너뛰고 새로 생긴 개체만 붙는다.
     * 받는 쪽 목록에서는 보내는 사람의 순서를 그대로 따르도록 뒤에서부터 붙인다
     * ({@code registerKeeper} 는 매번 맨 위에 꽂는다).
     *
     * @return 이번에 새로 공유된 개체 수
     */
    @Transactional
    public int shareAllOwnedTo(Long ownerUserId, Long targetUserId) {
        Set<Long> owned = aliveOwnedPetIds(ownerUserId);
        // 소유 행은 남아 있어도 삭제된 개체(@SQLRestriction 으로 안 읽힘)는 뺀다
        Set<Long> alive = new LinkedHashSet<>();
        // 이별한 개체도 뺀다 — 새 공유는 안 되고, 이미 공유된 건 그대로 둔다 (invite 와 같은 규칙)
        petRepository.findAllById(owned).forEach(p -> {
            if (!p.isDeceased()) alive.add(p.getId());
        });

        List<Long> ordered = new ArrayList<>(petKeeper.keptPetIdsOrdered(ownerUserId).stream()
                .filter(alive::contains)
                .filter(id -> !keeperRepository.existsByIdPetIdAndIdUserId(id, targetUserId))
                .toList());
        java.util.Collections.reverse(ordered);
        ordered.forEach(petId -> petKeeper.registerKeeper(petId, targetUserId));
        return ordered.size();
    }

    // -------------------------------------------------------------------------
    // 초대 보내기 (소유자 전용)
    // -------------------------------------------------------------------------

    @Transactional
    public ShareInvitationResponse invite(Long ownerUserId, Long petId, ShareInviteRequest req) {
        assertNotDeceased(petKeeper.assertOwner(ownerUserId, petId));

        UserMst invitee = userRepository.findByShareCode(req.shareCode().toUpperCase())
                .orElseThrow(() -> new BusinessException(ErrorCode.SHARE_CODE_INVALID));
        if (invitee.getId().equals(ownerUserId)) {
            throw new BusinessException(ErrorCode.SHARE_SELF);
        }
        // SHARE: 이미 사육자면 중복 (TRANSFER는 기존 사육자 대상도 허용 — 소유권 이전)
        if (req.inviteType() == ShareInviteType.SHARE
                && keeperRepository.existsByIdPetIdAndIdUserId(petId, invitee.getId())) {
            throw new BusinessException(ErrorCode.SHARE_ALREADY_KEEPER);
        }
        invitationRepository.findByPetIdAndInviteeUserIdAndStatus(
                        petId, invitee.getId(), ShareInviteStatus.PENDING)
                .ifPresent(inv -> { throw new BusinessException(ErrorCode.SHARE_INVITATION_ALREADY_PENDING); });

        PetShareInvitation saved = invitationRepository.save(PetShareInvitation.builder()
                .petId(petId)
                .inviterUserId(ownerUserId)
                .inviteeUserId(invitee.getId())
                .inviteType(req.inviteType())
                .batchId(UUID.randomUUID())   // 단건도 고유 배치 1건
                .build());
        return toResponse(saved);
    }

    /**
     * 여러 개체를 한 번에 초대 (같은 batch_id 공유).
     * - 소유권 검증: petIds 중 하나라도 소유자가 아니면 403 (전체 실패)
     * - 이미 사육자(SHARE)이거나 대기중인 개체는 건너뜀
     * - 유효한 개체가 하나도 없으면 SHARE_BULK_NO_VALID_PET
     */
    @Transactional
    public ShareInvitationBatchResponse inviteBulk(Long ownerUserId, BulkShareInviteRequest req) {
        UserMst invitee = userRepository.findByShareCode(req.shareCode().toUpperCase())
                .orElseThrow(() -> new BusinessException(ErrorCode.SHARE_CODE_INVALID));
        if (invitee.getId().equals(ownerUserId)) {
            throw new BusinessException(ErrorCode.SHARE_SELF);
        }

        UUID batchId = UUID.randomUUID();
        List<PetShareInvitation> created = new ArrayList<>();
        for (Long petId : new LinkedHashSet<>(req.petIds())) {   // 중복 제거, 순서 보존
            PetMst pet = petKeeper.assertOwner(ownerUserId, petId);   // 소유권 — 하나라도 아니면 403
            if (pet.isDeceased()) {
                continue;   // 이별한 개체 — 건너뜀 (앱 선택 목록에서도 빠진다)
            }

            if (req.inviteType() == ShareInviteType.SHARE
                    && keeperRepository.existsByIdPetIdAndIdUserId(petId, invitee.getId())) {
                continue;   // 이미 사육자 — 건너뜀
            }
            if (invitationRepository.findByPetIdAndInviteeUserIdAndStatus(
                    petId, invitee.getId(), ShareInviteStatus.PENDING).isPresent()) {
                continue;   // 이미 대기중 — 건너뜀
            }
            created.add(invitationRepository.save(PetShareInvitation.builder()
                    .petId(petId)
                    .inviterUserId(ownerUserId)
                    .inviteeUserId(invitee.getId())
                    .inviteType(req.inviteType())
                    .batchId(batchId)
                    .build()));
        }
        if (created.isEmpty()) {
            throw new BusinessException(ErrorCode.SHARE_BULK_NO_VALID_PET);
        }
        return toBatchResponse(created);
    }

    // -------------------------------------------------------------------------
    // 초대 조회
    // -------------------------------------------------------------------------

    /** 내가 받은 대기중 초대함 (조회 시 만료분은 EXPIRED 전환 후 제외) */
    @Transactional
    public List<ShareInvitationResponse> listReceived(Long userId) {
        return invitationRepository
                .findAllByInviteeUserIdAndStatusOrderByCreatedAtDesc(userId, ShareInviteStatus.PENDING)
                .stream()
                .filter(this::keepIfNotExpired)
                .map(this::toResponse).toList();
    }

    /** 내가 받은 대기중 초대함 — batch_id 로 묶어 반환 (최신 배치 우선) */
    @Transactional
    public List<ShareInvitationBatchResponse> listReceivedBatches(Long userId) {
        List<PetShareInvitation> pending = invitationRepository
                .findAllByInviteeUserIdAndStatusOrderByCreatedAtDesc(userId, ShareInviteStatus.PENDING)
                .stream()
                .filter(this::keepIfNotExpired)
                .toList();
        // createdAt desc 순서 보존하며 batch_id 로 그룹핑
        Map<UUID, List<PetShareInvitation>> byBatch = new LinkedHashMap<>();
        for (PetShareInvitation inv : pending) {
            byBatch.computeIfAbsent(inv.getBatchId(), k -> new ArrayList<>()).add(inv);
        }
        return byBatch.values().stream().map(this::toBatchResponse).toList();
    }

    /**
     * 내가 보낸 대기중 초대 전체 — batch_id 로 묶어 반환 (2026-12-16 사용자 요청: 개체 화면마다
     * 들어가야만 보이던 걸 마이페이지에서 한 번에 관리). 만료분은 EXPIRED 전환 후 제외
     */
    @Transactional
    public List<ShareInvitationBatchResponse> listSentBatches(Long userId) {
        List<PetShareInvitation> pending = invitationRepository
                .findAllByInviterUserIdAndStatusOrderByCreatedAtDesc(userId, ShareInviteStatus.PENDING)
                .stream()
                .filter(this::keepIfNotExpired)
                .toList();
        Map<UUID, List<PetShareInvitation>> byBatch = new LinkedHashMap<>();
        for (PetShareInvitation inv : pending) {
            byBatch.computeIfAbsent(inv.getBatchId(), k -> new ArrayList<>()).add(inv);
        }
        return byBatch.values().stream().map(this::toBatchResponse).toList();
    }

    /** 보낸 배치의 대기중 초대를 전부 취소 (보낸 사람) */
    @Transactional
    public void cancelBatch(Long userId, UUID batchId) {
        List<PetShareInvitation> items = invitationRepository
                .findAllByBatchIdAndInviterUserIdAndStatus(batchId, userId, ShareInviteStatus.PENDING);
        if (items.isEmpty()) {
            throw new BusinessException(ErrorCode.SHARE_INVITATION_NOT_FOUND);
        }
        for (PetShareInvitation inv : items) {
            inv.cancel();
        }
    }

    /** 특정 개체에 대해 내가 보낸 대기중 초대 (소유자 전용, 만료분은 EXPIRED 전환 후 제외) */
    @Transactional
    public List<ShareInvitationResponse> listSent(Long ownerUserId, Long petId) {
        petKeeper.assertOwner(ownerUserId, petId);
        return invitationRepository
                .findAllByPetIdAndStatusOrderByCreatedAtDesc(petId, ShareInviteStatus.PENDING)
                .stream()
                .filter(this::keepIfNotExpired)
                .map(this::toResponse).toList();
    }

    /** 만료됐으면 EXPIRED로 전환하고 목록에서 제외(false), 아니면 유지(true) */
    private boolean keepIfNotExpired(PetShareInvitation inv) {
        if (inv.isExpired()) {
            inv.expire();
            return false;
        }
        return true;
    }

    // -------------------------------------------------------------------------
    // 초대 응답 (받은 사람)
    // -------------------------------------------------------------------------

    @Transactional
    public void accept(Long userId, Long invitationId) {
        PetShareInvitation inv = loadPendingForInvitee(userId, invitationId);
        if (isPetDeceased(inv.getPetId())) {
            // 초대를 보낸 뒤 이별한 개체. 예외를 던지면 트랜잭션이 롤백돼 CANCELED 가
            // 안 남는다 — 상태만 닫고 끝낸다. 앱은 목록을 새로 받아 초대가 사라진다.
            inv.cancel();
            return;
        }
        applyAccept(inv);
    }

    @Transactional
    public void reject(Long userId, Long invitationId) {
        PetShareInvitation inv = loadPendingForInvitee(userId, invitationId);
        inv.reject();
    }

    /** 배치 전체 수락 — 만료된 건은 EXPIRED 처리 후 건너뜀 */
    @Transactional
    public void acceptBatch(Long userId, UUID batchId) {
        List<PetShareInvitation> items = invitationRepository
                .findAllByBatchIdAndInviteeUserIdAndStatus(batchId, userId, ShareInviteStatus.PENDING);
        if (items.isEmpty()) {
            throw new BusinessException(ErrorCode.SHARE_INVITATION_NOT_FOUND);
        }
        for (PetShareInvitation inv : items) {
            if (inv.isExpired()) {
                inv.expire();
                continue;
            }
            if (isPetDeceased(inv.getPetId())) {
                inv.cancel();   // 초대 뒤 이별한 개체 — 이 건만 닫는다
                continue;
            }
            applyAccept(inv);
        }
    }

    /** 배치 전체 거절 */
    @Transactional
    public void rejectBatch(Long userId, UUID batchId) {
        List<PetShareInvitation> items = invitationRepository
                .findAllByBatchIdAndInviteeUserIdAndStatus(batchId, userId, ShareInviteStatus.PENDING);
        if (items.isEmpty()) {
            throw new BusinessException(ErrorCode.SHARE_INVITATION_NOT_FOUND);
        }
        for (PetShareInvitation inv : items) {
            inv.reject();
        }
    }

    /**
     * 이별한 개체는 새로 공유·분양하지 않는다. 이미 함께 키우던 사람은 그대로 둔다 —
     * 같이 키운 기록·사진을 계속 볼 수 있어야 한다. 이별 취소하면 다시 가능.
     */
    private static void assertNotDeceased(PetMst pet) {
        if (pet.isDeceased()) {
            throw new BusinessException(ErrorCode.SHARE_PET_DECEASED);
        }
    }

    private boolean isPetDeceased(Long petId) {
        return petRepository.findById(petId).map(PetMst::isDeceased).orElse(false);
    }

    /** 단건 수락 실행 (accept/acceptBatch 공용) */
    private void applyAccept(PetShareInvitation inv) {
        Long inviteeUserId = inv.getInviteeUserId();
        if (inv.getInviteType() == ShareInviteType.TRANSFER) {
            transferOwnership(inv.getPetId(), inv.getInviterUserId(), inviteeUserId, inv.getId());
        } else {
            // SHARE — 이미 사육자가 아니면 KEEPER 추가
            if (!keeperRepository.existsByIdPetIdAndIdUserId(inv.getPetId(), inviteeUserId)) {
                petKeeper.registerKeeper(inv.getPetId(), inviteeUserId);
            }
        }
        inv.accept();
    }

    // -------------------------------------------------------------------------
    // 초대 취소 (보낸 사람 = 소유자)
    // -------------------------------------------------------------------------

    @Transactional
    public void cancel(Long ownerUserId, Long invitationId) {
        PetShareInvitation inv = invitationRepository.findById(invitationId)
                .orElseThrow(() -> new BusinessException(ErrorCode.SHARE_INVITATION_NOT_FOUND));
        if (!inv.getInviterUserId().equals(ownerUserId)) {
            throw new BusinessException(ErrorCode.SHARE_INVITATION_FORBIDDEN);
        }
        if (!inv.isPending()) {
            throw new BusinessException(ErrorCode.SHARE_INVITATION_NOT_PENDING);
        }
        inv.cancel();
    }

    // -------------------------------------------------------------------------
    // 사육자(공유 멤버) 목록·해제
    // -------------------------------------------------------------------------

    /** 개체의 사육자 목록 — 사육자면 조회 가능 */
    public List<KeeperResponse> listKeepers(Long userId, Long petId) {
        petKeeper.assertKeeper(userId, petId);
        return keeperRepository.findAllByIdPetId(petId).stream()
                .map(this::toKeeperResponse)
                .sorted(java.util.Comparator.comparing(KeeperResponse::joinedAt))
                .toList();
    }

    /** 공유 해제 — 소유자가 KEEPER를 내보냄 */
    @Transactional
    public void revokeKeeper(Long ownerUserId, Long petId, Long keeperUserId) {
        petKeeper.assertOwner(ownerUserId, petId);
        if (ownerUserId.equals(keeperUserId)) {
            // 소유자 자신은 이 API로 제거 불가 (입분양/삭제로만)
            throw new BusinessException(ErrorCode.SHARE_INVITATION_FORBIDDEN);
        }
        keeperRepository.findByIdPetIdAndIdUserId(petId, keeperUserId)
                .orElseThrow(() -> new BusinessException(ErrorCode.SHARE_INVITATION_NOT_FOUND));
        keeperRepository.deleteByIdPetIdAndIdUserId(petId, keeperUserId);
        // 내보낸 사육자의 루틴에서 이 개체 연결 제거 + 활성 재계산
        routineMaintenance.onKeeperAccessLost(keeperUserId, petId);
        // 더 이상 함께 키우는 개체가 없으면 자동 공유도 끝
        if (sharedPetIds(ownerUserId, keeperUserId).isEmpty()) {
            autoShareRepository.deletePair(ownerUserId, keeperUserId);
        }
    }

    /** 내가 공유받은 개체에서 스스로 나가기 (KEEPER 자진 해제) */
    @Transactional
    public void leave(Long userId, Long petId) {
        PetKeeperRls me = keeperRepository.findByIdPetIdAndIdUserId(petId, userId)
                .orElseThrow(() -> new BusinessException(ErrorCode.PET_ACCESS_DENIED));
        if (me.isOwner()) {
            // 소유자는 나갈 수 없음 (입분양/삭제로만)
            throw new BusinessException(ErrorCode.SHARE_INVITATION_FORBIDDEN);
        }
        // 소유자는 지우기 전에 잡아 둔다 (자동 공유 해제용)
        Long ownerUserId = keeperRepository.findOwner(petId).map(PetKeeperRls::getUserId).orElse(null);
        keeperRepository.deleteByIdPetIdAndIdUserId(petId, userId);
        routineMaintenance.onKeeperAccessLost(userId, petId);
        // 스스로 나갔다는 건 그 사람 개체를 그만 받겠다는 뜻 — 자동 공유를 끈다.
        // 안 끄면 나간 다음 새 개체가 또 붙어 '나가기'가 무력해진다
        if (ownerUserId != null) autoShareRepository.deletePair(ownerUserId, userId);
    }

    // -------------------------------------------------------------------------
    // 함께 키우는 사람 · 새 개체 자동 공유 (V2, 2026-12-03)
    // -------------------------------------------------------------------------

    /**
     * 내 개체를 하나 이상 공유받은 사람 목록 (+ 자동 공유 여부). 먼저 공유받은 사람이 위.
     * 공유받은 개체가 없어진 자동 공유 상대도 보인다 — 켜 둔 걸 끌 수 있어야 해서.
     */
    public List<io.bitpet.pet.share.dto.SharePartnerResponse> listPartners(Long ownerUserId) {
        Map<Long, Integer> counts = new LinkedHashMap<>();
        Map<Long, java.time.Instant> firstJoined = new java.util.HashMap<>();
        for (Long petId : aliveOwnedPetIds(ownerUserId)) {
            for (PetKeeperRls k : keeperRepository.findKeepers(petId)) {
                counts.merge(k.getUserId(), 1, Integer::sum);
                firstJoined.merge(k.getUserId(), k.getJoinedAt(), (a, b) -> a.isBefore(b) ? a : b);
            }
        }
        Set<Long> auto = new LinkedHashSet<>();
        autoShareRepository.findAllByOwnerUserId(ownerUserId).forEach(r -> auto.add(r.getTargetUserId()));
        auto.forEach(id -> counts.putIfAbsent(id, 0));

        List<Long> order = new ArrayList<>(counts.keySet());
        order.sort(java.util.Comparator.comparing(
                id -> firstJoined.getOrDefault(id, java.time.Instant.MAX)));
        List<io.bitpet.pet.share.dto.SharePartnerResponse> out = new ArrayList<>();
        for (Long uid : order) {
            userRepository.findById(uid).ifPresent(u -> out.add(new io.bitpet.pet.share.dto.SharePartnerResponse(
                    uid, u.getName(), u.getProfileImageUrl(), counts.get(uid), auto.contains(uid))));
        }
        return out;
    }

    /**
     * 새 개체 자동 공유 켜기·끄기. 켤 때는 지금 내 개체를 하나라도 함께 키우는 사람이어야 한다 —
     * 아무에게나 개체를 밀어 넣을 수 없게 (그 사람은 이미 한 번 공유를 받아들였다).
     * 켜도 <b>지금 있는 개체는 건드리지 않는다</b> — 이후에 생기는 개체부터.
     */
    @Transactional
    public void setAutoShare(Long ownerUserId, Long targetUserId, boolean enabled) {
        if (!enabled) {
            autoShareRepository.deletePair(ownerUserId, targetUserId);
            return;
        }
        if (autoShareRepository.existsByOwnerUserIdAndTargetUserId(ownerUserId, targetUserId)) return;
        if (sharedPetIds(ownerUserId, targetUserId).isEmpty()) {
            throw new BusinessException(ErrorCode.SHARE_AUTO_NOT_PARTNER);
        }
        autoShareRepository.save(io.bitpet.pet.share.domain.PetAutoShareRls.of(ownerUserId, targetUserId));
    }

    /** 내가 소유한 개체 중 삭제되지 않은 것 — 키퍼 행은 개체를 지워도 남는다 (@SQLRestriction 으로 거른다) */
    private Set<Long> aliveOwnedPetIds(Long ownerUserId) {
        Set<Long> alive = new LinkedHashSet<>();
        petRepository.findAllById(petKeeper.ownedPetIds(ownerUserId)).forEach(p -> alive.add(p.getId()));
        return alive;
    }

    /** 내가 소유한 개체 중 target 이 KEEPER 로 붙어 있는 것 */
    private List<Long> sharedPetIds(Long ownerUserId, Long targetUserId) {
        Set<Long> owned = aliveOwnedPetIds(ownerUserId);
        return keeperRepository.findPetIdsByUserId(targetUserId).stream()
                .filter(owned::contains)
                .toList();
    }

    // -------------------------------------------------------------------------
    // 내 공유코드
    // -------------------------------------------------------------------------

    @Transactional
    public ShareCodeResponse myShareCode(Long userId) {
        UserMst user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(ErrorCode.AUTH_USER_NOT_FOUND));
        if (user.getShareCode() == null || user.getShareCode().isBlank()) {
            user.assignShareCode(shareCodeGenerator.generateUnique());
        }
        return new ShareCodeResponse(user.getShareCode());
    }

    // -------------------------------------------------------------------------
    // 소유권 이전 (입분양) — TRANSFER 수락 시 단일 트랜잭션
    // -------------------------------------------------------------------------

    /**
     * 분양은 <b>깨끗한 인계</b>다 (2026-11-25 결정). 새 소유자 한 명만 남기고 기존 소유자와
     * 기존 소유자가 붙여 둔 KEEPER 를 전부 뺀다 — 새 주인의 기록이 모르는 사람에게 보이면 안 된다.
     * 분양 전에 지켜보고 싶으면 먼저 '함께 키우기'로 공유했다가 분양하면 된다.
     * 이 개체에 걸린 다른 대기 초대도 닫는다 — 보낸 사람이 더는 소유자가 아니다.
     */
    private void transferOwnership(Long petId, Long oldOwnerUserId, Long newOwnerUserId, Long acceptedInvitationId) {
        PetMst pet = petRepository.findById(petId)
                .orElseThrow(() -> new BusinessException(ErrorCode.PET_NOT_FOUND));

        for (PetKeeperRls k : keeperRepository.findAllByIdPetId(petId)) {
            Long uid = k.getUserId();
            if (uid.equals(newOwnerUserId)) continue;
            keeperRepository.delete(k);
            // 내 루틴에서 이 개체 연결 제거 + 활성 재계산 (공유 해제와 같은 처리)
            routineMaintenance.onKeeperAccessLost(uid, petId);
        }
        invitationRepository.findAllByPetIdAndStatusOrderByCreatedAtDesc(petId, ShareInviteStatus.PENDING)
                .stream()
                .filter(other -> !other.getId().equals(acceptedInvitationId))
                .forEach(PetShareInvitation::cancel);

        // 새 소유자 → OWNER (기존 KEEPER 행이 있으면 교체 — 자리 유지, 처음 받는 개체면 맨 위)
        int newOwnerOrder = keeperRepository.findByIdPetIdAndIdUserId(petId, newOwnerUserId)
                .map(k -> { keeperRepository.delete(k); return k.getSortOrder(); })
                .orElseGet(() -> petKeeper.topSortOrder(newOwnerUserId));
        keeperRepository.save(PetKeeperRls.of(petId, newOwnerUserId,
                io.bitpet.pet.domain.PetKeeperRole.OWNER, newOwnerOrder));

        // 비정규화된 소유자 포인터 동기화
        pet.transferOwnerTo(newOwnerUserId);
        // 이력 (V3) — 초대 행은 개체 삭제·탈퇴 때 지워지므로 따로 남긴다
        transferHistory.save(io.bitpet.pet.domain.PetOwnerTransferHst.transferred(
                petId, oldOwnerUserId, newOwnerUserId, acceptedInvitationId));
        // 새 주인이 자동 공유를 켜 둔 사람에게도 붙는다 — 그 사람에겐 새로 생긴 개체다
        petKeeper.applyAutoShare(petId, newOwnerUserId);
    }

    // -------------------------------------------------------------------------
    // helpers
    // -------------------------------------------------------------------------

    private PetShareInvitation loadPendingForInvitee(Long userId, Long invitationId) {
        PetShareInvitation inv = invitationRepository.findById(invitationId)
                .orElseThrow(() -> new BusinessException(ErrorCode.SHARE_INVITATION_NOT_FOUND));
        if (!inv.getInviteeUserId().equals(userId)) {
            throw new BusinessException(ErrorCode.SHARE_INVITATION_FORBIDDEN);
        }
        if (!inv.isPending()) {
            throw new BusinessException(ErrorCode.SHARE_INVITATION_NOT_PENDING);
        }
        // Lazy 만료 판정 — 배치 지연 대비, 응답 시점에 재검증
        if (inv.isExpired()) {
            inv.expire();
            throw new BusinessException(ErrorCode.SHARE_INVITATION_EXPIRED);
        }
        return inv;
    }

    private ShareInvitationResponse toResponse(PetShareInvitation inv) {
        String petName = petName(inv.getPetId());
        String inviterName = userName(inv.getInviterUserId());
        String inviteeName = userName(inv.getInviteeUserId());
        return ShareInvitationResponse.of(inv, petName, inviterName, inviteeName);
    }

    private ShareInvitationBatchResponse toBatchResponse(List<PetShareInvitation> items) {
        PetShareInvitation head = items.get(0);
        String inviterName = userName(head.getInviterUserId());
        String inviteeName = userName(head.getInviteeUserId());
        return ShareInvitationBatchResponse.of(items, this::petName, inviterName, inviteeName);
    }

    private String petName(Long petId) {
        return petRepository.findById(petId).map(PetMst::getName).orElse(null);
    }

    private KeeperResponse toKeeperResponse(PetKeeperRls k) {
        UserMst u = userRepository.findById(k.getUserId()).orElse(null);
        return new KeeperResponse(
                k.getUserId(),
                u != null ? u.getName() : null,
                u != null ? u.getProfileImageUrl() : null,
                k.getRole(),
                k.getJoinedAt());
    }

    private String userName(Long userId) {
        return userRepository.findById(userId).map(UserMst::getName).orElse(null);
    }
}
