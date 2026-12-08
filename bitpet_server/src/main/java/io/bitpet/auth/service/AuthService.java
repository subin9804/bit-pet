package io.bitpet.auth.service;

import io.bitpet.auth.LoginAttemptStore;
import io.bitpet.auth.apple.AppleIdTokenVerifier;
import io.bitpet.auth.apple.AppleTokenClient;
import io.bitpet.auth.apple.AppleUserInfo;
import io.bitpet.auth.domain.AgreementSource;
import io.bitpet.auth.domain.AgreementType;
import io.bitpet.auth.domain.OAuthProvider;
import io.bitpet.auth.domain.UserOAuthRls;
import io.bitpet.auth.dto.AppleLoginRequest;
import io.bitpet.auth.domain.UserMst;
import io.bitpet.auth.dto.EmailCheckResponse;
import io.bitpet.auth.dto.LoginRequest;
import io.bitpet.auth.dto.NicknameCheckResponse;
import io.bitpet.auth.dto.SignupRequest;
import io.bitpet.auth.dto.TokenResponse;
import io.bitpet.auth.dto.UpdateMeRequest;
import io.bitpet.auth.dto.UserResponse;
import io.bitpet.auth.dto.WithdrawPreviewResponse;
import io.bitpet.auth.jwt.JwtTokenProvider;
import io.bitpet.auth.jwt.RefreshTokenStore;
import io.bitpet.auth.oauth.OAuthAccountService;
import io.bitpet.auth.oauth.OAuthLoginCodeStore;
import io.bitpet.auth.repository.UserOAuthRlsRepository;
import io.bitpet.auth.repository.UserMstRepository;
import io.bitpet.auth.signup.SignupEmailVerificationService;
import io.bitpet.common.dto.PresignResponse;
import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.inquiry.repository.InquiryDtlRepository;
import io.bitpet.notification.repository.DeviceTokenRlsRepository;
import io.bitpet.pet.service.PetWithdrawalService;
import io.bitpet.storage.S3Service;
import io.bitpet.storage.UploadKeys;
import io.jsonwebtoken.JwtException;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

@Slf4j
@Service
@RequiredArgsConstructor
public class AuthService {

    private final UserMstRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtTokenProvider tokenProvider;
    private final RefreshTokenStore refreshTokenStore;
    private final S3Service s3Service;
    private final PetWithdrawalService petWithdrawalService;
    private final AgreementService agreementService;
    private final AdminGuard adminGuard;
    private final OAuthLoginCodeStore oAuthLoginCodeStore;
    private final UserOAuthRlsRepository userOAuthRlsRepository;
    private final DeviceTokenRlsRepository deviceTokenRepository;
    private final InquiryDtlRepository inquiryRepository;
    private final io.bitpet.pet.share.repository.PetAutoShareRlsRepository autoShareRepository;
    private final OAuthAccountService oAuthAccountService;
    private final AppleIdTokenVerifier appleIdTokenVerifier;
    private final AppleTokenClient appleTokenClient;
    private final TokenEncryptor tokenEncryptor;
    private final SignupEmailVerificationService signupEmailVerificationService;
    private final LoginAttemptStore loginAttemptStore;

    public EmailCheckResponse checkEmail(String email) {
        // 받지 않는 도메인이면 중복 조회 전에 끊는다 — 앱이 '이미 사용 중'과 다른 안내를 띄운다
        if (!signupEmailVerificationService.isDomainAllowed(email)) {
            return new EmailCheckResponse(false, false);
        }
        return new EmailCheckResponse(!userRepository.existsByEmailIgnoreCase(email), true);
    }

    /**
     * 닉네임 중복확인. 형식 규칙과 중복을 한 번에 판정한다.
     *
     * <p>형식까지 여기서 보는 이유: 앱이 길이만 보고 통과시킨 뒤 가입에서 거절당하면
     * 사용자는 이유를 알 수 없다. 판정 기준은 서버 한 곳에만 둔다.
     */
    public NicknameCheckResponse checkNickname(String nickname) {
        String normalized = NicknamePolicy.normalize(nickname);
        String formatError = NicknamePolicy.validateFormat(normalized);
        if (formatError != null) {
            return NicknameCheckResponse.no(formatError);
        }
        if (userRepository.existsByNameIgnoreCase(normalized)) {
            return NicknameCheckResponse.no("이미 사용 중인 닉네임이에요");
        }
        return NicknameCheckResponse.ok();
    }

    @Transactional
    public UserResponse signup(SignupRequest request) {
        if (userRepository.existsByEmailIgnoreCase(request.email())) {
            throw new BusinessException(ErrorCode.AUTH_EMAIL_ALREADY_EXISTS);
        }
        // 도메인 허용 목록 + 이메일 인증 토큰 (2026-11-06)
        signupEmailVerificationService.requireVerified(
                EmailPolicy.normalize(request.email()), request.emailVerificationToken());
        // 앱이 중복확인을 거쳤더라도 여기서 다시 본다. 확인 시점과 가입 시점 사이에
        // 남이 선점할 수 있고, API 를 직접 호출하면 확인 자체를 건너뛸 수 있다.
        String nickname = requireAvailableNickname(request.nickname(), null);

        String passwordHash = passwordEncoder.encode(request.password());
        UserMst user = UserMst.createLocal(request.email(), passwordHash, nickname,
                request.profileColor());
        UserMst saved = userRepository.save(user);

        // 동의 기록은 가입과 같은 트랜잭션에 둔다. 기록에 실패하면 가입도 없던 일이 되어야
        // 한다 — 동의 근거 없는 계정이 남는 쪽이 가입 실패보다 나쁘다.
        agreementService.recordSignupAgreements(saved.getId(), Map.of(
                AgreementType.TOS, request.isTosAgreed(),
                AgreementType.PRIVACY, request.isPrivacyAgreed(),
                AgreementType.AGE_14, request.isAgeAgreed(),
                AgreementType.MARKETING, request.marketingAgreed()
        ), AgreementSource.SIGNUP);

        signupEmailVerificationService.consume(request.emailVerificationToken());
        log.info("User signed up: id={}, email={}", saved.getId(), saved.getEmail());
        return UserResponse.from(saved);
    }

    @Transactional
    public TokenResponse login(LoginRequest request) {
        // 잠긴 동안은 맞는 비밀번호여도 대조하지 않는다 — 대조해 주면 잠금이 오답 판정기로 바뀐다
        if (loginAttemptStore.isLocked(request.email())) {
            throw new BusinessException(ErrorCode.AUTH_LOGIN_LOCKED);
        }

        UserMst user = userRepository.findByEmailLoose(request.email()).orElse(null);
        if (user == null || user.getPasswordHash() == null
                || !passwordEncoder.matches(request.password(), user.getPasswordHash())) {
            loginAttemptStore.recordFailure(request.email());
            throw new BusinessException(ErrorCode.AUTH_INVALID_CREDENTIALS);
        }

        loginAttemptStore.reset(request.email());
        user.markLoggedIn();
        return issueTokens(user);
    }

    /**
     * 소셜 로그인 교환 코드 → 토큰.
     *
     * <p>verifier 의 SHA-256 이 로그인 시작 때 맡겨둔 challenge 와 같아야 한다.
     * 코드는 꺼내는 순간 지워지므로 틀려도 다시 시도할 수 없다 — 앱은 로그인부터 다시 한다.
     */
    @Transactional
    public TokenResponse exchangeOAuthCode(String code, String verifier) {
        OAuthLoginCodeStore.Entry entry = oAuthLoginCodeStore.consume(code)
                .orElseThrow(() -> new BusinessException(
                        ErrorCode.AUTH_INVALID_TOKEN, "만료되었거나 이미 사용한 코드입니다"));

        byte[] expected = entry.challenge().getBytes(StandardCharsets.US_ASCII);
        byte[] actual = s256(verifier).getBytes(StandardCharsets.US_ASCII);
        if (!MessageDigest.isEqual(expected, actual)) {
            throw new BusinessException(ErrorCode.AUTH_INVALID_TOKEN, "코드 검증에 실패했습니다");
        }

        UserMst user = userRepository.findById(entry.userId())
                .orElseThrow(() -> new BusinessException(ErrorCode.AUTH_USER_NOT_FOUND));
        return issueTokens(user).withLinkedProvider(entry.linkedProvider());
    }

    /**
     * 앱 네이티브 Apple 로그인. 브라우저 왕복이 없어 교환 코드 단계도 없다 —
     * Apple 이 서명한 신원 토큰 자체가 증명이고, 재전송은 nonce 로 막는다.
     */
    @Transactional
    public TokenResponse loginWithApple(AppleLoginRequest request) {
        var jwt = appleIdTokenVerifier.verify(request.identityToken(), request.nonce());
        AppleUserInfo info = new AppleUserInfo(jwt.getClaims(),
                joinName(request.familyName(), request.givenName()));
        if (info.providerUserId() == null) {
            throw new BusinessException(ErrorCode.AUTH_OAUTH_USER_INFO_MISSING);
        }
        // 탈퇴 때 Apple 연결을 끊으려면 refresh 토큰이 있어야 한다. 받을 수 있는 건 지금뿐이다
        // (authorization code 는 5분짜리 1회용). 실패해도 로그인은 계속한다.
        String refresh = appleTokenClient.exchangeForRefreshToken(request.authorizationCode());
        OAuthAccountService.Resolved resolved = oAuthAccountService.resolve(info, null,
                refresh == null ? null : tokenEncryptor.encrypt(refresh));
        return issueTokens(resolved.user())
                .withLinkedProvider(resolved.linkedExisting() ? OAuthProvider.APPLE.name() : null);
    }

    /** 한국식으로 성+이름을 붙인다 ('김' + '수빈'). 영문 이름도 공백 없이 붙지만 닉네임 규칙상 어차피 공백은 빠진다 */
    private static String joinName(String family, String given) {
        String joined = (family == null ? "" : family.trim()) + (given == null ? "" : given.trim());
        return joined.isEmpty() ? null : joined;
    }

    private static String s256(String verifier) {
        try {
            byte[] hash = MessageDigest.getInstance("SHA-256")
                    .digest(verifier.getBytes(StandardCharsets.US_ASCII));
            return Base64.getUrlEncoder().withoutPadding().encodeToString(hash);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    public TokenResponse refresh(String refreshToken) {
        Long userId;
        try {
            userId = tokenProvider.extractUserIdFromRefreshToken(refreshToken);
        } catch (JwtException e) {
            throw new BusinessException(ErrorCode.AUTH_INVALID_TOKEN, e.getMessage());
        }

        if (!refreshTokenStore.matches(userId, refreshToken)) {
            throw new BusinessException(ErrorCode.AUTH_REFRESH_TOKEN_NOT_FOUND);
        }

        UserMst user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(ErrorCode.AUTH_USER_NOT_FOUND));

        return issueTokens(user);
    }

    @Transactional(readOnly = true)
    public UserResponse getMe(Long userId) {
        UserMst user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(ErrorCode.AUTH_USER_NOT_FOUND));
        // 운영자 등급은 /me 에서만 실어 보낸다. 다른 응답(게시글 작성자 등)에 붙이면
        // "누가 운영자인지"가 모든 사용자에게 노출된다.
        return UserResponse.from(user, s3Service.resolveUrl(user.getProfileImageUrl()),
                adminGuard.rolesOf(userId));
    }

    /** 프로필 이미지 업로드용 presigned PUT URL 발급 */
    public PresignResponse presignProfileImage(Long userId, String filename) {
        String ext = UploadKeys.extension(filename);
        String s3Key = UploadKeys.newKey(profileKeyPrefix(userId), ext);
        String url = s3Service.presignPut(s3Key, UploadKeys.contentType(ext)).url().toString();
        return new PresignResponse(url, s3Key);
    }

    /** 내 프로필 수정 (닉네임/프로필 이미지) — 전달된 필드만 반영 */
    @Transactional
    public UserResponse updateMe(Long userId, UpdateMeRequest req) {
        UserMst user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(ErrorCode.AUTH_USER_NOT_FOUND));
        if (req.nickname() != null && !req.nickname().isBlank()) {
            // 자기 자신은 중복에서 제외한다. 안 그러면 닉네임을 바꾸지 않고
            // 프로필 사진만 교체하는 저장조차 "이미 사용 중" 으로 막힌다.
            user.changeName(requireAvailableNickname(req.nickname(), userId));
        }
        if (req.profileImageKey() != null) {
            user.changeProfileImageUrl(acceptProfileImage(user, req.profileImageKey()));
        }
        user.changeProfileColor(req.profileColor());   // 빈 값은 엔티티가 무시한다
        if (req.showNicknameInPedigree() != null) {
            user.changeShowNicknameInPedigree(req.showNicknameInPedigree());
        }
        if (req.bio() != null) {
            user.changeBio(req.bio());
        }
        // getMe 와 같은 모양으로 내려야 한다. 여기서 등급을 빼면 앱이 프로필을 수정한 직후
        // 상태를 이 응답으로 덮어쓰면서 운영자 표시가 사라진다 (다시 로그인해야 돌아온다).
        return UserResponse.from(user, s3Service.resolveUrl(user.getProfileImageUrl()),
                adminGuard.rolesOf(userId));
    }

    /**
     * 닉네임을 정규화하고 형식·중복을 검사한 뒤 저장할 값을 돌려준다.
     *
     * @param excludeUserId 중복 검사에서 제외할 사용자(프로필 수정 시 본인). 가입이면 null
     * @throws BusinessException 형식 위반(400) 또는 중복(409)
     * @implNote package-private 인 이유는 {@link GuardianService} 가 자녀 계정 닉네임에
     *         <b>같은 규칙</b>을 적용하기 위해서다. 규칙을 복사해 두면 한쪽만 바뀐다.
     */
    String requireAvailableNickname(String raw, Long excludeUserId) {
        String nickname = NicknamePolicy.normalize(raw);

        String formatError = NicknamePolicy.validateFormat(nickname);
        if (formatError != null) {
            throw new BusinessException(ErrorCode.AUTH_NICKNAME_INVALID, formatError);
        }

        boolean taken = excludeUserId == null
                ? userRepository.existsByNameIgnoreCase(nickname)
                : userRepository.existsByNameIgnoreCaseAndIdNot(nickname, excludeUserId);
        if (taken) {
            throw new BusinessException(ErrorCode.AUTH_NICKNAME_ALREADY_EXISTS);
        }
        return nickname;
    }

    private static String profileKeyPrefix(Long userId) {
        return "profiles/user/" + userId + "/";
    }

    /**
     * 프로필 이미지로 받을 수 있는 값 — 빈 값(지우기), 지금 값 그대로, 또는 이 사람에게 발급한 업로드 키.
     *
     * <p>지금 값을 허용하는 건 소셜 가입 때 제공자가 준 사진 URL 이 들어 있을 수 있어서다.
     * 그 외의 외부 URL·남의 키는 거절한다 — 받아 주면 다른 사람 화면에 임의 주소를 띄우게 된다.
     */
    private static String acceptProfileImage(UserMst user, String raw) {
        if (raw.isBlank()) return null;
        if (raw.equals(user.getProfileImageUrl())) return raw;
        if (UploadKeys.isIssued(raw, profileKeyPrefix(user.getId()))) return raw;
        throw new BusinessException(ErrorCode.PHOTO_KEY_INVALID);
    }

    public void logout(Long userId) {
        refreshTokenStore.delete(userId);
    }

    /**
     * 탈퇴 전 미리보기 — 공동 사육자가 있는 개체 목록. 탈퇴 화면에서 "넘길지 지울지"를 묻는 근거다.
     * 목록이 비면 앱은 선택지 없이 일반 확인만 띄운다.
     */
    @Transactional(readOnly = true)
    public WithdrawPreviewResponse previewWithdraw(Long userId) {
        List<PetWithdrawalService.SharedPet> shared = petWithdrawalService.findSharedPets(userId);
        if (shared.isEmpty()) return new WithdrawPreviewResponse(List.of());

        Map<Long, String> nicknames = userRepository
                .findAllById(shared.stream().map(PetWithdrawalService.SharedPet::recipientUserId).toList())
                .stream()
                .collect(Collectors.toMap(UserMst::getId, UserMst::getName));

        return new WithdrawPreviewResponse(shared.stream()
                .map(s -> new WithdrawPreviewResponse.SharedPet(
                        s.petId(), s.petName(), s.recipientUserId(),
                        nicknames.get(s.recipientUserId())))
                .toList());
    }

    /**
     * 회원 탈퇴 — 계정 소프트 삭제 + 개체 처리를 <b>한 트랜잭션</b>으로 끝낸다.
     *
     * <p>개체 처리는 {@link PetWithdrawalService}가 맡는다. 참조가 걸린 개체는 익명화해 남고
     * 나머지는 물리 삭제된다. S3 오브젝트 삭제만 커밋 뒤로 미룬다 —
     * 외부 호출이 실패했다고 탈퇴를 롤백할 수는 없다.
     *
     * @param handOverSharedPets 공동 사육자가 있는 개체를 그 사람에게 넘길지. 사용자가 고른다.
     *                           false 면 다른 개체와 똑같이 삭제/익명화된다
     */
    @Transactional
    public void withdraw(Long userId, boolean handOverSharedPets) {
        UserMst user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(ErrorCode.AUTH_USER_NOT_FOUND));

        // 자녀가 남아 있으면 탈퇴를 막는다 (V12). user_mst.guardian_user_id 는 ON DELETE
        // RESTRICT 지만 우리 탈퇴는 소프트 삭제라 DB 가 막아주지 않는다 — 보호자만 조용히
        // 사라지고 '법정대리인 없는 아동 계정'이 남는다.
        // ⛔ 자녀를 같이 지우는 쪽으로 바꾸지 말 것. 아이 계정과 기록이 부모의 탈퇴 버튼
        //    하나로 사라지는 건 되돌릴 수 없고, 아이는 그 결정에 관여하지 못한다.
        if (!userRepository.findChildrenUnderGuardian(userId).isEmpty()) {
            throw new BusinessException(ErrorCode.GUARDIAN_HAS_CHILDREN);
        }

        PetWithdrawalService.Result petResult =
                petWithdrawalService.process(userId, handOverSharedPets);

        // ⛔ 위에서 받은 user 를 그대로 쓰지 말 것. 개체 처리 중 clearAutomatically 쿼리
        //    (PetRelationRlsRepository)가 영속성 컨텍스트를 비워 user 가 준영속이 된다 —
        //    거기에 softDelete 를 걸면 아무것도 저장되지 않는다. 실제로 탈퇴가 기록되지 않아
        //    탈퇴한 계정으로 다시 로그인되던 원인이다.
        // 소셜 연결을 남겨두면 같은 카카오·구글 계정으로 다시 들어왔을 때 탈퇴한 계정에
        // 붙는다. 끊어두면 다음 로그인은 새 가입이 된다.
        // ⚠️ 반드시 softDelete <b>전에</b> 조회할 것. 이 조회는 user_mst 를 조인하는데 그 전에
        //    자동 flush 가 돌아 탈퇴가 먼저 반영되면 @SQLRestriction 때문에 결과가 비어
        //    아무것도 안 지워진다 (실제로 그랬다 — 2026-11-06 발견).
        List<UserOAuthRls> links = userOAuthRlsRepository.findAllByUserId(userId);
        revokeAppleAfterCommit(links);
        userOAuthRlsRepository.deleteAll(links);
        user = userRepository.findById(userId)
                .orElseThrow(() -> new BusinessException(ErrorCode.AUTH_USER_NOT_FOUND));
        user.softDelete();
        // 푸시 토큰도 개인정보다(처리방침 1조). 남겨두면 탈퇴한 기기로 알림이 계속 나갈 수도 있다.
        deviceTokenRepository.deleteAll(deviceTokenRepository.findByUserId(userId));
        // 문의 본문은 자유 입력이라 개인정보가 섞일 수 있다. 답장도 안 하니 남겨둘 이유가 없다.
        inquiryRepository.deleteAllByUserId(userId);
        // 새 개체 자동 공유 — 내가 켠 것도, 남이 나에게 켠 것도 (user_mst 는 소프트 삭제라 FK CASCADE 가 안 돈다)
        autoShareRepository.deleteAllInvolving(userId);
        refreshTokenStore.delete(userId);
        log.info("User withdrew: id={}, deletedAt={}, pets={}", userId, user.getDeletedAt(), petResult);
    }

    /**
     * Apple 연결 해제(심사 5.1.1(v)). 외부 호출이라 <b>커밋된 뒤에</b> 한다 — 안에서 부르면
     * 이후 롤백돼도 Apple 쪽은 이미 끊겨 있고, Apple 장애가 탈퇴를 막게 된다.
     */
    private void revokeAppleAfterCommit(List<UserOAuthRls> links) {
        List<String> tokens = links.stream()
                .filter(l -> l.getProvider() == OAuthProvider.APPLE && l.getRefreshToken() != null)
                .map(l -> tokenEncryptor.decrypt(l.getRefreshToken()))
                .toList();
        if (tokens.isEmpty()) return;
        TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
            @Override
            public void afterCommit() {
                tokens.forEach(appleTokenClient::revokeQuietly);
            }
        });
    }

    private TokenResponse issueTokens(UserMst user) {
        String access = tokenProvider.issueAccessToken(user.getId(), user.getEmail(), user.getUserType().name());
        String refresh = tokenProvider.issueRefreshToken(user.getId());
        refreshTokenStore.save(user.getId(), refresh);
        return TokenResponse.bearer(access, refresh);
    }
}
