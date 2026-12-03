package io.bitpet.community.service;

import io.bitpet.auth.domain.AdminRole;
import io.bitpet.auth.domain.UserMst;
import io.bitpet.auth.repository.AdminRoleRlsRepository;
import io.bitpet.auth.repository.UserMstRepository;
import io.bitpet.auth.service.AdminGuard;
import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.community.domain.PostCommentDtl;
import io.bitpet.community.domain.PostLikeRls;
import io.bitpet.community.domain.PostMst;
import io.bitpet.community.domain.PostPhotoDtl;
import io.bitpet.community.dto.CommentCreateRequest;
import io.bitpet.community.dto.CommentResponse;
import io.bitpet.community.dto.CommentUpdateRequest;
import io.bitpet.community.dto.LikeToggleResponse;
import io.bitpet.community.dto.MyCommentResponse;
import io.bitpet.community.dto.PostCategoryResponse;
import io.bitpet.community.dto.PostCreateRequest;
import io.bitpet.community.dto.PostDetailResponse;
import io.bitpet.community.dto.PostFeedResponse;
import io.bitpet.community.dto.PostPhotoPresignResponse;
import io.bitpet.community.dto.PostPhotoRegisterRequest;
import io.bitpet.community.dto.PostPhotoResponse;
import io.bitpet.community.dto.PostSummaryResponse;
import io.bitpet.community.dto.PostUpdateRequest;
import io.bitpet.community.repository.PostCategoryCdRepository;
import io.bitpet.community.repository.PostCommentDtlRepository;
import io.bitpet.community.repository.PostLikeRlsRepository;
import io.bitpet.community.repository.PostMstRepository;
import io.bitpet.community.repository.PostPhotoDtlRepository;
import io.bitpet.notification.service.NotificationService;
import io.bitpet.storage.S3Service;
import io.bitpet.storage.UploadKeys;
import lombok.RequiredArgsConstructor;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.stream.Collectors;
import software.amazon.awssdk.services.s3.presigner.model.PresignedPutObjectRequest;

@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class PostService {

    private static final int MAX_PHOTOS_PER_POST = 5;

    /** post_category_cd.code. id 가 아니라 code 로 판정한다 (verifyNoticePermission 주석 참고) */
    private static final String NOTICE_CATEGORY_CODE = "NOTICE";

    private final PostMstRepository postRepository;
    private final PostCategoryCdRepository categoryRepository;
    private final PostPhotoDtlRepository photoRepository;
    private final PostCommentDtlRepository commentRepository;
    private final PostLikeRlsRepository likeRepository;
    private final UserMstRepository userRepository;
    private final AdminRoleRlsRepository adminRepository;
    private final AdminGuard adminGuard;
    private final S3Service s3Service;
    private final NotificationService notificationService;
    private final BlockService blockService;
    private final KidsBoardPolicy kidsBoardPolicy;

    // -------------------------------------------------------------------------
    // Category
    // -------------------------------------------------------------------------

    /**
     * 카테고리 목록. 사용자마다 다르다 — 어린이 게시판은 성인 목록에서 아예 빠진다(V12).
     *
     * <p>목록에서 빼는 건 안내일 뿐이고 실제 차단은 각 경로가 따로 한다. 그래도 빼는 이유는
     * 열리지 않을 탭을 보여줘 봐야 "눌렀는데 오류"밖에 안 되기 때문이다.
     */
    public List<PostCategoryResponse> listCategories(Long userId) {
        return kidsBoardPolicy.visibleCategories(userId)
                .stream().map(PostCategoryResponse::from).toList();
    }

    // -------------------------------------------------------------------------
    // Post CRUD
    // -------------------------------------------------------------------------

    @Transactional
    public PostDetailResponse createPost(Long userId, PostCreateRequest req) {
        verifyCategory(req.categoryId());
        verifyNoticePermission(userId, req.categoryId());
        // 아동은 어린이 게시판에서만, 성인은 어린이 게시판을 빼고 쓴다 (V12)
        kidsBoardPolicy.assertCanWrite(userId, req.categoryId());

        PostMst post = postRepository.save(PostMst.builder()
                .userId(userId)
                .categoryId(req.categoryId())
                .title(req.title())
                .content(req.content())
                .build());
        // 공지는 쓰자마자 상단에 올린다. 운영자가 글을 쓴 뒤 고정 API 를 따로 호출해야 한다면
        // 그 사이 잠깐 묻히고, 잊으면 영영 안 고정된다.
        if (isNoticeCategory(req.categoryId())) {
            post.setPinned(true);
        }
        UserMst author = userRepository.findById(userId).orElse(null);
        return PostDetailResponse.of(post, false, List.of(),
                nameOf(author), imageOf(author));
    }

    /** 한 번에 내려줄 일반 글 수 상한 — 클라이언트가 size 를 크게 불러 통째로 긁어가지 못하게. */
    static final int FEED_MAX_SIZE = 50;

    /**
     * 피드. 커서 기반 — {@code cursor} 가 없으면 첫 묶음(고정 글 + 최신 글),
     * 있으면 그 id 보다 오래된 일반 글만. 자세한 이유는 {@link PostMstRepository} 주석.
     */
    public PostFeedResponse listPosts(Long userId, Long categoryId, Long cursor, int size) {
        return listPosts(userId, categoryId, cursor, size, null);
    }

    /** 검색어 최대 길이. 넘으면 잘라서 쓴다 (에러로 막을 만한 입력이 아니다) */
    static final int SEARCH_MAX_LENGTH = 50;

    /**
     * 피드 + 검색 (2026-12-03). {@code q} 가 비어 있지 않으면 제목·본문에 그 글자가 든 글만,
     * 고정 글 구분 없이 id 순으로 내린다. 커서·hasMore 규칙은 피드와 같다.
     */
    public PostFeedResponse listPosts(Long userId, Long categoryId, Long cursor, int size, String q) {
        int limit = Math.clamp(size, 1, FEED_MAX_SIZE);
        String pattern = searchPattern(q);
        // 쿼리를 한 벌로 줄이려고 제외 조건을 항상 건다. 비었으면 걸리지 않는 센티널(-1).
        Set<Long> hiddenSet = blockService.hiddenUserIds(userId);
        Collection<Long> hidden = hiddenSet.isEmpty() ? List.of(-1L) : hiddenSet;
        long before = cursor == null ? Long.MAX_VALUE : cursor;
        // 하나 더 읽어서 다음 묶음이 있는지 본다 (전체 개수 COUNT 를 돌리지 않는다)
        Pageable fetch = PageRequest.of(0, limit + 1);

        List<PostMst> pinned;
        List<PostMst> rows;
        if (categoryId != null) {
            // 카테고리를 콕 집어 들어오는 경로. 어린이 게시판이면 여기서 403 이다 —
            // 목록을 빈 페이지로 내려주면 "글이 없는 게시판"처럼 보여 오해를 만든다.
            kidsBoardPolicy.assertCanRead(userId, categoryId);
            if (pattern != null) {
                pinned = List.of();
                rows = postRepository.searchInCategoryBefore(before, pattern, categoryId, hidden, fetch);
            } else {
                pinned = cursor == null
                        ? postRepository.findPinnedInCategory(categoryId, hidden) : List.of();
                rows = postRepository.findFeedInCategoryBefore(before, categoryId, hidden, fetch);
            }
        } else {
            // 전체 피드. 아동이 아니면 어린이 게시판 글이 섞이지 않는다 (V12).
            Long excluded = kidsBoardPolicy.excludedCategoryIdFor(userId);
            long excludeId = excluded == null ? -1L : excluded;
            if (pattern != null) {
                pinned = List.of();
                rows = postRepository.searchBefore(before, pattern, excludeId, hidden, fetch);
            } else {
                pinned = cursor == null ? postRepository.findPinned(excludeId, hidden) : List.of();
                rows = postRepository.findFeedBefore(before, excludeId, hidden, fetch);
            }
        }

        boolean hasMore = rows.size() > limit;
        List<PostMst> pageRows = hasMore ? rows.subList(0, limit) : rows;
        Long nextCursor = hasMore ? pageRows.get(pageRows.size() - 1).getId() : null;

        List<PostMst> all = new ArrayList<>(pinned.size() + pageRows.size());
        all.addAll(pinned);
        all.addAll(pageRows);
        return new PostFeedResponse(toSummaries(userId, all), nextCursor, hasMore);
    }

    /** 공백만이면 null(검색 아님). 소문자로 맞추고 LIKE 특수문자(! % _)는 글자 그대로 찾게 '!' 로 이스케이프 */
    static String searchPattern(String q) {
        if (q == null) return null;
        String t = q.strip();
        if (t.isEmpty()) return null;
        if (t.length() > SEARCH_MAX_LENGTH) t = t.substring(0, SEARCH_MAX_LENGTH);
        String escaped = t.toLowerCase(java.util.Locale.ROOT)
                .replace("!", "!!").replace("%", "!%").replace("_", "!_");
        return "%" + escaped + "%";
    }

    public Page<PostSummaryResponse> listMyPosts(Long userId, Pageable pageable) {
        return toSummaryPage(userId, postRepository.findByUserId(userId, pageable));
    }

    /**
     * 내가 쓴 댓글 목록.
     *
     * <p>원글 제목을 붙이려고 게시글을 조회하는데, 댓글마다 한 번씩 부르면 N+1 이 된다.
     * postId 를 모아 한 번에 읽고 맵으로 붙인다. 원글이 소프트 삭제됐으면 맵에 없으므로
     * {@code postTitle = null} 로 흘러가 '삭제된 게시글' 로 표시된다.
     */
    public Page<MyCommentResponse> listMyComments(Long userId, Pageable pageable) {
        Page<PostCommentDtl> page =
                commentRepository.findByUserIdOrderByCreatedAtDesc(userId, pageable);
        List<PostCommentDtl> comments = page.getContent();

        Set<Long> postIds = comments.stream()
                .map(PostCommentDtl::getPostId).collect(Collectors.toSet());
        Map<Long, PostMst> posts = postIds.isEmpty()
                ? Map.of()
                : postRepository.findAllById(postIds).stream()
                        .collect(Collectors.toMap(PostMst::getId, p -> p));

        List<MyCommentResponse> content = comments.stream().map(c -> {
            PostMst post = posts.get(c.getPostId());
            return MyCommentResponse.of(c,
                    post == null ? null : post.getTitle(),
                    post == null ? null : post.getCategoryId());
        }).toList();

        return new PageImpl<>(content, page.getPageable(), page.getTotalElements());
    }

    // -------------------------------------------------------------------------
    // 남의 프로필 > 작성한 글·댓글 (2026-11-23)
    // -------------------------------------------------------------------------
    //
    // 커뮤니티에서 작성자 닉네임을 누르면 들어오는 화면. 피드와 같은 규칙을 그대로 건다 —
    // 차단 관계면 막고(방향 구분 없는 에러 하나), 성인에게는 어린이 게시판 글을 빼고,
    // 커뮤니티가 꺼진 자녀 계정은 읽지 못한다(excludedCategoryIdFor 가 먼저 막는다).
    // 블라인드는 DTO 가 가린다. 본인이면 '내 글'과 같은 목록이 된다.

    public Page<PostSummaryResponse> listUserPosts(Long viewerId, Long targetUserId, Pageable pageable) {
        long excludeId = excludedCategoryOrSentinel(viewerId);
        assertNotBlockedUser(viewerId, targetUserId);
        return toSummaryPage(viewerId,
                postRepository.findByUserIdAndCategoryIdNot(targetUserId, excludeId, pageable));
    }

    public Page<MyCommentResponse> listUserComments(Long viewerId, Long targetUserId, Pageable pageable) {
        long excludeId = excludedCategoryOrSentinel(viewerId);
        assertNotBlockedUser(viewerId, targetUserId);
        Set<Long> hiddenSet = blockService.hiddenUserIds(viewerId);
        Collection<Long> hidden = hiddenSet.isEmpty() ? List.of(-1L) : hiddenSet;

        Page<PostCommentDtl> page =
                commentRepository.findVisibleByUserId(targetUserId, excludeId, hidden, pageable);
        List<PostCommentDtl> comments = page.getContent();
        Map<Long, PostMst> posts = comments.isEmpty()
                ? Map.of()
                : postRepository.findAllById(comments.stream()
                                .map(PostCommentDtl::getPostId).collect(Collectors.toSet()))
                        .stream()
                        .collect(Collectors.toMap(PostMst::getId, p -> p));

        // 쿼리가 원글 있는 댓글만 고르지만, 그 사이 원글이 지워졌을 수 있어 한 번 더 거른다
        List<MyCommentResponse> content = comments.stream()
                .filter(c -> posts.containsKey(c.getPostId()))
                .map(c -> MyCommentResponse.ofOthers(c, posts.get(c.getPostId())))
                .toList();
        return new PageImpl<>(content, page.getPageable(), page.getTotalElements());
    }

    private long excludedCategoryOrSentinel(Long viewerId) {
        Long excluded = kidsBoardPolicy.excludedCategoryIdFor(viewerId);
        return excluded == null ? -1L : excluded;
    }

    private void assertNotBlockedUser(Long viewerId, Long targetUserId) {
        if (blockService.isHidden(viewerId, targetUserId)) {
            throw new BusinessException(ErrorCode.USER_HIDDEN);
        }
    }

    private Page<PostSummaryResponse> toSummaryPage(Long userId, Page<PostMst> page) {
        return new PageImpl<>(toSummaries(userId, page.getContent()),
                page.getPageable(), page.getTotalElements());
    }

    private List<PostSummaryResponse> toSummaries(Long userId, List<PostMst> posts) {
        Map<Long, UserMst> authors = loadAuthors(
                posts.stream().map(PostMst::getUserId).collect(Collectors.toSet()));
        Set<Long> liked = likedPostIds(userId,
                posts.stream().map(PostMst::getId).collect(Collectors.toSet()));

        // 썸네일은 게시글별 첫 사진. 게시글마다 조회하면 N+1 이라 한 번에 읽어 첫 장만 남긴다.
        Map<Long, PostPhotoDtl> firstPhotos = posts.isEmpty() ? Map.of()
                : photoRepository.findAllByPostIdInOrderByPostIdAscDisplayOrderAsc(
                                posts.stream().map(PostMst::getId).toList())
                        .stream()
                        .collect(Collectors.toMap(PostPhotoDtl::getPostId, ph -> ph, (a, b) -> a));

        return posts.stream().map(p -> {
            PostPhotoDtl first = firstPhotos.get(p.getId());
            String thumbnail = first == null ? null
                    : s3Service.presignGet(first.getS3Key()).url().toString();
            UserMst author = authors.get(p.getUserId());
            return PostSummaryResponse.of(p, thumbnail,
                    nameOf(author), imageOf(author), liked.contains(p.getId()));
        }).toList();
    }

    @Transactional
    public PostDetailResponse getPost(Long userId, Long postId) {
        PostMst post = findPost(postId);
        assertNotBlocked(userId, post.getUserId());
        kidsBoardPolicy.assertCanRead(userId, post.getCategoryId());
        post.incrementViewCount();

        boolean likedByMe = likeRepository.existsByPostIdAndUserId(postId, userId);
        List<PostPhotoResponse> photos = buildPhotoResponses(postId);
        UserMst author = userRepository.findById(post.getUserId()).orElse(null);
        return PostDetailResponse.of(post, likedByMe, photos, nameOf(author), imageOf(author));
    }

    @Transactional
    public PostDetailResponse updatePost(Long userId, Long postId, PostUpdateRequest req) {
        PostMst post = findPost(postId);
        verifyPostOwner(post, userId);
        verifyCategory(req.categoryId());
        // 작성 때만 막으면 "자유게시판에 쓴 뒤 공지로 카테고리 변경"이라는 우회로가 남는다.
        verifyNoticePermission(userId, req.categoryId());
        kidsBoardPolicy.assertCanWrite(userId, req.categoryId());
        post.update(req.categoryId(), req.title(), req.content());

        boolean likedByMe = likeRepository.existsByPostIdAndUserId(postId, userId);
        List<PostPhotoResponse> photos = buildPhotoResponses(postId);
        UserMst author = userRepository.findById(post.getUserId()).orElse(null);
        return PostDetailResponse.of(post, likedByMe, photos, nameOf(author), imageOf(author));
    }

    @Transactional
    public void deletePost(Long userId, Long postId) {
        PostMst post = findPost(postId);
        verifyPostOwner(post, userId);

        // S3 이미지 삭제 후 soft delete
        photoRepository.findAllByPostIdOrderByDisplayOrderAsc(postId)
                .forEach(p -> s3Service.deleteObject(p.getS3Key()));
        post.softDelete();
    }

    /** 공지 상단 고정/해제 — 관리자(admin_role_rls)만 가능 */
    @Transactional
    public void setPinned(Long userId, Long postId, boolean pinned) {
        if (!adminRepository.existsByUserId(userId)) {
            throw new BusinessException(ErrorCode.POST_ACCESS_DENIED);
        }
        PostMst post = findPost(postId);
        post.setPinned(pinned);
    }

    // -------------------------------------------------------------------------
    // Post Photos
    // -------------------------------------------------------------------------

    public PostPhotoPresignResponse generatePhotoPresignedUrl(Long userId, Long postId, String filename) {
        kidsBoardPolicy.assertWritable(userId);
        PostMst post = findPost(postId);
        verifyPostOwner(post, userId);

        if (photoRepository.countByPostId(postId) >= MAX_PHOTOS_PER_POST) {
            throw new BusinessException(ErrorCode.POST_PHOTO_LIMIT_EXCEEDED);
        }

        String ext = UploadKeys.extension(filename);
        String s3Key = UploadKeys.newKey(photoKeyPrefix(postId), ext);
        PresignedPutObjectRequest presigned = s3Service.presignPut(s3Key, UploadKeys.contentType(ext));
        return new PostPhotoPresignResponse(presigned.url().toString(), s3Key, presigned.expiration());
    }

    @Transactional
    public PostPhotoResponse registerPhoto(Long userId, Long postId, PostPhotoRegisterRequest req) {
        kidsBoardPolicy.assertWritable(userId);
        PostMst post = findPost(postId);
        verifyPostOwner(post, userId);

        if (photoRepository.countByPostId(postId) >= MAX_PHOTOS_PER_POST) {
            throw new BusinessException(ErrorCode.POST_PHOTO_LIMIT_EXCEEDED);
        }

        if (!UploadKeys.isIssued(req.s3Key(), photoKeyPrefix(postId))) {
            throw new BusinessException(ErrorCode.PHOTO_KEY_INVALID);
        }

        PostPhotoDtl saved = photoRepository.save(PostPhotoDtl.builder()
                .postId(postId)
                .s3Key(req.s3Key())
                .displayOrder(req.displayOrder())
                .width(req.width())
                .height(req.height())
                .build());

        return PostPhotoResponse.of(saved, s3Service.presignGet(saved.getS3Key()).url().toString());
    }

    @Transactional
    public void deletePhoto(Long userId, Long postId, Long photoId) {
        PostMst post = findPost(postId);
        verifyPostOwner(post, userId);

        PostPhotoDtl photo = photoRepository.findById(photoId)
                .filter(p -> p.getPostId().equals(postId))
                .orElseThrow(() -> new BusinessException(ErrorCode.PHOTO_NOT_FOUND));

        photoRepository.delete(photo);
        s3Service.deleteObject(photo.getS3Key());
    }

    // -------------------------------------------------------------------------
    // Comments
    // -------------------------------------------------------------------------

    public List<CommentResponse> listComments(Long userId, Long postId) {
        PostMst post = findPost(postId);
        assertNotBlocked(userId, post.getUserId());
        kidsBoardPolicy.assertCanRead(userId, post.getCategoryId());

        // 차단한(혹은 나를 차단한) 사람의 댓글은 통째로 빠진다.
        // ⚠️ 부모 댓글이 빠지면 그 대댓글도 함께 사라진다 — 트리를 만들 때 부모가 없으면
        // 대댓글이 어디에도 붙지 못하기 때문이다. 대화 맥락이 반쪽만 남는 것보다 낫다.
        Set<Long> hidden = blockService.hiddenUserIds(userId);
        List<PostCommentDtl> all = commentRepository.findAllByPostIdOrderByCreatedAtAsc(postId)
                .stream().filter(c -> !hidden.contains(c.getUserId())).toList();

        Map<Long, UserMst> authors = loadAuthors(
                all.stream().map(PostCommentDtl::getUserId).collect(Collectors.toSet()));
        Long postAuthorId = post.getUserId();

        Map<Long, List<CommentResponse>> repliesByParent = all.stream()
                .filter(c -> c.getParentCommentId() != null)
                .collect(Collectors.groupingBy(
                        PostCommentDtl::getParentCommentId,
                        Collectors.mapping(c -> toCommentResponse(c, List.of(), authors, postAuthorId),
                                Collectors.toList())
                ));

        return all.stream()
                .filter(c -> c.getParentCommentId() == null)
                .map(c -> toCommentResponse(c,
                        repliesByParent.getOrDefault(c.getId(), List.of()), authors, postAuthorId))
                .toList();
    }

    @Transactional
    public CommentResponse createComment(Long userId, Long postId, CommentCreateRequest req) {
        PostMst post = findPost(postId);
        assertNotBlocked(userId, post.getUserId());
        // 아동은 어린이 게시판에만 댓글을 단다. 목록에서 안 보이게 하는 것만으로는 부족하다 —
        // 알림·딥링크로 글에 직접 들어오는 경로가 남는다 (V12).
        kidsBoardPolicy.assertCanWrite(userId, post.getCategoryId());

        if (req.parentCommentId() != null) {
            commentRepository.findById(req.parentCommentId())
                    .filter(c -> c.getPostId().equals(postId))
                    .orElseThrow(() -> new BusinessException(ErrorCode.COMMENT_NOT_FOUND));
        }

        PostCommentDtl saved = commentRepository.save(PostCommentDtl.builder()
                .postId(postId)
                .userId(userId)
                .parentCommentId(req.parentCommentId())
                .content(req.content())
                .build());

        post.incrementCommentCount();
        UserMst author = userRepository.findById(userId).orElse(null);

        // 내 글에 내가 단 댓글은 알리지 않는다.
        if (!userId.equals(post.getUserId())) {
            notificationService.createCommentNotification(post.getUserId(), post.getId(), saved.getId(),
                    "새 댓글", nameOf(author) + "님이 회원님의 글에 댓글을 남겼어요");
        }

        return CommentResponse.of(saved, List.of(), nameOf(author), imageOf(author),
                userId.equals(post.getUserId()));
    }

    @Transactional
    public CommentResponse updateComment(Long userId, Long postId, Long commentId, CommentUpdateRequest req) {
        kidsBoardPolicy.assertWritable(userId);
        PostMst post = findPost(postId);
        PostCommentDtl comment = findComment(commentId, postId);
        verifyCommentOwner(comment, userId);
        comment.update(req.content());
        UserMst author = userRepository.findById(userId).orElse(null);
        return CommentResponse.of(comment, List.of(), nameOf(author), imageOf(author),
                userId.equals(post.getUserId()));
    }

    @Transactional
    public void deleteComment(Long userId, Long postId, Long commentId) {
        PostMst post = findPost(postId);
        PostCommentDtl comment = findComment(commentId, postId);
        verifyCommentOwner(comment, userId);
        comment.softDelete();
        post.decrementCommentCount();
    }

    // -------------------------------------------------------------------------
    // Like toggle
    // -------------------------------------------------------------------------

    @Transactional
    public LikeToggleResponse toggleLike(Long userId, Long postId) {
        PostMst post = findPost(postId);
        assertNotBlocked(userId, post.getUserId());
        // 좋아요도 '흔적'이다. 아동 글에 성인의 이름이 남으면 그게 곧 말 걸 구실이 된다 (V12).
        kidsBoardPolicy.assertCanWrite(userId, post.getCategoryId());
        Optional<PostLikeRls> existing = likeRepository.findByPostIdAndUserId(postId, userId);

        boolean liked;
        if (existing.isPresent()) {
            likeRepository.delete(existing.get());
            post.decrementLikeCount();
            liked = false;
        } else {
            likeRepository.save(PostLikeRls.builder().postId(postId).userId(userId).build());
            post.incrementLikeCount();
            liked = true;

            // 취소했다가 다시 누르면 또 알림이 간다. 좋아요는 토글이라 연타가 가능한데,
            // 중복 억제를 하려면 "언제 누구에게 보냈는지"를 들고 있어야 해서 비용이 크다.
            // 실제로 성가시다는 얘기가 나오면 그때 막는다.
            if (!userId.equals(post.getUserId())) {
                UserMst liker = userRepository.findById(userId).orElse(null);
                notificationService.createLikeNotification(post.getUserId(), postId,
                        "좋아요", nameOf(liker) + "님이 회원님의 글을 좋아합니다");
            }
        }
        return new LikeToggleResponse(liked, post.getLikeCount());
    }

    // -------------------------------------------------------------------------
    // Helpers
    // -------------------------------------------------------------------------

    private Map<Long, UserMst> loadAuthors(Collection<Long> userIds) {
        if (userIds.isEmpty()) return Map.of();
        return userRepository.findAllById(userIds).stream()
                .collect(Collectors.toMap(UserMst::getId, u -> u));
    }

    private Set<Long> likedPostIds(Long userId, Collection<Long> postIds) {
        if (postIds.isEmpty()) return Set.of();
        return likeRepository.findByUserIdAndPostIdIn(userId, postIds).stream()
                .map(PostLikeRls::getPostId).collect(Collectors.toSet());
    }

    private CommentResponse toCommentResponse(PostCommentDtl c, List<CommentResponse> replies,
                                              Map<Long, UserMst> authors, Long postAuthorId) {
        UserMst author = authors.get(c.getUserId());
        return CommentResponse.of(c, replies, nameOf(author), imageOf(author),
                c.getUserId().equals(postAuthorId));
    }

    private static String nameOf(UserMst u) { return u != null ? u.getName() : "알 수 없음"; }

    /** user_mst.profile_image_url 은 S3 key 이거나(앱 업로드) 외부 URL 이다(OAuth) — 그대로 내리면 key 는 안 뜬다 */
    private String imageOf(UserMst u) { return u != null ? s3Service.resolveUrl(u.getProfileImageUrl()) : null; }

    private PostMst findPost(Long postId) {
        return postRepository.findById(postId)
                .orElseThrow(() -> new BusinessException(ErrorCode.POST_NOT_FOUND));
    }

    private PostCommentDtl findComment(Long commentId, Long postId) {
        PostCommentDtl comment = commentRepository.findById(commentId)
                .orElseThrow(() -> new BusinessException(ErrorCode.COMMENT_NOT_FOUND));
        if (!comment.getPostId().equals(postId)) {
            throw new BusinessException(ErrorCode.COMMENT_NOT_FOUND);
        }
        return comment;
    }

    /**
     * 차단 관계면 글에 아예 닿지 못하게 한다.
     *
     * <p>목록에서 빼는 것만으로는 부족하다 — 알림·딥링크·검색 결과로 직접 들어오는 경로가 남는다.
     *
     * <p>⛔ 에러를 방향에 따라 다르게 내지 말 것. "당신이 차단했습니다" 와 "차단당했습니다" 를
     * 구분하면 차단 사실이 상대에게 새어 나가고, 그게 곧 보복의 신호가 된다.
     */
    private void assertNotBlocked(Long userId, Long authorUserId) {
        if (blockService.isHidden(userId, authorUserId)) {
            throw new BusinessException(ErrorCode.POST_BLOCKED);
        }
    }

    private void verifyPostOwner(PostMst post, Long userId) {
        if (!post.getUserId().equals(userId)) {
            throw new BusinessException(ErrorCode.POST_ACCESS_DENIED);
        }
    }

    private void verifyCommentOwner(PostCommentDtl comment, Long userId) {
        if (!comment.getUserId().equals(userId)) {
            throw new BusinessException(ErrorCode.COMMENT_ACCESS_DENIED);
        }
    }

    private void verifyCategory(Long categoryId) {
        if (!categoryRepository.existsById(categoryId)) {
            throw new BusinessException(ErrorCode.CATEGORY_NOT_FOUND);
        }
    }

    private boolean isNoticeCategory(Long categoryId) {
        return categoryRepository.findById(categoryId)
                .map(c -> NOTICE_CATEGORY_CODE.equals(c.getCode()))
                .orElse(false);
    }

    /**
     * 공지사항 카테고리에는 운영자(SUPER_ADMIN 또는 MODERATOR)만 쓸 수 있다.
     *
     * <p>카테고리 id(5)가 아니라 code('NOTICE')로 판정한다. id 는 DB 마다 갈릴 수 있는
     * 값이라 코드에 박아두면 나중에 "개발에선 되는데 운영에선 아무나 공지를 쓴다"가 된다.
     *
     * <p>등급을 <b>나열</b>하고 {@code assertAdmin}(등급 무관)을 쓰지 않는 이유: 나중에
     * 등급이 추가되면 그 등급이 공지 권한을 <b>조용히 물려받는다</b>. 새 등급을 만드는 시점에
     * 여기에 넣을지 다시 판단하게 만드는 편이 낫다.
     */
    private void verifyNoticePermission(Long userId, Long categoryId) {
        if (isNoticeCategory(categoryId)) {
            adminGuard.assertAnyRole(userId, AdminRole.SUPER_ADMIN, AdminRole.MODERATOR);
        }
    }

    private List<PostPhotoResponse> buildPhotoResponses(Long postId) {
        return photoRepository.findAllByPostIdOrderByDisplayOrderAsc(postId)
                .stream()
                .map(p -> PostPhotoResponse.of(p, s3Service.presignGet(p.getS3Key()).url().toString()))
                .toList();
    }

    private static String photoKeyPrefix(Long postId) {
        return "posts/" + postId + "/";
    }
}
