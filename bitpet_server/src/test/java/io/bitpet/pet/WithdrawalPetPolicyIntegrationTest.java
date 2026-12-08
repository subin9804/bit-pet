package io.bitpet.pet;

import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.dto.UpdateMeRequest;
import io.bitpet.auth.service.AuthService;
import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.pet.domain.PetGender;
import io.bitpet.pet.domain.PetKeeperRls;
import io.bitpet.pet.domain.PetKeeperRole;
import io.bitpet.pet.domain.PetMst;
import io.bitpet.pet.domain.RelationType;
import io.bitpet.pet.dto.GenealogyResponse;
import io.bitpet.pet.dto.PetCreateRequest;
import io.bitpet.pet.dto.PetRelationRequest;
import io.bitpet.pet.dto.PetResponse;
import io.bitpet.pet.repository.PetKeeperRlsRepository;
import io.bitpet.pet.repository.PetMstRepository;
import io.bitpet.pet.service.PetService;
import io.bitpet.pet.service.PetWithdrawalService;
import io.bitpet.support.IntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.jdbc.core.JdbcTemplate;

import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * 회원 탈퇴 시 개체 처리 정책 검증.
 *
 * <p>물리 삭제가 섞여 있어 소프트 삭제 전제의 리포지토리 조회만으로는 확인이 안 된다.
 * 행이 정말 사라졌는지는 JdbcTemplate 로 직접 센다.
 */
class WithdrawalPetPolicyIntegrationTest extends IntegrationTestBase {

    private static final AtomicInteger SEQ = new AtomicInteger();

    @Autowired private AuthService authService;
    @Autowired private PetService petService;
    @Autowired private PetWithdrawalService withdrawalService;
    @Autowired private PetMstRepository petRepository;
    @Autowired private PetKeeperRlsRepository keeperRepository;
    @Autowired private JdbcTemplate jdbc;

    // -------------------------------------------------------------------------

    @Test
    void 참조가_없으면_개체와_기록이_전부_사라진다() {
        Long owner = signup();
        Long father = createPet(owner, "아빠", PetGender.MALE);
        Long child  = createPet(owner, "새끼", PetGender.UNKNOWN);
        // 자기 개체끼리 연결 — 이걸 참조로 세면 개체가 통째로 남아 쓰레기가 된다
        petService.addRelation(owner, new PetRelationRequest(father, child, RelationType.FATHER));

        authService.withdraw(owner, true);

        assertThat(petRowCount(father)).isZero();
        assertThat(petRowCount(child)).isZero();
        assertThat(count("SELECT COUNT(*) FROM pet_relation_rls WHERE parent_pet_id = ?", father)).isZero();
        assertThat(count("SELECT COUNT(*) FROM weight_dtl WHERE pet_id = ?", father)).isZero();
        assertThat(count("SELECT COUNT(*) FROM pet_keeper_rls WHERE pet_id = ?", father)).isZero();
    }

    @Test
    void 남의_가계도가_참조하면_익명화되어_남는다() {
        Long owner   = signup();
        Long breeder = signup();
        Long father  = createPet(owner, "아빠", PetGender.MALE);
        Long child   = createPet(breeder, "남의새끼", PetGender.UNKNOWN);
        petService.addRelation(breeder, new PetRelationRequest(father, child, RelationType.FATHER));

        authService.withdraw(owner, true);

        PetMst orphan = petRepository.findById(father).orElseThrow();
        assertThat(orphan.getName()).isEqualTo("아빠");      // 혈통 식별의 핵심 — 반드시 남는다
        assertThat(orphan.getUserId()).isNull();
        assertThat(orphan.isOrphaned()).isTrue();
        // 사육 기록은 전부 지운다
        assertThat(count("SELECT COUNT(*) FROM weight_dtl WHERE pet_id = ?", father)).isZero();
        assertThat(count("SELECT COUNT(*) FROM pet_keeper_rls WHERE pet_id = ?", father)).isZero();
        // 남의 가계도는 그대로
        assertThat(count("SELECT COUNT(*) FROM pet_relation_rls WHERE parent_pet_id = ?", father)).isEqualTo(1);

        GenealogyResponse genealogy = petService.getGenealogy(breeder, child);
        assertThat(genealogy.parents()).hasSize(1);
        assertThat(genealogy.parents().get(0).name()).isEqualTo("아빠");
        assertThat(genealogy.parents().get(0).owner().isOrphaned()).isTrue();
    }

    @Test
    void 고아_개체는_부모로_새로_걸_수_없고_참조가_끊기면_배치가_지운다() {
        Long owner   = signup();
        Long breeder = signup();
        Long father  = createPet(owner, "아빠", PetGender.MALE);
        Long child   = createPet(breeder, "남의새끼", PetGender.UNKNOWN);
        petService.addRelation(breeder, new PetRelationRequest(father, child, RelationType.FATHER));
        authService.withdraw(owner, true);

        // 신규 참조 차단 — API 레벨에서 막아야 한다
        Long another = createPet(breeder, "다른새끼", PetGender.UNKNOWN);
        assertThatThrownBy(() ->
                petService.addRelation(breeder, new PetRelationRequest(father, another, RelationType.FATHER)))
                .isInstanceOf(BusinessException.class)
                .extracting("errorCode").isEqualTo(ErrorCode.PET_ORPHANED);

        // 부모 선택용 일련번호 검색에서도 빠진다
        String serial = jdbc.queryForObject("SELECT serial_no FROM pet_mst WHERE id = ?", String.class, father);
        assertThatThrownBy(() -> petService.findCardBySerial(breeder, serial))
                .isInstanceOf(BusinessException.class)
                .extracting("errorCode").isEqualTo(ErrorCode.PET_NOT_FOUND);

        // 참조가 남아 있는 동안은 배치가 손대지 않는다
        withdrawalService.cleanupUnreferencedOrphans(100);
        assertThat(petRowCount(father)).isEqualTo(1);

        // 마지막 참조가 끊기면 자연 소멸
        Long relationId = jdbc.queryForObject(
                "SELECT id FROM pet_relation_rls WHERE parent_pet_id = ?", Long.class, father);
        petService.deleteRelation(breeder, relationId);

        assertThat(withdrawalService.cleanupUnreferencedOrphans(100)).isEqualTo(1);
        assertThat(petRowCount(father)).isZero();
    }

    @Test
    void 닉네임_비공개면_비공개로_치환되고_userId를_내리지_않는다() {
        Long owner   = signup();
        Long breeder = signup();
        authService.updateMe(owner, new UpdateMeRequest(null, null, null, false, null));

        Long father = createPet(owner, "아빠", PetGender.MALE);
        Long child  = createPet(breeder, "남의새끼", PetGender.UNKNOWN);
        petService.addRelation(breeder, new PetRelationRequest(father, child, RelationType.FATHER));

        var parent = petService.getGenealogy(breeder, child).parents().get(0);
        assertThat(parent.owner().nickname()).isEqualTo("비공개");
        assertThat(parent.owner().userId()).isNull();
        assertThat(parent.owner().isOrphaned()).isFalse();   // 주인은 있다. 밝히지 않을 뿐이다
        assertThat(parent.name()).isEqualTo("아빠");          // 개체명은 항상 노출

        // 프로필은 열리지만(커뮤니티에선 닉네임이 보인다) 개체는 비운다 — 2026-11-23
        var profile = petService.getUserProfile(breeder, owner);
        assertThat(profile.petsHidden()).isTrue();
        assertThat(profile.publicPets()).isEmpty();
    }

    @Test
    void 공유_개체는_넘기기를_고르면_기록째_공동사육자에게_간다() {
        Long owner  = signup();
        Long keeper = signup();
        Long petId  = createPet(owner, "같이보던개체", PetGender.MALE);
        share(petId, keeper);

        // 미리보기가 실제 이전 대상과 같은 사람을 가리켜야 한다
        var preview = authService.previewWithdraw(owner);
        assertThat(preview.sharedPets()).hasSize(1);
        assertThat(preview.sharedPets().get(0).petName()).isEqualTo("같이보던개체");
        assertThat(preview.sharedPets().get(0).recipientUserId()).isEqualTo(keeper);

        authService.withdraw(owner, true);

        assertThat(petRowCount(petId)).isEqualTo(1);
        assertThat(petRepository.findById(petId).orElseThrow().getUserId()).isEqualTo(keeper);
        assertThat(jdbc.queryForObject("SELECT count(*) FROM pet_owner_transfer_hst WHERE pet_id = ?"
                + " AND from_user_id = " + owner + " AND to_user_id = " + keeper + " AND reason = 'WITHDRAWAL'",
                Integer.class, petId)).isEqualTo(1);
        assertThat(count("SELECT COUNT(*) FROM pet_keeper_rls WHERE pet_id = ? AND role = 'OWNER'"
                + " AND user_id = " + keeper, petId)).isEqualTo(1);
        // 탈퇴자 사육자 행만 빠진다
        assertThat(count("SELECT COUNT(*) FROM pet_keeper_rls WHERE pet_id = ? AND user_id = "
                + owner, petId)).isZero();
        // 기록은 그대로 따라간다 — 기록 없는 개체를 넘기는 건 넘기는 의미가 없다
        assertThat(count("SELECT COUNT(*) FROM weight_dtl WHERE pet_id = ?", petId)).isEqualTo(1);
    }

    @Test
    void 공유_개체도_넘기지_않기를_고르면_삭제된다() {
        Long owner  = signup();
        Long keeper = signup();
        Long petId  = createPet(owner, "같이보던개체", PetGender.MALE);
        share(petId, keeper);

        authService.withdraw(owner, false);

        assertThat(petRowCount(petId)).isZero();
        assertThat(count("SELECT COUNT(*) FROM pet_keeper_rls WHERE pet_id = ?", petId)).isZero();
        assertThat(count("SELECT COUNT(*) FROM weight_dtl WHERE pet_id = ?", petId)).isZero();
    }

    // -------------------------------------------------------------------------

    /** 공동 사육자 추가 — 초대 플로우를 거치지 않고 결과 상태만 만든다 */
    private void share(Long petId, Long keeperUserId) {
        keeperRepository.save(PetKeeperRls.of(petId, keeperUserId, PetKeeperRole.KEEPER));
    }

    private Long signup() {
        int n = SEQ.incrementAndGet();
        // 뒤 4개는 약관 동의 — 필수 3종(이용약관·개인정보·만14세) 동의, 마케팅 미동의.
        // 필수 항목이 true 가 아니면 @AssertTrue 가 걸려 가입 자체가 400 이다.
        return authService.signup(new SignupRequest(
                "withdraw" + n + "@example.com", "Passw0rd!23", "user" + n, null,
                true, true, true, null, false, null)).id();
    }

    private Long createPet(Long userId, String name, PetGender gender) {
        PetResponse res = petService.create(userId, new PetCreateRequest(
                name, null, null, gender, null, null, null, null, null, null, null,
                120.0, null, null, null, null));
        return res.id();
    }

    private int petRowCount(Long petId) {
        return count("SELECT COUNT(*) FROM pet_mst WHERE id = ?", petId);
    }

    private int count(String sql, Object arg) {
        Integer n = jdbc.queryForObject(sql, Integer.class, arg);
        return n == null ? 0 : n;
    }
}
