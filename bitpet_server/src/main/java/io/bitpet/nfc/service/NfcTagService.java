package io.bitpet.nfc.service;

import io.bitpet.common.exception.BusinessException;
import io.bitpet.common.exception.ErrorCode;
import io.bitpet.nfc.domain.NfcTagBindHst;
import io.bitpet.nfc.domain.NfcTagMst;
import io.bitpet.nfc.domain.TagStockStatus;
import io.bitpet.nfc.dto.MyTagResponse;
import io.bitpet.nfc.dto.NfcPetProfileResponse;
import io.bitpet.nfc.dto.NfcScanResponse;
import io.bitpet.nfc.dto.LandingOwner;
import io.bitpet.nfc.dto.LandingProfile;
import io.bitpet.nfc.dto.TagLandingPet;
import io.bitpet.nfc.dto.TagResolveResponse;
import io.bitpet.pet.dto.PetOwnerResponse;
import io.bitpet.photo.repository.PhotoDtlRepository;
import io.bitpet.storage.S3Service;
import io.bitpet.nfc.repository.NfcTagBindHstRepository;
import io.bitpet.nfc.repository.NfcTagMstRepository;
import io.bitpet.pet.domain.PetMst;
import io.bitpet.pet.repository.PetMstRepository;
import io.bitpet.pet.service.PetKeeperService;
import io.bitpet.pet.service.PetService;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.stream.Collectors;

/**
 * NFC 태그 조회·연결·해제.
 *
 * <p>권한 규칙
 * <ul>
 *   <li>조회 : 연결된 개체의 <b>사육자</b>(OWNER/KEEPER)면 LINKED, 아니면 OWNED_BY_OTHER</li>
 *   <li>연결·이전·해제 : 개체의 <b>사육자</b>(OWNER/KEEPER). 이미 남이 쓰는 태그면 409</li>
 * </ul>
 *
 * <p><b>왜 연결이 OWNER 전용이 아닌가.</b> 이름표는 개체 이름이 새겨진 채로 팔린다.
 * 어느 개체용인지가 실물에 이미 박혀 있어서 붙이는 쪽에 판단의 여지가 없다 —
 * 소유권을 옮기는 동작이 아니라 이미 정해진 사실을 입력하는 동작이다.
 * 같이 키우는 사람이 이름표를 샀는데 못 붙이는 쪽이 더 이상하다.
 */
@Service
@RequiredArgsConstructor
@Transactional(readOnly = true)
public class NfcTagService {

    private final NfcTagMstRepository tagRepository;
    private final NfcTagBindHstRepository bindHistoryRepository;
    private final PetMstRepository petRepository;
    private final PetKeeperService petKeeperService;
    private final PetService petService;
    private final TagCodeGenerator tagCodeGenerator;
    private final PhotoDtlRepository photoRepository;   // 랜딩 페이지 대표 사진
    private final S3Service s3Service;
    private final io.bitpet.record.repository.WeightDtlRepository weightRepository;  // 이름표 프로필 최신 체중
    private final io.bitpet.auth.repository.UserMstRepository userRepository;  // 랜딩 페이지 주인 닉네임
    private final io.bitpet.pet.repository.PetRelationRlsRepository relationRepository;  // 랜딩 페이지 부모
    private final io.bitpet.community.service.BlockService blockService;          // 이름표 프로필 소유자 — 차단 관계면 감춘다

    // -------------------------------------------------------------------------
    // 조회
    // -------------------------------------------------------------------------

    /**
     * 태그 스캔 — 상태를 판정한다.
     * 존재하지 않는 코드는 404 (위조 태그 차단), 차단된 코드는 REVOKED 안내.
     *
     * <p><b>완전한 read-only 다.</b> 스캔 횟수도 세지 않고(V51), 연결 정리도 여기서 하지 않는다.
     * 조회 경로에 쓰기가 섞이면 스캔 한 번마다 UPDATE 가 돈다.
     */
    public TagResolveResponse resolve(Long userId, String tagCd) {
        NfcTagMst tag = findTag(tagCd);

        // 실재하지만 차단된 코드다. 404 로 뭉개면 "위조 태그"로 오인시킨다
        if (tag.isRevoked()) {
            return TagResolveResponse.revoked(tag.getTagCd());
        }
        if (!tag.isLinked()) {
            return TagResolveResponse.unlinked(tag.getTagCd());
        }
        if (!petKeeperService.isKeeper(userId, tag.getPetId())) {
            return TagResolveResponse.ownedByOther(tag.getTagCd());
        }
        // 개체가 소프트 삭제됐으면 미연결로 보여준다. 실제 연결 정리는 쓰기 경로(link)에서 한다.
        // 고아 개체(주인 탈퇴)도 같다 — 스캔 결과는 신규 참조의 입구라 고아를 노출하지 않는다.
        Optional<PetMst> pet = petRepository.findById(tag.getPetId());
        if (pet.isEmpty() || pet.get().isOrphaned()) {
            return TagResolveResponse.unlinked(tag.getTagCd());
        }
        return TagResolveResponse.linked(tag.getTagCd(), pet.get().getId(), pet.get().getName());
    }

    /**
     * 태그 스캔 (v2) — 상태 + 개체 카드.
     *
     * <p>{@link #resolve} 와 판정 규칙은 같고, 개체 정보를 카드로 함께 내려주는 것만 다르다.
     * 스캔 시트가 "이 개체가 맞나요?"를 그 자리에서 보여줘야 하는데 개체 상세를 다시 부르면
     * 남의 개체에서 403 이 나기 때문이다.
     *
     * <p><b>남의 개체면 소유자 정보를 담지 않는다</b> — 필드를 내려보내고 앱에서 감추는 게 아니라
     * 서버가 응답에서 빼 버린다. 사육기록·체중·커뮤니티 활동은 애초에 카드에 없다.
     */
    public NfcScanResponse scan(Long userId, String tagCd) {
        NfcTagMst tag = findTag(tagCd);

        if (tag.isRevoked()) return NfcScanResponse.revoked(tag.getTagCd());
        if (!tag.isLinked())  return NfcScanResponse.unlinked(tag.getTagCd());

        // 개체가 소프트 삭제됐거나 고아(주인 탈퇴)면 미연결로 보여준다.
        // 스캔 결과는 신규 참조의 입구라 고아를 노출하지 않는다.
        Optional<PetMst> found = petRepository.findById(tag.getPetId());
        if (found.isEmpty() || found.get().isOrphaned()) {
            return NfcScanResponse.unlinked(tag.getTagCd());
        }

        PetMst pet = found.get();
        boolean keeper = petKeeperService.isKeeper(userId, pet.getId());
        return keeper
                ? NfcScanResponse.linked(tag.getTagCd(), petService.cardOf(userId, pet, true))
                : NfcScanResponse.ownedByOther(tag.getTagCd(), petService.cardOf(userId, pet, false));
    }

    /**
     * 이름표로 찍은 개체의 프로필 — 카드 + 최근 체중 하나.
     *
     * <p><b>비공개 개체도 연다.</b> 이 경로에 닿으려면 실물 이름표의 코드가 있어야 한다.
     * 대신 연결된 개체가 없으면(미연결·차단·삭제·고아) 404 로 닫는다 — 스캔과 같은 판정이다.
     * 소유자는 사육자에게만 싣는다 ({@link #scan} 과 같은 규칙).
     */
    public NfcPetProfileResponse profile(Long userId, String tagCd) {
        NfcTagMst tag = findTag(tagCd);
        if (tag.isRevoked() || !tag.isLinked()) throw new BusinessException(ErrorCode.TAG_NOT_FOUND);

        PetMst pet = petRepository.findById(tag.getPetId())
                .filter(p -> !p.isOrphaned())
                .orElseThrow(() -> new BusinessException(ErrorCode.TAG_NOT_FOUND));
        return profileOf(userId, pet);
    }

    /**
     * 가계도에서 누른 남의 <b>공개</b> 개체 — 이름표와 같은 프로필 (2026-12-16 사용자 요청).
     *
     * <p>가계도 부모 카드를 누르면 따로 만든 공개 화면이 떴는데, 이름표 화면과 같은 걸로 통일했다.
     * 이 경로는 실물 이름표가 없으므로 <b>공개 개체(또는 내가 사육하는 개체)만</b> 연다 —
     * 비공개·고아·없는 개체는 전부 같은 404 ({@code PetService.getPublicCard} 와 같은 판정).
     */
    public NfcPetProfileResponse publicProfile(Long userId, Long petId) {
        PetMst pet = petRepository.findById(petId)
                .filter(p -> !p.isOrphaned())
                .filter(p -> "N".equals(p.getPrivateYn()) || petKeeperService.isKeeper(userId, p.getId()))
                .orElseThrow(() -> new BusinessException(ErrorCode.PET_NOT_FOUND));
        return profileOf(userId, pet);
    }

    private NfcPetProfileResponse profileOf(Long userId, PetMst pet) {
        boolean keeper = petKeeperService.isKeeper(userId, pet.getId());
        // 체중은 최신 값 하나만 — 이력은 기록이라 이 경로로 내보내지 않는다
        Double latestWeight = weightRepository.findLatestByPetIds(List.of(pet.getId()))
                .stream().findFirst().map(r -> r.getWeightG().doubleValue()).orElse(null);
        return new NfcPetProfileResponse(petService.cardOf(userId, pet, keeper), latestWeight,
                ownerOf(userId, pet.getId()),
                petService.parentCardsOf(userId, pet.getId()));
    }

    /**
     * 이름표 프로필의 소유자 — 가계도 카드와 같은 규칙({@link PetOwnerResponse#of}).
     * 차단 관계면 닉네임을 감춘 것과 똑같이 내린다. 눌러도 프로필이 열리지 않을 사람이고,
     * "차단했음"을 따로 드러낼 이유도 없다.
     */
    private PetOwnerResponse ownerOf(Long requesterId, Long petId) {
        return petKeeperService.ownerIdOf(petId)
                .flatMap(userRepository::findById)
                .map(u -> blockService.isHidden(requesterId, u.getId())
                        ? PetOwnerResponse.hidden()
                        : PetOwnerResponse.of(u.getId(), u.getName(), requesterId,
                                u.isShowNicknameInPedigree()))
                .orElse(PetOwnerResponse.orphaned());
    }

    /**
     * 이름표 웹 페이지({@code /t/{tagCd}})용. 없거나 미연결이거나 차단됐거나 고아면 empty.
     *
     * <p><b>비공개 개체도 연다</b> — 실물 이름표를 손에 쥔 사람만 닿는 경로다(코드는 6자 랜덤).
     * 담는 범위는 {@link TagLandingPet} 참고 (2026-12-07 갤러리·최신 체중·사육자 프로필 링크 추가,
     * 마지막 기록 줄 제거).
     *
     * <p>주인 닉네임은 가계도와 같은 규칙을 쓴다({@code show_nickname_in_pedigree}).
     * 거기서 숨긴 사람이 이름표에서는 드러나면 설정의 의미가 없다.
     */
    public Optional<TagLandingPet> peekPet(String tagCd) {
        return tagRepository.findById(normalize(tagCd))
                .filter(tag -> !tag.isRevoked())
                .map(NfcTagMst::getPetId)
                .flatMap(petRepository::findById)
                .filter(pet -> !pet.isOrphaned())
                .map(this::landingOf);
    }

    /**
     * 공개 개체 웹 페이지({@code /p/{serialNo}}, 2026-12-07) — 부모 사진·사육자 프로필의 개체 목록에서
     * 넘어오는 자리다. 이름표가 없는 개체도 있으니 일련번호로 연다.
     *
     * <p>⛔ <b>공개 개체({@code private_yn = 'N'})만.</b> 일련번호는 가계도·검색에 이미 보이는 값이라
     * 이름표 코드처럼 "손에 쥔 사람만" 이 성립하지 않는다. 비공개면 empty — 있는지조차 알리지 않는다.
     */
    public Optional<TagLandingPet> peekPublicPet(String serialNo) {
        if (serialNo == null || serialNo.isBlank() || serialNo.length() > 8) return Optional.empty();
        return petRepository.findBySerialNo(serialNo.strip().toUpperCase())
                .filter(pet -> "N".equals(pet.getPrivateYn()))
                .filter(pet -> !pet.isOrphaned())
                .map(this::landingOf);
    }

    /**
     * 사육자 웹 프로필({@code /u/{userId}}, 2026-12-07). 앱 공개 프로필과 같은 범위 — 공개 개체만.
     *
     * <p>닉네임을 감춘 사람은 empty. 앱에선 프로필을 열고 개체만 비우지만(커뮤니티에선 닉네임이 원래
     * 보이므로), 웹은 그 경로가 없다 — 여기 닿는 건 개체 페이지의 사육자 링크뿐인데 그 링크가
     * 애초에 안 붙는다. 주소를 직접 친 경우에도 열지 않는다.
     */
    public Optional<LandingProfile> peekProfile(Long userId) {
        return userRepository.findById(userId)
                .filter(io.bitpet.auth.domain.UserMst::isShowNicknameInPedigree)
                .map(u -> new LandingProfile(
                        u.getId(),
                        u.getName(),
                        s3Service.resolveUrl(u.getProfileImageUrl()),
                        u.getProfileColor(),
                        u.getBio(),
                        petRepository.findAllByUserIdAndPrivateYn(u.getId(), "N").stream()
                                .filter(p -> !p.isOrphaned())
                                .sorted(java.util.Comparator.comparing(PetMst::getId).reversed())
                                .map(p -> new LandingProfile.Pet(
                                        p.getSerialNo(),
                                        p.getName(),
                                        p.getSpecies() != null ? p.getSpecies().getNameKo() : null,
                                        genderLabel(p),
                                        resolvePhotoUrl(p)))
                                .toList()));
    }

    private TagLandingPet landingOf(PetMst pet) {
        var weight = weightRepository.findAllByPetIdInOrderByMeasuredAtDesc(
                        List.of(pet.getId()), org.springframework.data.domain.PageRequest.of(0, 1))
                .stream().findFirst();
        return new TagLandingPet(
                pet.getName(),
                pet.getSpecies() != null ? pet.getSpecies().getNameKo() : null,
                morphNamesOf(pet),
                genderLabel(pet),
                resolvePhotoUrl(pet),
                galleryOf(pet.getId()),
                weight.map(w -> w.getWeightG().doubleValue()).orElse(null),
                weight.map(io.bitpet.record.domain.WeightDtl::getMeasuredAt).orElse(null),
                "N".equals(pet.getPrivateYn()) ? blankToNull(pet.getDescription()) : null,
                landingOwnerOf(pet.getId()),
                parentsOf(pet));
    }

    private static String blankToNull(String s) {
        return s == null || s.isBlank() ? null : s.strip();
    }

    private static List<String> morphNamesOf(PetMst pet) {
        return pet.getMorphs().stream()
                .map(m -> m.getMorph().getNameKo())
                .filter(java.util.Objects::nonNull)
                .toList();
    }

    private static String genderLabel(PetMst pet) {
        return switch (pet.getGender()) {
            case MALE   -> "수컷";
            case FEMALE -> "암컷";
            case null, default -> null;
        };
    }

    /** 갤러리 — 앱 갤러리와 같은 순서(최근 올린 순). 웹은 썸네일로 충분하다. 30장에서 끊는다 */
    private List<String> galleryOf(Long petId) {
        return photoRepository
                .findAllByEntityTypeAndEntityIdOrderByDisplayOrderAscCreatedAtDescIdDesc(
                        io.bitpet.photo.domain.EntityType.PET, petId)
                .stream()
                .limit(30)
                .map(p -> s3Service.resolveUrl(p.displayKey()))
                .filter(java.util.Objects::nonNull)
                .toList();
    }

    /**
     * 부모 개체 — 아빠·엄마 순. 등록된 게 없으면 빈 목록.
     *
     * <p><b>왜 이름만 기본으로 내보내는가.</b> 가계도 부모 등록은 상대 승인 없이 되는 구조라
     * (그게 의도된 설계다 — CLAUDE.md "가계도 부모 등록"), 부모 칸에는 남의 개체가 들어올 수 있다.
     * 그 개체의 주인은 이 이름표를 산 적도, 공개에 동의한 적도 없다. 그런데 이 페이지는
     * 코드만 알면 로그인 없이 열린다. 그래서 혈통 확인에 꼭 필요한 <b>이름</b>만 기본으로 둔다.
     *
     * <p><b>모프는 두 경우에만 붙인다.</b>
     * <ul>
     *   <li>부모가 <b>공개 개체</b>({@code private_yn = 'N'}) — 주인이 전체 검색 노출을 이미 허용했다</li>
     *   <li>부모의 주인이 <b>이 개체의 주인과 같다</b> — 자기 정보를 자기 이름표에 싣는 것뿐이다</li>
     * </ul>
     * <b>사진과 개체 페이지 링크는 공개 개체일 때만</b> (2026-12-07) — 링크 끝의 {@code /p/} 페이지가
     * 공개 개체만 열기 때문이기도 하다.
     *
     * <p>소프트 삭제된 부모는 {@code @SQLRestriction} 이 걸러준다. 고아 개체(주인 탈퇴)는
     * <b>남긴다</b> — 익명화 보존의 목적 자체가 혈통 식별이고, 이름은 그래서 살려둔 값이다.
     * 고아 부모는 공개여도 링크를 달지 않는다({@code /p/} 가 고아를 열지 않는다).
     */
    private List<io.bitpet.nfc.dto.TagLandingParent> parentsOf(PetMst pet) {
        Long ownerId = petKeeperService.ownerIdOf(pet.getId()).orElse(null);

        return relationRepository.findAllByChildPetId(pet.getId()).stream()
                .sorted(java.util.Comparator.comparing(r -> r.getRelationType().name()))  // FATHER → MOTHER
                .map(rel -> {
                    PetMst parent = rel.getParentPet();
                    boolean isPublic = "N".equals(parent.getPrivateYn());
                    boolean linkable = isPublic && !parent.isOrphaned();
                    boolean showMorphs = isPublic
                            || (ownerId != null
                                && petKeeperService.ownerIdOf(parent.getId())
                                        .map(ownerId::equals).orElse(false));
                    return new io.bitpet.nfc.dto.TagLandingParent(
                            rel.getRelationType() == io.bitpet.pet.domain.RelationType.FATHER ? "아빠" : "엄마",
                            parent.getName(),
                            showMorphs ? morphNamesOf(parent) : List.of(),
                            linkable ? resolvePhotoUrl(parent) : null,
                            linkable ? parent.getSerialNo() : null);
                })
                .toList();
    }

    /**
     * 사육자 한 줄. 닉네임 숨김이면 "비공개"(링크·사진 없음), 주인을 특정할 수 없으면 null.
     *
     * <p>판정 소스는 {@code pet_keeper_rls}(OWNER)다. ⛔ {@code pet_mst.user_id} 를 쓰지 말 것 —
     * 표시용 비정규화 값이라 소유권 이전 뒤에 옛 주인이 남을 수 있다.
     */
    private LandingOwner landingOwnerOf(Long petId) {
        return petKeeperService.ownerIdOf(petId)
                .flatMap(userRepository::findById)
                .map(u -> u.isShowNicknameInPedigree()
                        ? new LandingOwner(u.getId(), u.getName(),
                                s3Service.resolveUrl(u.getProfileImageUrl()), u.getProfileColor())
                        : new LandingOwner(null, "비공개", null, u.getProfileColor()))
                .orElse(null);
    }

    private String resolvePhotoUrl(PetMst pet) {
        if (pet.getProfilePhotoId() == null) return null;
        return photoRepository.findById(pet.getProfilePhotoId())
                .map(p -> s3Service.resolveUrl(p.displayKey()))
                .orElse(null);
    }

    /** 마이페이지 — 내가 연결한 태그 목록 */
    public List<MyTagResponse> listMyTags(Long userId) {
        List<NfcTagMst> tags = tagRepository.findAllByUserIdOrderByLinkedAtDesc(userId);
        Map<Long, String> petNames = petRepository
                .findAllById(tags.stream().map(NfcTagMst::getPetId).filter(java.util.Objects::nonNull).toList())
                .stream()
                .collect(Collectors.toMap(PetMst::getId, PetMst::getName, (a, b) -> a));

        return tags.stream()
                .map(t -> new MyTagResponse(
                        t.getTagCd(),
                        t.getPetId(),
                        petNames.get(t.getPetId()),
                        t.getLinkedAt(),
                        t.getStatus(),
                        t.getChipType()))
                .toList();
    }

    // -------------------------------------------------------------------------
    // 연결 / 해제
    // -------------------------------------------------------------------------

    /**
     * @deprecated {@link #bind} 로 대체됐다. 내 다른 개체로의 이전을 확인 없이 수행하는
     *             기존 동작을 그대로 유지하기 위해 {@code rebind = true} 로 넘긴다.
     */
    @Deprecated
    @Transactional
    public TagResolveResponse link(Long userId, String tagCd, Long petId) {
        PetMst pet = bind(userId, tagCd, petId, true);
        return TagResolveResponse.linked(normalize(tagCd), pet.getId(), pet.getName());
    }

    /**
     * 태그 바인딩 (POST /api/v1/nfc/bindings).
     *
     * <p>권한 검증은 {@code pet_mst.user_id} 가 아니라 <b>pet_keeper_rls</b> 기준이다.
     * {@code user_id} 는 표시용 비정규화 값이고 고아 개체에서는 null 이 된다.
     * 이 검증이 없으면 남의 개체에 내 태그를 붙일 수 있다.
     *
     * <p>이미 붙어 있는 태그의 처리는 세 갈래다.
     * <ul>
     *   <li>남의 개체 → 409 {@code TAG_ALREADY_LINKED}. 원 사육자가 먼저 해제해야 한다</li>
     *   <li>내 다른 개체 → {@code rebind=false} 면 409 {@code TAG_REBIND_CONFIRM_REQUIRED}.
     *       이름이 새겨진 이름표를 실제로 옮길 일은 없으므로 이 갈래는 사실상
     *       <b>잘못 붙인 걸 되돌리는 경로</b>다. 그래서 막지 않고 확인만 받는다 —
     *       대신 어느 개체에 붙어 있었는지를 메시지에 담아 실수를 알아채게 한다</li>
     *   <li>붙어 있던 개체가 이미 삭제됨 → 붙잡아 둘 이유가 없다. 확인 없이 푼다</li>
     * </ul>
     *
     * @return 연결된 개체
     */
    @Transactional
    public PetMst bind(Long userId, String tagCd, Long petId, boolean rebind) {
        NfcTagMst tag = findTag(tagCd);

        if (tag.isRevoked()) {
            throw new BusinessException(ErrorCode.TAG_REVOKED);
        }
        Long prevPetId = tag.getPetId();
        if (prevPetId != null && !prevPetId.equals(petId)) {
            assertRebindAllowed(userId, tag, rebind);
        }
        PetMst pet = petKeeperService.assertKeeper(userId, petId);

        tag.linkTo(pet.getId(), userId);
        // 같은 개체에 다시 붙인 건 이력이 아니다 (스캔 후 무심코 재연결)
        if (!pet.getId().equals(prevPetId)) {
            bindHistoryRepository.save(
                    NfcTagBindHst.bound(tag.getTagCd(), pet.getId(), prevPetId, userId));
        }
        return pet;
    }

    /** 이미 연결된 태그를 옮겨도 되는지. 안 되면 여기서 예외로 끝난다 */
    private void assertRebindAllowed(Long userId, NfcTagMst tag, boolean rebind) {
        Optional<PetMst> current = petRepository.findById(tag.getPetId());
        if (current.isEmpty()) {
            return; // 붙어 있던 개체가 사라졌다 — 확인을 물을 대상 자체가 없다
        }
        // 지금 붙어 있는 개체를 같이 키우는 사람인지로 판단한다.
        // tag.userId(붙인 본인)로 보면, 공동사육자가 붙인 이름표를 정작 소유자가 못 고친다
        if (!petKeeperService.isKeeper(userId, tag.getPetId())) {
            throw new BusinessException(ErrorCode.TAG_ALREADY_LINKED);
        }
        if (!rebind) {
            // 어느 개체에서 떼어내는지 알려줘야 사용자가 확인을 할 수 있다
            throw new BusinessException(ErrorCode.TAG_REBIND_CONFIRM_REQUIRED,
                    "이 태그는 '" + current.get().getName() + "'에 연결되어 있습니다. 옮길까요?");
        }
    }

    @Transactional
    public void unlink(Long userId, String tagCd) {
        NfcTagMst tag = findTag(tagCd);
        assertCanManage(userId, tag);
        Long prevPetId = tag.getPetId();
        tag.unlink();
        if (prevPetId != null) {
            bindHistoryRepository.save(NfcTagBindHst.unbound(tag.getTagCd(), prevPetId, userId));
        }
    }

    /** 태그 한 장의 연결 내역 (최신순) — 그 태그를 다룰 수 있는 사람만. 분쟁 확인용 */
    public List<NfcTagBindHst> bindHistory(Long userId, String tagCd) {
        NfcTagMst tag = findTag(tagCd);
        assertCanManage(userId, tag);
        return bindHistoryRepository.findAllByTagCdOrderByIdDesc(tag.getTagCd());
    }

    /**
     * 태그를 다룰 수 있는 사람 — 붙인 본인이거나, 지금 붙어 있는 개체의 사육자.
     *
     * <p>둘을 모두 봐야 한다. 붙인 사람만 보면 공동사육자가 붙인 이름표를 소유자가 떼지 못하고,
     * 개체 사육자만 보면 미연결 재고 태그(개체가 없다)를 산 본인이 손대지 못한다.
     */
    private void assertCanManage(Long userId, NfcTagMst tag) {
        if (tag.isOwnedBy(userId)) return;
        if (tag.getPetId() != null && petKeeperService.isKeeper(userId, tag.getPetId())) return;
        throw new BusinessException(ErrorCode.TAG_ACCESS_DENIED);
    }

    // -------------------------------------------------------------------------
    // 재고 생산 (어드민)
    // -------------------------------------------------------------------------

    /**
     * 미연결 재고 태그 {@code count} 개 발급. 반환된 코드를 실물 칩에 굽는다.
     *
     * <p>{@code batchNo} 는 불량 회수 단위다. 한 번에 굽는 묶음마다 다른 값을 주면
     * 나중에 배치 단위로 통째로 차단할 수 있다.
     */
    @Transactional
    public List<String> issueStock(int count, String chipType, String batchNo) {
        List<NfcTagMst> tags = tagCodeGenerator.generateUnique(count).stream()
                .map(cd -> NfcTagMst.stock(cd, chipType, batchNo))
                .toList();
        tagRepository.saveAll(tags);
        return tags.stream().map(NfcTagMst::getTagCd).sorted().toList();
    }

    /**
     * 주문 건 사전 연결 — 각인할 이름을 정하는 시점에 이미 어느 개체인지 알기 때문에
     * 출고 전에 서버가 붙여 둔다. 고객은 받아서 찍기만 하면 된다.
     *
     * <p>사육자 검증을 하지 않는다. 어드민은 그 개체의 사육자가 아니므로 검증을 걸면
     * 이 동작 자체가 불가능하다. 대신 <b>태그 소유자는 어드민이 아니라 개체의 소유자로 단다</b> —
     * 어드민으로 달면 고객 마이페이지의 태그 목록에 안 뜨고 어드민 목록에 쌓인다.
     *
     * <p>이력의 actor 는 어드민이다. 나중에 "내가 붙인 적 없는데 연결돼 있다"는 문의가 오면
     * 누가 붙였는지가 여기 남아 있어야 한다.
     */
    @Transactional
    public PetMst bindByAdmin(Long adminUserId, String tagCd, Long petId) {
        NfcTagMst tag = findTag(tagCd);
        if (tag.isRevoked()) {
            throw new BusinessException(ErrorCode.TAG_REVOKED);
        }
        PetMst pet = petRepository.findById(petId)
                .filter(p -> !p.isOrphaned())
                .orElseThrow(() -> new BusinessException(ErrorCode.PET_NOT_FOUND));

        Long prevPetId = tag.getPetId();
        tag.linkTo(pet.getId(), petKeeperService.ownerIdOf(pet.getId()).orElse(null));
        if (!pet.getId().equals(prevPetId)) {
            bindHistoryRepository.save(
                    NfcTagBindHst.bound(tag.getTagCd(), pet.getId(), prevPetId, adminUserId));
        }
        return pet;
    }

    /**
     * 분실·복제 사고 태그 영구 차단. 연결도 함께 끊는다.
     * 되돌리는 API 는 두지 않는다 — 차단된 코드가 되살아나면 차단의 의미가 없다.
     */
    @Transactional
    public int revoke(List<String> tagCds) {
        return revokeAll(tagRepository.findAllById(
                tagCds.stream().map(NfcTagService::normalize).distinct().toList()));
    }

    /** 배치 단위 회수 — 불량 생산분을 통째로 차단 */
    @Transactional
    public int revokeBatch(String batchNo) {
        return revokeAll(tagRepository.findAllByBatchNo(batchNo));
    }

    /** 차단은 연결을 끊는 행위이기도 하다 — 끊긴 사실을 이력에 남긴다 (actor 는 어드민이라 null) */
    private int revokeAll(List<NfcTagMst> tags) {
        for (NfcTagMst tag : tags) {
            Long prevPetId = tag.getPetId();
            tag.revoke();
            bindHistoryRepository.save(NfcTagBindHst.revoked(tag.getTagCd(), prevPetId, null));
        }
        return tags.size();
    }

    public Map<String, Long> stockStats() {
        return Map.of(
                "unsold",   tagRepository.countByStatus(TagStockStatus.STOCK),
                "linked",   tagRepository.countByStatus(TagStockStatus.BOUND),
                "released", tagRepository.countByStatus(TagStockStatus.SOLD),
                "revoked",  tagRepository.countByStatus(TagStockStatus.REVOKED));
    }

    // -------------------------------------------------------------------------

    private NfcTagMst findTag(String tagCd) {
        return tagRepository.findById(normalize(tagCd))
                .orElseThrow(() -> new BusinessException(ErrorCode.TAG_NOT_FOUND));
    }

    /** 태그 코드는 대문자 풀만 사용 — 소문자 URL 로 들어와도 받아준다 */
    private static String normalize(String tagCd) {
        return tagCd == null ? "" : tagCd.trim().toUpperCase();
    }
}
