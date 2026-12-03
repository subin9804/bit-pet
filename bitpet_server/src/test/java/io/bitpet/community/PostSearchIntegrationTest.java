package io.bitpet.community;

import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.service.AuthService;
import io.bitpet.community.dto.PostCreateRequest;
import io.bitpet.community.dto.PostFeedResponse;
import io.bitpet.community.dto.PostSummaryResponse;
import io.bitpet.community.repository.PostCategoryCdRepository;
import io.bitpet.community.repository.PostMstRepository;
import io.bitpet.community.service.BlockService;
import io.bitpet.community.service.KidsBoardPolicy;
import io.bitpet.community.service.PostService;
import io.bitpet.support.IntegrationTestBase;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.transaction.support.TransactionTemplate;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * 커뮤니티 검색 (2026-12-03). 제목+본문, 대소문자 무시, 피드와 같은 커서 무한스크롤.
 * 검색어에 테스트마다 다른 토큰을 넣어 다른 테스트의 글과 섞이지 않게 한다.
 */
class PostSearchIntegrationTest extends IntegrationTestBase {

    private static final AtomicInteger SEQ = new AtomicInteger();

    @Autowired private AuthService authService;
    @Autowired private PostService postService;
    @Autowired private PostMstRepository postRepository;
    @Autowired private PostCategoryCdRepository categoryRepository;
    @Autowired private BlockService blockService;
    @Autowired private TransactionTemplate tx;

    @Test
    void 제목이나_본문에_든_글만_대소문자_무시하고_찾는다() {
        Long user = signup();
        Long cat = generalCategoryId();
        String token = "Zq" + SEQ.incrementAndGet() + "x";
        Long inTitle = write(user, cat, "레오파드 " + token + " 탈피", "본문");
        Long inBody = write(user, cat, "질문", "어제 " + token.toUpperCase() + " 봤어요");
        write(user, cat, "상관없는 글", "아무 내용");

        PostFeedResponse r = postService.listPosts(user, null, null, 20, "  " + token.toLowerCase() + " ");
        assertThat(ids(r)).containsExactly(inBody, inTitle);
        assertThat(r.hasMore()).isFalse();
    }

    @Test
    void 결과가_많으면_커서로_이어서_겹치지_않게_받는다() {
        Long user = signup();
        Long cat = generalCategoryId();
        String token = "pg" + SEQ.incrementAndGet() + "k";
        List<Long> written = new ArrayList<>();
        for (int i = 0; i < 5; i++) written.add(write(user, cat, "글" + i + " " + token, "본문"));

        List<Long> seen = new ArrayList<>();
        PostFeedResponse page = postService.listPosts(user, cat, null, 2, token);
        seen.addAll(ids(page));
        while (page.hasMore()) {
            page = postService.listPosts(user, cat, page.nextCursor(), 2, token);
            seen.addAll(ids(page));
        }
        assertThat(seen).containsExactlyElementsOf(written.reversed());
    }

    @Test
    void 퍼센트_밑줄은_글자_그대로_찾고_가린_글과_차단한_사람_글은_빠진다() {
        Long me = signup();
        Long other = signup();
        Long cat = generalCategoryId();
        String token = "esc" + SEQ.incrementAndGet();
        Long percent = write(me, cat, token + " 100%_완료", "본문");
        write(me, cat, token + " 100점", "본문");           // '%' 가 와일드카드면 걸린다
        Long blinded = write(me, cat, token + " 100%_가림", "본문");
        tx.executeWithoutResult(s -> postRepository.findById(blinded).orElseThrow().setBlinded(true, me));
        write(other, cat, token + " 100%_차단", "본문");
        blockService.block(me, other);

        assertThat(ids(postService.listPosts(me, null, null, 20, token + " 100%_"))).containsExactly(percent);
    }

    @Test
    void 빈_검색어는_보통_피드다() {
        Long user = signup();
        Long cat = generalCategoryId();
        Long id = write(user, cat, "보통 글", "본문");
        assertThat(ids(postService.listPosts(user, cat, null, 5, "   "))).contains(id);
    }

    // -------------------------------------------------------------------------

    private List<Long> ids(PostFeedResponse r) {
        return r.content().stream().map(PostSummaryResponse::id).toList();
    }

    private Long write(Long user, Long category, String title, String content) {
        return postService.createPost(user, new PostCreateRequest(category, title, content)).id();
    }

    private Long generalCategoryId() {
        return categoryRepository.findAllByOrderByDisplayOrderAsc().stream()
                .filter(c -> !"NOTICE".equals(c.getCode())
                        && !KidsBoardPolicy.KIDS_CATEGORY_CODE.equals(c.getCode()))
                .findFirst().orElseThrow().getId();
    }

    private Long signup() {
        int n = SEQ.incrementAndGet();
        return authService.signup(new SignupRequest(
                "search" + n + "@example.com", "Passw0rd!23", "search" + n, null,
                true, true, true, null, false, null)).id();
    }
}
