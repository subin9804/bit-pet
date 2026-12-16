package io.bitpet.nfc;

import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.dto.UpdateMeRequest;
import io.bitpet.auth.service.AuthService;
import io.bitpet.nfc.service.NfcTagService;
import io.bitpet.pet.domain.PetGender;
import io.bitpet.pet.domain.RelationType;
import io.bitpet.pet.dto.PetCreateRequest;
import io.bitpet.pet.dto.PetRelationRequest;
import io.bitpet.pet.service.PetService;
import io.bitpet.support.IntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * 웹 페이지 — 이름표(/t) · 공개 개체(/p) · 사육자 프로필(/u) (2026-12-07).
 *
 * <p>로그인 없이 열리는 페이지라 "무엇이 <b>안</b> 나가는가"가 핵심이다 — 비공개 부모의 링크,
 * 비공개 개체의 /p 페이지, 닉네임을 감춘 사람의 /u 페이지.
 */
class LandingPageIntegrationTest extends IntegrationTestBase {

    private static final AtomicInteger SEQ = new AtomicInteger();

    @Autowired private AuthService authService;
    @Autowired private PetService petService;
    @Autowired private NfcTagService nfcTagService;
    @Autowired private JdbcTemplate jdbc;
    @Autowired private io.bitpet.record.repository.WeightDtlRepository weightRepository;

    @Test
    void 이름표_페이지에_몸무게와_사육자_링크와_공개_부모_링크가_실린다() throws Exception {
        Long owner  = signup();
        Long father = createPet(owner, "공개아빠", PetGender.MALE);
        Long mother = createPet(owner, "비공개엄마", PetGender.FEMALE);
        Long child  = createPet(owner, "아기", PetGender.FEMALE);
        makePublic(father);
        petService.addRelation(owner, new PetRelationRequest(father, child, RelationType.FATHER));
        petService.addRelation(owner, new PetRelationRequest(mother, child, RelationType.MOTHER));
        weightRepository.save(io.bitpet.record.domain.WeightDtl.builder().petId(child)
                .weightG(new BigDecimal("52.5")).measuredAt(Instant.now().plusSeconds(60)).build());
        authService.updateMe(owner, new UpdateMeRequest(null, null, null, null, "  레오파드게코 10년째  "));
        String tag = issueTag();
        nfcTagService.bind(owner, tag, child, false);

        String html = page("/t/" + tag, 200);

        assertThat(html).contains("아기").contains("52.5g");
        assertThat(html).doesNotContain("마지막 기록");
        assertThat(html).contains("href=\"/u/" + owner + "\"");
        String fatherSerial = serialOf(father);
        String motherSerial = serialOf(mother);
        assertThat(html).contains("href=\"/p/" + fatherSerial + "\"");
        // 비공개 부모는 이름만 — 링크가 붙으면 안 된다
        assertThat(html).contains("비공개엄마").doesNotContain("/p/" + motherSerial);

        // 공개 아빠 페이지는 열리고, 비공개 엄마 페이지는 안 열린다
        assertThat(page("/p/" + fatherSerial, 200)).contains("공개아빠");
        assertThat(page("/p/" + motherSerial, 404)).doesNotContain("비공개엄마");

        // 사육자 프로필 — 자기소개(앞뒤 공백 정리)와 공개 개체만
        String profile = page("/u/" + owner, 200);
        assertThat(profile).contains("레오파드게코 10년째").doesNotContain("  레오파드게코");
        assertThat(profile).contains("공개아빠").doesNotContain("비공개엄마").doesNotContain(">아기<");
    }

    @Test
    void 닉네임을_감추면_사육자_링크도_프로필_페이지도_없다() throws Exception {
        Long owner = signup();
        Long pet   = createPet(owner, "숨은주인개체", PetGender.MALE);
        String tag = issueTag();
        nfcTagService.bind(owner, tag, pet, false);
        authService.updateMe(owner, new UpdateMeRequest(null, null, null, false, null));

        String html = page("/t/" + tag, 200);
        assertThat(html).contains("비공개").doesNotContain("/u/" + owner);
        page("/u/" + owner, 404);
        page("/u/not-a-number", 404);
    }

    @Test
    void 개체_메모는_공개_개체만_실리고_HTML은_이스케이프된다() throws Exception {
        Long owner = signup();
        Long pub   = createPet(owner, "메모공개", PetGender.MALE);
        Long priv  = createPet(owner, "메모비공개", PetGender.FEMALE);
        jdbc.update("UPDATE pet_mst SET description = ? WHERE id IN (?, ?)",
                "순둥이 <b>핸들링</b> 가능", pub, priv);
        makePublic(pub);
        String pubTag = issueTag();
        String privTag = issueTag();
        nfcTagService.bind(owner, pubTag, pub, false);
        nfcTagService.bind(owner, privTag, priv, false);

        String pubHtml = page("/t/" + pubTag, 200);
        assertThat(pubHtml).contains("메모").contains("순둥이 &lt;b&gt;핸들링&lt;/b&gt; 가능")
                .doesNotContain("<b>핸들링");
        assertThat(page("/p/" + serialOf(pub), 200)).contains("순둥이");
        // 비공개 개체는 태그로 열려도 메모가 없다
        assertThat(page("/t/" + privTag, 200)).contains("메모비공개").doesNotContain("순둥이");
    }

    @Test
    void 가계도_공개_프로필은_공개_개체만_열리고_비공개_부모는_일련번호가_없다() {
        Long owner  = signup();
        Long viewer = signup();
        Long father = createPet(owner, "프로필아빠", PetGender.MALE);
        Long mother = createPet(owner, "프로필엄마", PetGender.FEMALE);
        makePublic(father);
        petService.addRelation(owner, new PetRelationRequest(mother, father, RelationType.MOTHER));

        var profile = nfcTagService.publicProfile(viewer, father);
        assertThat(profile.pet().name()).isEqualTo("프로필아빠");
        assertThat(profile.pet().serialNo()).isEqualTo(serialOf(father));
        // 비공개 부모 카드 — 이름은 있지만 일련번호는 남에게 안 간다
        assertThat(profile.parents()).singleElement().satisfies(p -> {
            assertThat(p.name()).isEqualTo("프로필엄마");
            assertThat(p.serialNo()).isNull();
        });
        // 사육자 본인에게는 비공개 개체도 일련번호가 간다
        assertThat(nfcTagService.publicProfile(owner, mother).pet().serialNo()).isEqualTo(serialOf(mother));

        org.assertj.core.api.Assertions.assertThatThrownBy(() -> nfcTagService.publicProfile(viewer, mother))
                .isInstanceOf(io.bitpet.common.exception.BusinessException.class);
    }

    private String page(String path, int expected) throws Exception {
        return mockMvc.perform(get(path))
                .andExpect(status().is(expected))
                .andReturn().getResponse().getContentAsString(java.nio.charset.StandardCharsets.UTF_8);
    }

    private void makePublic(Long petId) {
        jdbc.update("UPDATE pet_mst SET private_yn = 'N' WHERE id = ?", petId);
    }

    private String serialOf(Long petId) {
        return jdbc.queryForObject("SELECT serial_no FROM pet_mst WHERE id = ?", String.class, petId);
    }

    private String issueTag() {
        return nfcTagService.issueStock(1, null, "TEST").get(0);
    }

    private Long signup() {
        int n = SEQ.incrementAndGet();
        return authService.signup(new SignupRequest(
                "landing" + n + "@example.com", "Passw0rd!23", "landing" + n, null,
                true, true, true, null, false, null)).id();
    }

    private Long createPet(Long userId, String name, PetGender gender) {
        return petService.create(userId, new PetCreateRequest(
                name, null, null, gender, null, null, null, null, null, null, null,
                120.0, null, null, null, null)).id();
    }
}
