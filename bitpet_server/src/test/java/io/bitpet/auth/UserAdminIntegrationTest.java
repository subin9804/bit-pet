package io.bitpet.auth;

import io.bitpet.auth.dto.ChildCreateRequest;
import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.dto.UserAdminResponse;
import io.bitpet.auth.service.AuthService;
import io.bitpet.auth.service.GuardianService;
import io.bitpet.auth.service.UserAdminService;
import io.bitpet.support.IntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;

import java.time.LocalDate;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;

/** 관리 페이지 회원 목록 (2026-12-09) — 이메일 가림 · 검색 · 자녀 연결 · 탈퇴 제외 */
class UserAdminIntegrationTest extends IntegrationTestBase {

    private static final AtomicInteger SEQ = new AtomicInteger();

    @Autowired private AuthService authService;
    @Autowired private GuardianService guardianService;
    @Autowired private UserAdminService userAdminService;

    @Test
    void email_is_masked_and_never_sent_in_full() {
        int n = SEQ.incrementAndGet();
        Long id = signup("uadmmask" + n + "@example.com", "uadmmask" + n);

        UserAdminResponse u = one("#" + id);

        assertThat(u.maskedEmail()).isEqualTo("ua***@example.com");
        assertThat(u.nickname()).isEqualTo("uadmmask" + n);
        assertThat(u.loginProviders()).isEmpty();
    }

    @Test
    void email_search_needs_the_whole_address() {
        int n = SEQ.incrementAndGet();
        String email = "uadmfind" + n + "@example.com";
        Long id = signup(email, "uadmfind" + n);

        assertThat(one(email.toUpperCase()).id()).isEqualTo(id);
        // 일부만 넣으면 안 나온다 — 가린 이메일을 한 글자씩 맞혀 보는 데 쓰이지 않게
        assertThat(list("uadmfind" + n + "@example").getTotalElements()).isZero();
    }

    @Test
    void shows_children_and_guardian() {
        int n = SEQ.incrementAndGet();
        Long guardian = signup("uadmg" + n + "@example.com", "uadmg" + n);
        Long child = guardianService.createChild(guardian, new ChildCreateRequest(
                "uadmkid" + n + "@example.com", "Passw0rd!23", "uadmkid" + n, null,
                LocalDate.now().minusYears(10), true, false, null, null)).id();

        assertThat(one("#" + guardian).children()).extracting(UserAdminResponse.Link::id).containsExactly(child);
        assertThat(one("#" + child).guardian().id()).isEqualTo(guardian);
    }

    @Test
    void withdrawn_hidden_by_default_and_anonymous_when_shown() {
        int n = SEQ.incrementAndGet();
        Long id = signup("uadmbye" + n + "@example.com", "uadmbye" + n);
        authService.withdraw(id, false);

        assertThat(list("#" + id).getTotalElements()).isZero();
        UserAdminResponse u = userAdminService.list("#" + id, true, PageRequest.of(0, 20)).getContent().get(0);
        assertThat(u.deletedAt()).isNotNull();
        assertThat(u.nickname()).isNull();
        assertThat(u.maskedEmail()).isNull();
    }

    private Page<UserAdminResponse> list(String q) {
        return userAdminService.list(q, false, PageRequest.of(0, 20));
    }

    private UserAdminResponse one(String q) {
        Page<UserAdminResponse> p = list(q);
        assertThat(p.getTotalElements()).isEqualTo(1);
        return p.getContent().get(0);
    }

    private Long signup(String email, String nickname) {
        return authService.signup(new SignupRequest(
                email, "Passw0rd!23", nickname, null, true, true, true, null, false, null)).id();
    }
}
