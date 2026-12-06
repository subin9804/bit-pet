package io.bitpet.pet.service;

import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.pet.domain.PetGroupMst;
import io.bitpet.pet.domain.PetKeeperRls;
import io.bitpet.pet.dto.PetGroupResponse;
import io.bitpet.pet.repository.PetGroupMstRepository;
import io.bitpet.pet.repository.PetKeeperRlsRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * 개체 그룹 (V5, 2026-12-06). 이름만 있는 사용자 지정 묶음 — 용도는 정하지 않는다.
 *
 * <p>그룹은 <b>사람마다</b> 따로다. 개체를 넣는 자리도 pet_keeper_rls(사람-개체)라서
 * 공유받은 개체를 내 그룹에 넣어도 소유자 쪽 목록은 그대로다. 소유권이 넘어가면
 * 받는 사람의 연결 행은 새로 생기므로 그룹 없이 시작한다.
 */
@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class PetGroupService {

    /** 1인당 그룹 수. 필터 칩 시트에 다 보여줄 수 있는 정도로 둔다 */
    public static final int MAX_GROUPS = 30;

    private final PetGroupMstRepository groupRepository;
    private final PetKeeperRlsRepository keeperRepository;
    private final PetKeeperService petKeeper;

    public List<PetGroupResponse> list(Long userId) {
        Map<Long, Long> counts = new HashMap<>();
        for (Object[] row : keeperRepository.countByGroup(userId)) {
            counts.put((Long) row[0], (Long) row[1]);
        }
        return groupRepository.findAllByUserIdOrderBySortOrderAscIdAsc(userId).stream()
                .map(g -> new PetGroupResponse(g.getId(), g.getName(), counts.getOrDefault(g.getId(), 0L)))
                .toList();
    }

    @Transactional
    public PetGroupResponse create(Long userId, String rawName) {
        String name = rawName.trim();
        if (groupRepository.countByUserId(userId) >= MAX_GROUPS) {
            throw new BusinessException(ErrorCode.PET_GROUP_LIMIT_EXCEEDED);
        }
        if (groupRepository.existsByUserIdAndName(userId, name)) {
            throw new BusinessException(ErrorCode.PET_GROUP_NAME_DUPLICATE);
        }
        PetGroupMst g = groupRepository.save(
                PetGroupMst.of(userId, name, groupRepository.findMaxSortOrder(userId) + 1));
        return new PetGroupResponse(g.getId(), g.getName(), 0L);
    }

    @Transactional
    public PetGroupResponse rename(Long userId, Long groupId, String rawName) {
        PetGroupMst g = mine(userId, groupId);
        String name = rawName.trim();
        if (!g.getName().equals(name) && groupRepository.existsByUserIdAndName(userId, name)) {
            throw new BusinessException(ErrorCode.PET_GROUP_NAME_DUPLICATE);
        }
        g.rename(name);
        long count = list(userId).stream().filter(r -> r.id().equals(groupId))
                .findFirst().map(PetGroupResponse::petCount).orElse(0L);
        return new PetGroupResponse(g.getId(), g.getName(), count);
    }

    /** 그룹을 지운다. 든 개체는 '그룹 없음'으로 돌아갈 뿐 개체·기록은 그대로다 */
    @Transactional
    public void delete(Long userId, Long groupId) {
        PetGroupMst g = mine(userId, groupId);
        keeperRepository.clearGroup(g.getId());
        groupRepository.delete(g);
    }

    /**
     * 개체를 그룹에 넣는다 (null = 빼기). 공유받은 개체(KEEPER)도 된다 — 내 목록을 정리하는 일이라서.
     */
    @Transactional
    public void assign(Long userId, Long petId, Long groupId) {
        petKeeper.assertKeeper(userId, petId);
        if (groupId != null) mine(userId, groupId);
        PetKeeperRls row = keeperRepository.findByIdPetIdAndIdUserId(petId, userId)
                .orElseThrow(() -> new BusinessException(ErrorCode.PET_ACCESS_DENIED));
        row.changeGroup(groupId);
    }

    /** 내 그룹 id → 이름. 개체 응답에 그룹 이름을 실을 때 한 번에 받는다 */
    public Map<Long, String> namesOf(Long userId) {
        Map<Long, String> names = new HashMap<>();
        groupRepository.findAllByUserIdOrderBySortOrderAscIdAsc(userId)
                .forEach(g -> names.put(g.getId(), g.getName()));
        return names;
    }

    /** 내 개체별 그룹 id (그룹 있는 것만) */
    public Map<Long, Long> groupIdsByPet(Long userId) {
        Map<Long, Long> byPet = new HashMap<>();
        keeperRepository.findAllByIdUserId(userId).forEach(k -> {
            if (k.getGroupId() != null) byPet.put(k.getPetId(), k.getGroupId());
        });
        return byPet;
    }

    private PetGroupMst mine(Long userId, Long groupId) {
        return groupRepository.findByIdAndUserId(groupId, userId)
                .orElseThrow(() -> new BusinessException(ErrorCode.PET_GROUP_NOT_FOUND));
    }
}
