package io.bitpet.nfc.dto;

import java.util.List;

/**
 * 웹 개체 페이지에 보여줄 부모 개체 한 마리.
 *
 * <p><b>부모는 남의 개체일 수 있다.</b> 가계도 부모 등록은 상대 승인 없이 되므로
 * (CLAUDE.md "가계도 부모 등록"), 이름표를 산 사람이 자기 개체에 남의 개체를 부모로 걸어두면
 * 그 남의 개체 정보가 아무나 여는 공개 URL 에 실려 나가게 된다. 그래서 기본은 <b>이름</b>뿐이고,
 * <b>사진과 개체 페이지 링크는 부모가 공개 개체({@code private_yn = 'N'})일 때만</b> 붙는다 (2026-12-07) —
 * 공개 개체는 주인이 이미 전체 검색 노출을 허용한 것이라 그 페이지가 따로 열려 있다.
 *
 * @param roleLabel  "아빠" / "엄마"
 * @param name       개체 이름. 주인이 탈퇴한 익명화 개체도 이름은 남는다(V54)
 * @param morphNames 모프. 공개 조건을 만족하지 못하면 <b>빈 목록</b>
 * @param imageUrl   대표 사진. 공개 개체가 아니면 null
 * @param serialNo   공개 개체 페이지({@code /p/{serialNo}}) 링크용. 공개 개체가 아니면 null
 */
public record TagLandingParent(
        String roleLabel,
        String name,
        List<String> morphNames,
        String imageUrl,
        String serialNo
) {}
