package io.bitpet.pet;

import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.service.AuthService;
import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.pet.domain.PetGender;
import io.bitpet.pet.dto.PetCreateRequest;
import io.bitpet.pet.dto.PetGroupResponse;
import io.bitpet.pet.dto.PetResponse;
import io.bitpet.pet.service.PetGroupService;
import io.bitpet.pet.service.PetKeeperService;
import io.bitpet.pet.service.PetService;
import io.bitpet.support.IntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * 개체 그룹 (V5) — 사람마다 따로, 1개체 1그룹, 그룹을 지워도 개체는 그대로.
 */
class PetGroupIntegrationTest extends IntegrationTestBase {

    private static final AtomicInteger SEQ = new AtomicInteger();

    @Autowired private AuthService authService;
    @Autowired private PetService petService;
    @Autowired private PetGroupService groupService;
    @Autowired private PetKeeperService petKeeper;

    @Test
    void 그룹에_넣으면_목록과_상세에_그룹이_실린다() {
        Long user = signup();
        Long a = createPet(user, "가", null);
        Long b = createPet(user, "나", null);
        PetGroupResponse rack = groupService.create(user, "  1번 랙 ");

        assertThat(rack.name()).isEqualTo("1번 랙");
        groupService.assign(user, a, rack.id());

        PetResponse pa = petService.get(user, a);
        assertThat(pa.groupId()).isEqualTo(rack.id());
        assertThat(pa.groupName()).isEqualTo("1번 랙");
        assertThat(find(user, b).groupId()).isNull();
        assertThat(find(user, a).groupName()).isEqualTo("1번 랙");
        assertThat(groupService.list(user)).extracting(PetGroupResponse::petCount).containsExactly(1L);
    }

    @Test
    void 등록하면서_그룹을_고를_수_있고_다른_그룹으로_옮기면_하나만_남는다() {
        Long user = signup();
        PetGroupResponse g1 = groupService.create(user, "브리딩");
        PetGroupResponse g2 = groupService.create(user, "판매");
        Long a = createPet(user, "가", g1.id());

        assertThat(find(user, a).groupId()).isEqualTo(g1.id());

        groupService.assign(user, a, g2.id());
        assertThat(find(user, a).groupId()).isEqualTo(g2.id());
        assertThat(groupService.list(user)).extracting(PetGroupResponse::petCount).containsExactly(0L, 1L);

        groupService.assign(user, a, null);
        assertThat(find(user, a).groupId()).isNull();
    }

    @Test
    void 그룹을_지우면_개체는_그룹_없음으로_남는다() {
        Long user = signup();
        PetGroupResponse g = groupService.create(user, "임시");
        Long a = createPet(user, "가", g.id());

        groupService.delete(user, g.id());

        assertThat(groupService.list(user)).isEmpty();
        PetResponse pa = petService.get(user, a);
        assertThat(pa.groupId()).isNull();
        assertThat(pa.groupName()).isNull();
    }

    @Test
    void 그룹은_사람마다_따로다() {
        Long owner  = signup();
        Long keeper = signup();
        Long a = createPet(owner, "가", null);
        petKeeper.registerKeeper(a, keeper);
        PetGroupResponse keeperGroup = groupService.create(keeper, "맡은 애들");

        // 공유받은 쪽도 자기 그룹에 넣을 수 있고 소유자에게는 번지지 않는다
        groupService.assign(keeper, a, keeperGroup.id());
        assertThat(find(keeper, a).groupName()).isEqualTo("맡은 애들");
        assertThat(find(owner, a).groupId()).isNull();

        // 남의 그룹에는 넣을 수 없다
        assertThatThrownBy(() -> groupService.assign(owner, a, keeperGroup.id()))
                .isInstanceOf(BusinessException.class)
                .extracting(e -> ((BusinessException) e).getErrorCode())
                .isEqualTo(ErrorCode.PET_GROUP_NOT_FOUND);
        // 같은 이름은 사람마다 따로 쓸 수 있다
        assertThat(groupService.create(owner, "맡은 애들").name()).isEqualTo("맡은 애들");
    }

    @Test
    void 같은_이름의_그룹은_한_사람에게_하나뿐() {
        Long user = signup();
        PetGroupResponse g = groupService.create(user, "A랙");
        PetGroupResponse h = groupService.create(user, "B랙");

        assertThatThrownBy(() -> groupService.create(user, "A랙"))
                .extracting(e -> ((BusinessException) e).getErrorCode())
                .isEqualTo(ErrorCode.PET_GROUP_NAME_DUPLICATE);
        assertThatThrownBy(() -> groupService.rename(user, h.id(), "A랙"))
                .extracting(e -> ((BusinessException) e).getErrorCode())
                .isEqualTo(ErrorCode.PET_GROUP_NAME_DUPLICATE);
        // 자기 이름 그대로 저장은 된다
        assertThat(groupService.rename(user, g.id(), "A랙").name()).isEqualTo("A랙");
    }

    private PetResponse find(Long userId, Long petId) {
        return petService.listByOwner(userId).stream().filter(p -> p.id().equals(petId)).findFirst().orElseThrow();
    }

    private Long signup() {
        int n = SEQ.incrementAndGet();
        return authService.signup(new SignupRequest(
                "group" + n + "@example.com", "Passw0rd!23", "groupuser" + n, null,
                true, true, true, null, false, null)).id();
    }

    private Long createPet(Long userId, String name, Long groupId) {
        return petService.create(userId, new PetCreateRequest(
                name, null, null, PetGender.MALE, null, null, null, null, null, null, null,
                120.0, null, null, null, null, groupId)).id();
    }
}
