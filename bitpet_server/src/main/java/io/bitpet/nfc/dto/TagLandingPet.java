package io.bitpet.nfc.dto;

import java.time.Instant;
import java.util.List;

/**
 * 웹 개체 페이지(이름표 {@code /t/{tagCd}} · 공개 개체 {@code /p/{serialNo}})에 보여줄 개체 정보.
 *
 * <p><b>노출 범위</b> (2026-12-07 사용자 결정으로 넓혔다) — 이름·종·모프·성별·대표 사진에
 * <b>갤러리 사진</b>과 <b>최신 체중 하나</b>, 사육자 프로필 링크까지. 앱 이름표 화면에서 남에게 보여주던
 * 범위에 갤러리를 더한 것이다. 이 페이지는 로그인 없이 열리는 공개 URL 이라는 점을 잊지 말 것.
 *
 * <p><b>개체 메모</b>(pet_mst.description)는 공개 개체일 때만 담는다 (2026-12-16 사용자 결정).
 * 이름표 경로는 비공개 개체도 열리므로 그때는 비운다.
 *
 * <p>⛔ 체중 <b>이력</b>·급여·청소·기록 메모(memo_dtl)·루틴, 생일·입양일, 주인 이메일·연락처는 여전히 담지 않는다.
 * "마지막 기록(종류·시점)" 줄은 2026-12-07 에 뺐다.
 *
 * <p>부모는 {@link TagLandingParent} 참고 — 남의 개체가 섞이는 자리라 노출 범위가 더 좁다.
 */
public record TagLandingPet(
        String name,
        String speciesName,
        List<String> morphNames,
        String genderLabel,      // 수컷 / 암컷 / null(미구분)
        String imageUrl,         // 대표 사진 (없으면 null)
        List<String> galleryUrls,  // 갤러리 사진 (썸네일 우선, 최근 올린 순, 최대 30장)
        Double latestWeightG,    // 최신 체중(g) — 없으면 null
        Instant latestWeightAt,  // 그 체중을 잰 시각 — 없으면 null
        String description,      // 개체 메모 — 공개 개체일 때만 (2026-12-16). 비공개면 null
        LandingOwner owner,      // 사육자. 알 수 없으면 null
        List<TagLandingParent> parents  // 아빠·엄마 (등록된 것만, 없으면 빈 목록)
) {}
