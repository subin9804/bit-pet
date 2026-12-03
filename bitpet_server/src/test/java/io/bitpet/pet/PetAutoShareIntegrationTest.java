package io.bitpet.pet;

import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.service.AuthService;
import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.pet.domain.PetGender;
import io.bitpet.pet.dto.PetCreateRequest;
import io.bitpet.pet.repository.PetKeeperRlsRepository;
import io.bitpet.pet.service.PetService;
import io.bitpet.pet.share.domain.ShareInviteType;
import io.bitpet.pet.share.dto.SharePartnerResponse;
import io.bitpet.pet.share.dto.ShareInvitationResponse;
import io.bitpet.pet.share.dto.ShareInviteRequest;
import io.bitpet.pet.share.service.PetSharingService;
import io.bitpet.support.IntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * 새 개체 자동 공유 (V2, 2026-12-03). 함께 키우는 사람에게만 켤 수 있고, 켜면 이후 새 개체가
 * 초대 없이 바로 붙는다. 상대가 스스로 나가거나 공유한 개체가 하나도 안 남으면 꺼진다.
 */
class PetAutoShareIntegrationTest extends IntegrationTestBase {

    private static final AtomicInteger SEQ = new AtomicInteger();

    @Autowired private AuthService authService;
    @Autowired private PetService petService;
    @Autowired private PetSharingService sharingService;
    @Autowired private PetKeeperRlsRepository keeperRepository;

    @Test
    void 함께_키우지_않는_사람에게는_켤_수_없다() {
        Long owner = signup();
        Long stranger = signup();
        createPet(owner, "레오");

        assertThatThrownBy(() -> sharingService.setAutoShare(owner, stranger, true))
                .isInstanceOf(BusinessException.class)
                .extracting(e -> ((BusinessException) e).getErrorCode())
                .isEqualTo(ErrorCode.SHARE_AUTO_NOT_PARTNER);
    }

    @Test
    void 켜면_새_개체가_바로_붙고_지금_있는_개체는_그대로다() {
        Long owner = signup();
        Long partner = signup();
        Long shared = createPet(owner, "레오");
        Long notShared = createPet(owner, "루나");
        share(owner, partner, shared);

        sharingService.setAutoShare(owner, partner, true);
        Long fresh = createPet(owner, "모카");

        assertThat(keeperRepository.existsByIdPetIdAndIdUserId(fresh, partner)).isTrue();
        assertThat(keeperRepository.existsByIdPetIdAndIdUserId(notShared, partner)).isFalse();

        List<SharePartnerResponse> partners = sharingService.listPartners(owner);
        assertThat(partners).singleElement().satisfies(p -> {
            assertThat(p.userId()).isEqualTo(partner);
            assertThat(p.sharedPetCount()).isEqualTo(2);
            assertThat(p.autoShare()).isTrue();
        });
    }

    @Test
    void 끄면_새_개체는_붙지_않는다() {
        Long owner = signup();
        Long partner = signup();
        share(owner, partner, createPet(owner, "레오"));
        sharingService.setAutoShare(owner, partner, true);
        sharingService.setAutoShare(owner, partner, false);

        Long fresh = createPet(owner, "모카");
        assertThat(keeperRepository.existsByIdPetIdAndIdUserId(fresh, partner)).isFalse();
    }

    @Test
    void 상대가_스스로_나가면_자동_공유가_꺼진다() {
        Long owner = signup();
        Long partner = signup();
        Long a = createPet(owner, "레오");
        Long b = createPet(owner, "루나");
        share(owner, partner, a);
        share(owner, partner, b);
        sharingService.setAutoShare(owner, partner, true);

        sharingService.leave(partner, a);   // 하나만 나가도 '그만 받겠다'로 본다

        Long fresh = createPet(owner, "모카");
        assertThat(keeperRepository.existsByIdPetIdAndIdUserId(fresh, partner)).isFalse();
        assertThat(sharingService.listPartners(owner)).singleElement()
                .satisfies(p -> assertThat(p.autoShare()).isFalse());
    }

    @Test
    void 소유자가_마지막_공유를_해제하면_자동_공유도_꺼진다() {
        Long owner = signup();
        Long partner = signup();
        Long a = createPet(owner, "레오");
        Long b = createPet(owner, "루나");
        share(owner, partner, a);
        share(owner, partner, b);
        sharingService.setAutoShare(owner, partner, true);

        sharingService.revokeKeeper(owner, a, partner);
        assertThat(sharingService.listPartners(owner)).singleElement()
                .satisfies(p -> assertThat(p.autoShare()).isTrue());   // 아직 b 가 남았다

        sharingService.revokeKeeper(owner, b, partner);
        assertThat(sharingService.listPartners(owner)).isEmpty();
        Long fresh = createPet(owner, "모카");
        assertThat(keeperRepository.existsByIdPetIdAndIdUserId(fresh, partner)).isFalse();
    }

    @Test
    void 분양받은_개체도_자동_공유_상대에게_붙는다() {
        Long owner = signup();
        Long partner = signup();
        Long seller = signup();
        share(owner, partner, createPet(owner, "레오"));
        sharingService.setAutoShare(owner, partner, true);

        Long bought = createPet(seller, "보리");
        ShareInvitationResponse inv = sharingService.invite(seller, bought,
                new ShareInviteRequest(codeOf(owner), ShareInviteType.TRANSFER));
        sharingService.accept(owner, inv.id());

        assertThat(keeperRepository.existsByIdPetIdAndIdUserId(bought, partner)).isTrue();
        assertThat(keeperRepository.existsByIdPetIdAndIdUserId(bought, seller)).isFalse();
    }

    // -------------------------------------------------------------------------

    private void share(Long owner, Long target, Long petId) {
        ShareInvitationResponse inv = sharingService.invite(owner, petId,
                new ShareInviteRequest(codeOf(target), ShareInviteType.SHARE));
        sharingService.accept(target, inv.id());
    }

    private Long signup() {
        int n = SEQ.incrementAndGet();
        return authService.signup(new SignupRequest(
                "auto" + n + "@example.com", "Passw0rd!23", "autouser" + n, null,
                true, true, true, null, false, null)).id();
    }

    private String codeOf(Long userId) {
        return sharingService.myShareCode(userId).shareCode();
    }

    private Long createPet(Long userId, String name) {
        return petService.create(userId, new PetCreateRequest(
                name, null, null, PetGender.MALE, null, null, null, null, null, null, null,
                120.0, null, null, null, null)).id();
    }
}
