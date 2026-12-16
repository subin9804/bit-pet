package io.bitpet.pet;

import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.service.AuthService;
import io.bitpet.common.exception.BusinessException;
import io.bitpet.pet.domain.PetGender;
import io.bitpet.pet.dto.PetCreateRequest;
import io.bitpet.pet.service.PetService;
import io.bitpet.pet.share.domain.ShareInviteType;
import io.bitpet.pet.share.dto.BulkShareInviteRequest;
import io.bitpet.pet.share.dto.ShareInvitationBatchResponse;
import io.bitpet.pet.share.service.PetSharingService;
import io.bitpet.support.IntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/** 보낸 공유 초대함 (2026-12-16) — 배치로 묶어 보이고, 보낸 사람만 배치째 취소할 수 있다. */
class PetSentInvitationIntegrationTest extends IntegrationTestBase {

    private static final AtomicInteger SEQ = new AtomicInteger();

    @Autowired private AuthService authService;
    @Autowired private PetService petService;
    @Autowired private PetSharingService sharingService;

    @Test
    void 보낸_초대는_배치로_묶여_보이고_배치째_취소된다() {
        Long owner = signup();
        Long target = signup();
        Long a = createPet(owner, "레오");
        Long b = createPet(owner, "루나");
        sharingService.inviteBulk(owner, new BulkShareInviteRequest(
                codeOf(target), ShareInviteType.SHARE, List.of(a, b)));

        List<ShareInvitationBatchResponse> sent = sharingService.listSentBatches(owner);
        assertThat(sent).singleElement().satisfies(batch -> {
            assertThat(batch.inviteeUserId()).isEqualTo(target);
            assertThat(batch.pets()).extracting(ShareInvitationBatchResponse.PetItem::petName)
                    .containsExactlyInAnyOrder("레오", "루나");
        });
        // 받은 사람의 보낸 함엔 없다
        assertThat(sharingService.listSentBatches(target)).isEmpty();

        // 남이 취소할 수 없다
        var batchId = sent.get(0).batchId();
        assertThatThrownBy(() -> sharingService.cancelBatch(target, batchId))
                .isInstanceOf(BusinessException.class);

        sharingService.cancelBatch(owner, batchId);
        assertThat(sharingService.listSentBatches(owner)).isEmpty();
        assertThat(sharingService.listReceivedBatches(target)).isEmpty();
    }

    private Long signup() {
        int n = SEQ.incrementAndGet();
        return authService.signup(new SignupRequest(
                "sentinv" + n + "@example.com", "Passw0rd!23", "sentinv" + n, null,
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
