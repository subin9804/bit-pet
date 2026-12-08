package io.bitpet.nfc.controller;

import io.bitpet.common.config.DeeplinkProperties;
import io.bitpet.nfc.dto.LandingOwner;
import io.bitpet.nfc.dto.LandingProfile;
import io.bitpet.nfc.dto.TagLandingPet;
import io.bitpet.nfc.service.NfcTagService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;
import java.util.Optional;

/**
 * 앱 미설치자용 웹 페이지 — 이름표({@code /t/{tagCd}}), 공개 개체({@code /p/{serialNo}}),
 * 사육자 프로필({@code /u/{userId}}).
 *
 * <p>태그를 스캔하면 OS 가 {@code https://{host}/t/{tagCd}} 를 연다. 앱이 설치되어 있고 App Links
 * 검증이 끝났다면 브라우저를 거치지 않고 앱이 열리므로 이 페이지는 보이지 않는다.
 * 미설치자에게 404 가 뜨는 것이 최악이므로 반드시 이 페이지가 있어야 한다.
 *
 * <p><b>노출 범위</b> (2026-12-07 사용자 결정으로 넓혔다) — 이름·종·모프·성별·대표 사진·갤러리·최신 체중 하나,
 * 사육자 닉네임·사진(프로필로 이동). 부모는 공개 개체일 때만 사진·링크. 자세한 규칙은
 * {@link TagLandingPet} · {@link io.bitpet.nfc.dto.TagLandingParent} · {@link LandingOwner} 참고.
 * ⛔ 체중 이력·급여·청소·메모 같은 사육 기록, 생일·입양일, 주인 연락처는 절대 내려주지 않는다.
 *
 * <p><b>모양은 앱 이름표 화면(NfcPetProfileView)을 따른다</b> — 색 값은 앱 토큰에서 옮겨 왔다.
 * 배경은 <b>한 가지 색</b>(캔버스)이다 (2026-12-07 — 위쪽 연민트 밴드를 걷었다).
 *
 * <p><b>설치 유도는 아주 약하게.</b> 이 페이지의 주인공은 개체다. 설치 링크는 맨 아래 작은
 * 한 줄로만 둔다 — 광고처럼 보이는 순간 이름표의 신뢰가 깎인다.
 */
@Tag(name = "Deep Link")
@RestController
@RequiredArgsConstructor
public class TagLandingController {

    private static final String HTML = MediaType.TEXT_HTML_VALUE + ";charset=UTF-8";

    private final NfcTagService nfcTagService;
    private final DeeplinkProperties deeplinkProperties;

    @Operation(summary = "NFC 태그 랜딩 페이지 (미설치자용 HTML)")
    @GetMapping(value = "/t/{tagCd}", produces = HTML)
    public ResponseEntity<String> landing(@PathVariable String tagCd) {
        Optional<TagLandingPet> pet;
        try {
            pet = nfcTagService.peekPet(tagCd);
        } catch (Exception e) {
            pet = Optional.empty();
        }

        String code = escape(tagCd);
        return ResponseEntity.ok(pet
                .map(p -> petPage(p, "이름표", code))
                .orElseGet(() -> emptyPage(
                        "이름표",
                        "연결되지 않은 이름표",
                        "아직 개체와 연결되지 않은 태그예요.<br>앱에서 스캔하면 개체를 연결할 수 있어요.",
                        code)));
    }

    /** 존재하지 않는 태그 코드 — 위조 차단. 404 지만 빈 화면 대신 안내를 보여준다. */
    @GetMapping(value = "/t", produces = HTML)
    public ResponseEntity<String> landingWithoutCode() {
        return notFound(emptyPage("이름표", "유효하지 않은 이름표", "태그 코드가 확인되지 않아요.", ""));
    }

    @Operation(summary = "공개 개체 웹 페이지 (부모·사육자 프로필에서 이동)")
    @GetMapping(value = "/p/{serialNo}", produces = HTML)
    public ResponseEntity<String> publicPet(@PathVariable String serialNo) {
        Optional<TagLandingPet> pet;
        try {
            pet = nfcTagService.peekPublicPet(serialNo);
        } catch (Exception e) {
            pet = Optional.empty();
        }
        return pet.map(p -> ResponseEntity.ok(petPage(p, "개체", "")))
                .orElseGet(() -> notFound(emptyPage("개체",
                        "볼 수 없는 개체", "비공개로 바뀌었거나 없는 개체예요.", "")));
    }

    @Operation(summary = "사육자 웹 프로필 (공개 개체 목록)")
    @GetMapping(value = "/u/{userId}", produces = HTML)
    public ResponseEntity<String> profile(@PathVariable String userId) {
        Optional<LandingProfile> profile;
        try {
            profile = nfcTagService.peekProfile(Long.parseLong(userId));
        } catch (Exception e) {
            profile = Optional.empty();
        }
        return profile.map(p -> ResponseEntity.ok(profilePage(p)))
                .orElseGet(() -> notFound(emptyPage("사육자",
                        "볼 수 없는 프로필", "공개하지 않았거나 없는 프로필이에요.", "")));
    }

    private static ResponseEntity<String> notFound(String html) {
        return ResponseEntity.status(HttpStatus.NOT_FOUND)
                .contentType(MediaType.valueOf(HTML))
                .body(html);
    }

    // -------------------------------------------------------------------------
    // HTML — 개체
    // -------------------------------------------------------------------------

    private String petPage(TagLandingPet pet, String barTitle, String tagCd) {
        String name = escape(pet.name());

        StringBuilder chips = new StringBuilder();
        for (String m : pet.morphNames()) {
            chips.append("<span class=\"chip\">").append(escape(m)).append("</span>");
        }

        String photo = pet.imageUrl() != null
                ? "<img class=\"avatar\" src=\"" + escape(pet.imageUrl()) + "\" alt=\"\">"
                : "<div class=\"avatar placeholder\"><img src=\"/brand/icon-512.png\" alt=\"\"></div>";

        // 사육자 · 몸무게 — 앱 이름표 화면의 정보 카드. 체중은 최신 값 하나만이다
        StringBuilder rows = new StringBuilder();
        if (pet.owner() != null) {
            rows.append(ownerRow(pet.owner()));
        }
        // 몸무게는 기록이 없어도 줄을 남기고 "-" (2026-12-08) — 칸이 빠지면 화면이 들쭉날쭉해진다
        rows.append(row("몸무게", pet.latestWeightG() != null
                ? "<b>" + formatWeight(pet.latestWeightG())
                        + "<i>" + escape(relativeDay(pet.latestWeightAt())) + "</i></b>"
                : "<b class=\"none\">-</b>"));

        // 갤러리 — 3열 정사각. 누르면 사진만 크게(새 탭)
        StringBuilder gallery = new StringBuilder();
        for (String url : pet.galleryUrls()) {
            String u = escape(url);
            gallery.append("<a class=\"shot\" href=\"").append(u).append("\" target=\"_blank\" rel=\"noopener\">")
                   .append("<img src=\"").append(u).append("\" alt=\"\" loading=\"lazy\"></a>");
        }

        // 부모 — 몸무게 카드 바로 밑, 아빠·엄마가 반 칸씩 한 줄 (2026-12-08). 등록 안 된 쪽도 칸을 남기고 "-".
        // 공개 개체면 사진과 함께 그 개체 페이지로 넘어간다. 아니면 이름(과 모프)만
        StringBuilder parents = new StringBuilder();
        for (String role : List.of("아빠", "엄마")) {
            var p = pet.parents().stream().filter(x -> role.equals(x.roleLabel())).findFirst().orElse(null);
            if (p == null) {
                parents.append("<div class=\"card parent vacant\">")
                       .append(smallAvatar(null, null, null, 36))
                       .append("<span class=\"who\"><small>").append(role).append("</small>")
                       .append("<b class=\"none\">-</b></span></div>");
                continue;
            }
            boolean link = p.serialNo() != null;
            parents.append(link
                    ? "<a class=\"card parent\" href=\"/p/" + escape(p.serialNo()) + "\">"
                    : "<div class=\"card parent\">");
            parents.append(link
                    ? smallAvatar(p.imageUrl(), null, p.name(), 36)
                    : smallAvatar(null, null, null, 36));
            parents.append("<span class=\"who\"><small>").append(escape(p.roleLabel())).append("</small>")
                   .append("<b>").append(escape(p.name())).append("</b>");
            if (!p.morphNames().isEmpty()) {
                parents.append("<i>").append(escape(String.join(" · ", p.morphNames()))).append("</i>");
            }
            parents.append("</span>");
            parents.append(link ? "</a>" : "</div>");
        }

        String body = """
                  %s
                  <main>
                    <div class="hero">
                      %s
                      <div class="hero-text">
                        <h1><span class="name">%s</span>%s</h1>
                        %s
                        %s
                      </div>
                    </div>
                    %s
                    %s
                    %s
                    <p class="note">사육 기록은 사육자만 볼 수 있어요.</p>
                    %s
                  </main>
                """.formatted(
                topBar(barTitle),
                photo,
                name, sexMark(pet.genderLabel()),
                pet.speciesName() != null ? "<p class=\"species\">" + escape(pet.speciesName()) + "</p>" : "",
                chips.length() > 0 ? "<div class=\"chips\">" + chips + "</div>" : "",
                rows.length() > 0 ? "<div class=\"card\">" + rows + "</div>" : "",
                "<div class=\"parents\">" + parents + "</div>",
                gallery.length() > 0
                        ? "<p class=\"section\">갤러리</p><div class=\"gallery\">" + gallery + "</div>"
                        : "",
                tagCd.isEmpty() ? "" : "<p class=\"code\">" + tagCd + "</p>");

        return page(name, body, "테일로그로 기록되는 개체예요");
    }

    /** 사육자 줄 — 사진(없으면 프로필 색 동그라미) + 닉네임. 공개면 프로필로 넘어간다 */
    private static String ownerRow(LandingOwner o) {
        String inner = smallAvatar(o.imageUrl(), o.profileColor(), o.userId() == null ? null : o.name(), 28)
                + "<b>" + escape(o.name()) + "</b>";
        if (o.userId() == null) {
            return "<div class=\"row\"><span class=\"label\">사육자</span><b class=\"owner\">" + inner + "</b></div>";
        }
        return "<a class=\"row\" href=\"/u/" + o.userId() + "\"><span class=\"label\">사육자</span><b class=\"owner\">"
                + inner + "</b>" + CHEVRON + "</a>";
    }

    // -------------------------------------------------------------------------
    // HTML — 사육자 프로필
    // -------------------------------------------------------------------------

    private String profilePage(LandingProfile p) {
        String nick = escape(p.nickname());

        String avatar = p.imageUrl() != null
                ? "<img class=\"avatar\" src=\"" + escape(p.imageUrl()) + "\" alt=\"\">"
                : initialAvatar(p.profileColor(), p.nickname(), "avatar", "");

        StringBuilder pets = new StringBuilder();
        for (var pet : p.pets()) {
            String photo = pet.imageUrl() != null
                    ? "<img src=\"" + escape(pet.imageUrl()) + "\" alt=\"\" loading=\"lazy\">"
                    : "<img class=\"blank\" src=\"/brand/icon-512.png\" alt=\"\">";
            pets.append("<a class=\"pet\" href=\"/p/").append(escape(pet.serialNo())).append("\">")
                .append("<div class=\"thumb\">").append(photo).append("</div>")
                .append("<div class=\"pet-text\"><b><span class=\"nm\">").append(escape(pet.name())).append("</span>")
                .append(sexMark(pet.genderLabel()))
                .append("</b>");
            if (pet.speciesName() != null) {
                pets.append("<small>").append(escape(pet.speciesName())).append("</small>");
            }
            pets.append("</div></a>");
        }

        String body = """
                  %s
                  <main>
                    <div class="hero">
                      %s
                      <div class="hero-text">
                        <h1><span class="name">%s</span></h1>
                        <p class="species">공개 개체 %d마리</p>
                      </div>
                    </div>
                    %s
                    <p class="section">공개 개체</p>
                    %s
                  </main>
                """.formatted(
                topBar("사육자"),
                avatar,
                nick, p.pets().size(),
                p.bio() != null ? "<div class=\"card bio\">" + escape(p.bio()) + "</div>" : "",
                pets.length() > 0
                        ? "<div class=\"pets\">" + pets + "</div>"
                        : "<div class=\"card none\">공개한 개체가 아직 없어요.</div>");

        return page(nick, body, "테일로그로 기록하는 사육자예요");
    }

    // -------------------------------------------------------------------------
    // HTML — 조각
    // -------------------------------------------------------------------------

    private static final String CHEVRON =
            "<svg class=\"chev\" viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M9 6l6 6-6 6\"/></svg>";

    private static String row(String label, String valueHtml) {
        return "<div class=\"row\"><span class=\"label\">" + label + "</span>" + valueHtml + "</div>";
    }

    /** 이름 옆 성별 기호 — 앱 SexIcon 과 같은 색 */
    private static String sexMark(String genderLabel) {
        return switch (genderLabel == null ? "" : genderLabel) {
            case "수컷" -> "<span class=\"sex male\" title=\"수컷\">♂</span>";
            case "암컷" -> "<span class=\"sex female\" title=\"암컷\">♀</span>";
            default -> "";
        };
    }

    /** 작은 원형 사진. 사진이 없으면 색 동그라미에 첫 글자, 그것도 없으면 로고 */
    private static String smallAvatar(String imageUrl, String colorKey, String name, int size) {
        String dim = "width:" + size + "px;height:" + size + "px";
        if (imageUrl != null) {
            return "<img class=\"mini\" style=\"" + dim + "\" src=\"" + escape(imageUrl) + "\" alt=\"\">";
        }
        if (colorKey == null) {
            return "<span class=\"mini logo\" style=\"" + dim + "\"><img src=\"/brand/icon-512.png\" alt=\"\"></span>";
        }
        return initialAvatar(colorKey, name, "mini", dim + ";font-size:" + Math.round(size * 0.45) + "px;");
    }

    /** 앱 ProfileColors 팔레트 (bg, ink) — 사진 없는 아바타 */
    private static String initialAvatar(String colorKey, String name, String cls, String extraStyle) {
        String[] c = switch (colorKey == null ? "" : colorKey) {
            case "sage"   -> new String[]{"#EDE7E0", "#5A4332"};
            case "sky"    -> new String[]{"#DDEAF3", "#1D5876"};
            case "lilac"  -> new String[]{"#E7E2F4", "#4A3785"};
            case "butter" -> new String[]{"#F6ECD3", "#765710"};
            case "coral"  -> new String[]{"#FAE1E7", "#8C2C4A"};
            default       -> new String[]{"#FAE8DC", "#8A4718"};   // peach (기본)
        };
        String initial = (name == null || name.isBlank()) ? "" : escape(name.substring(0, name.offsetByCodePoints(0, 1)));
        return "<span class=\"" + cls + " initial\" style=\"" + extraStyle + "background:" + c[0] + ";color:" + c[1] + "\">"
                + initial + "</span>";
    }

    private static String formatWeight(double g) {
        return (g == Math.rint(g) ? String.valueOf((long) g) : String.format("%.1f", g)) + "g";
    }

    /** 앱 AppBar 자리 — 왼쪽 워드마크, 가운데 제목 */
    private static String topBar(String title) {
        return "<header class=\"topbar\"><img class=\"wordmark\" src=\"/brand/logo.svg\" alt=\"TAILOG\">"
                + "<span>" + title + "</span></header>";
    }

    /** "오늘 / 어제 / N일 전 / yyyy.MM.dd" — 30일이 넘으면 상대 표현이 오히려 안 읽힌다 */
    private static String relativeDay(java.time.Instant at) {
        if (at == null) return "";
        java.time.ZoneId seoul = java.time.ZoneId.of("Asia/Seoul");
        java.time.LocalDate day = at.atZone(seoul).toLocalDate();
        long days = java.time.temporal.ChronoUnit.DAYS.between(day, java.time.LocalDate.now(seoul));
        if (days <= 0)  return "오늘";
        if (days == 1)  return "어제";
        if (days <= 30) return days + "일 전";
        return day.format(java.time.format.DateTimeFormatter.ofPattern("yyyy.MM.dd"));
    }

    private String emptyPage(String barTitle, String headline, String subline, String tagCd) {
        String body = """
                  %s
                  <main>
                    <div class="card empty">
                      <div class="avatar placeholder"><img src="/brand/icon-512.png" alt=""></div>
                      <h1>%s</h1>
                      <p class="species">%s</p>
                    </div>
                    %s
                  </main>
                """.formatted(topBar(barTitle), headline, subline,
                tagCd.isEmpty() ? "" : "<p class=\"code\">" + tagCd + "</p>");
        return page(headline, body, "테일로그");
    }

    /**
     * 공통 틀. <b>앱 이름표 화면(NfcPetProfileView)과 같은 모양</b>으로 맞췄다 (2026-11-23 사용자 요청 —
     * 웹과 앱이 따로 노는 느낌). 색·글꼴·둥글기·그림자는 앱 토큰(AppColors / AppRadius / AppShadows)
     * 값을 그대로 옮긴 것이다 — 앱 쪽 토큰을 바꾸면 여기도 같이 볼 것.
     * ⛔ 배경은 캔버스 한 색이다 (2026-12-07 사용자 요청) — 위쪽만 다른 색 띠를 다시 두지 말 것.
     */
    /**
     * 스토어 공개 여부 — 아직 둘 다 없어서 버튼에 '준비 중'을 붙인다 (2026-12-08).
     * Play 가 공개되면 {@code PLAY_OPEN} 을 켠다 (주소는 {@code bitpet.deeplink.play-store-url}).
     * App Store 는 iOS 출시 때 주소를 넣고 켠다.
     */
    private static final boolean PLAY_OPEN = false;
    private static final String APP_STORE_URL = null;

    /** 스토어 버튼 하나. 열려 있으면 링크, 아니면 흐린 칸 + '준비 중' */
    private static String storeButton(String label, String icon, String url) {
        return url != null
                ? "<a class=\"store\" href=\"" + escape(url) + "\">" + icon + "<span>" + label + "</span></a>"
                : "<span class=\"store soon\">" + icon + "<span>" + label + "<em>준비 중</em></span></span>";
    }

    private static final String ICON_PLAY =
            "<svg viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path d=\"M5 3.5v17l14-8.5z\" fill=\"currentColor\"/></svg>";
    private static final String ICON_APPLE =
            "<svg viewBox=\"0 0 24 24\" aria-hidden=\"true\"><path fill=\"currentColor\" d=\"M16.4 12.6c0-2.5 2-3.7 2.1-3.8-1.2-1.7-3-1.9-3.6-2-1.5-.2-3 .9-3.7.9-.8 0-2-.9-3.2-.9-1.7 0-3.2 1-4.1 2.5-1.7 3-.4 7.4 1.2 9.8.8 1.2 1.8 2.5 3 2.4 1.2 0 1.7-.8 3.1-.8 1.5 0 1.9.8 3.2.8 1.3 0 2.1-1.2 2.9-2.4.9-1.4 1.3-2.7 1.3-2.8 0 0-2.4-1-2.5-3.7zM14 5.2c.7-.8 1.1-1.9 1-3-1 0-2.1.6-2.8 1.4-.6.7-1.2 1.8-1 2.9 1.1.1 2.1-.5 2.8-1.3z\"/></svg>";

    private String page(String title, String body, String footerLead) {
        String stores = storeButton("Google Play", ICON_PLAY, PLAY_OPEN ? deeplinkProperties.playStoreUrl() : null)
                + storeButton("App Store", ICON_APPLE, APP_STORE_URL);
        return """
                <!doctype html>
                <html lang="ko">
                <head>
                  <meta charset="utf-8">
                  <meta name="viewport" content="width=device-width,initial-scale=1">
                  <meta name="robots" content="noindex">
                  <meta name="theme-color" content="#F4F6F5">
                  <link rel="icon" href="/brand/favicon.png">
                  <link rel="stylesheet" href="https://cdn.jsdelivr.net/gh/orioncactus/pretendard@v1.3.9/dist/web/static/pretendard.min.css">
                  <title>%s · 테일로그</title>
                  <style>
                    :root { color-scheme: light;
                            --brand50:#EDFBF4; --brand700:#0B7A4B;
                            --canvas:#F4F6F5; --line:#E6EBE7; --ink:#121A15; --ink2:#5B665F; --ink3:#909A94;
                            --male:#3E9BDE; --female:#D95F8B; }
                    * { box-sizing: border-box; }
                    html, body { margin:0; background:var(--canvas); }
                    body { color:var(--ink); min-height:100vh;
                           font-family:Pretendard,-apple-system,BlinkMacSystemFont,"Apple SD Gothic Neo",
                                       "Noto Sans KR","Segoe UI",Roboto,sans-serif;
                           -webkit-font-smoothing:antialiased; }
                    a { color:inherit; text-decoration:none; }
                    .topbar, main, footer { width:min(480px,100%%); margin:0 auto; }
                    .topbar { height:56px; display:flex; align-items:center; position:relative; padding:0 24px; }
                    .topbar .wordmark { height:18px; opacity:.55; }
                    .topbar span { position:absolute; left:50%%; transform:translateX(-50%%);
                                   font-size:17px; font-weight:700; }
                    main { padding:8px 24px 8px; }
                    .hero { display:flex; align-items:center; gap:24px; padding:8px 0 24px; }
                    .avatar { flex:none; width:88px; height:88px; border-radius:50%%; object-fit:cover;
                              background:#fff; display:block; }
                    .avatar.placeholder { display:flex; align-items:center; justify-content:center; overflow:hidden; }
                    .avatar.placeholder img { width:100%%; height:100%%; object-fit:cover; }
                    .initial { display:flex; align-items:center; justify-content:center; font-weight:700; }
                    .avatar.initial { font-size:36px; }
                    .hero-text { min-width:0; }
                    h1 { margin:0; font-size:24px; font-weight:800; letter-spacing:-.4px; line-height:1.3;
                         display:flex; align-items:center; gap:8px; }
                    .name { overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
                    .sex { font-size:18px; font-weight:700; }
                    .sex.male { color:var(--male); } .sex.female { color:var(--female); }
                    .species { margin:4px 0 0; font-size:14px; line-height:1.5; color:var(--ink2); }
                    .chips { margin-top:12px; display:flex; flex-wrap:wrap; gap:6px 8px; }
                    .chip { font-size:12px; font-weight:700; padding:5px 12px; border-radius:999px;
                            background:#fff; border:1px solid var(--line); color:var(--ink2); }
                    /* 흰 카드 — 앱 AppDecor.cardRaised */
                    .card { background:#fff; border:1px solid var(--line); border-radius:16px;
                            box-shadow:0 1px 2px rgba(15,21,18,.05), 0 2px 10px rgba(15,21,18,.04);
                            margin-bottom:12px; overflow:hidden; }
                    .row { display:flex; align-items:center; gap:12px; padding:14px 16px; font-size:13px; min-height:52px; }
                    .row + .row { border-top:1px solid var(--line); }
                    .row .label { flex:none; min-width:64px; color:var(--ink2); }
                    .row b { min-width:0; font-size:15px; font-weight:600; color:var(--ink);
                             overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
                    .row b i, .who i { font-style:normal; font-size:12px; font-weight:400; color:var(--ink3);
                                       margin-left:8px; }
                    .owner { display:flex; align-items:center; gap:8px; flex:1; }
                    .chev { flex:none; width:18px; height:18px; margin-left:auto; fill:none; stroke:var(--ink3);
                            stroke-width:2; stroke-linecap:round; stroke-linejoin:round; }
                    a.row:active { background:var(--canvas); }
                    .mini { flex:none; border-radius:50%%; object-fit:cover; display:block; background:var(--canvas); }
                    .mini.initial { display:flex; }
                    .mini.logo { overflow:hidden; } .mini.logo img { width:100%%; height:100%%; object-fit:cover; }
                    .parents { display:grid; grid-template-columns:1fr 1fr; gap:8px; margin-bottom:12px; }
                    .parents .card.parent { margin:0; display:flex; align-items:center; gap:10px;
                                            padding:12px; min-width:0; color:inherit; text-decoration:none; }
                    a.card.parent:active { background:var(--canvas); }
                    .card.parent.vacant .mini { opacity:.4; }
                    b.none { color:var(--ink3); font-weight:500; }
                    .who b { overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
                    .who { min-width:0; flex:1; display:flex; flex-direction:column; }
                    .who small { font-size:12px; color:var(--ink3); }
                    .who b { font-size:15px; }
                    .who i { margin:2px 0 0; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
                    .section { margin:24px 4px 8px; font-size:12px; font-weight:700; color:var(--ink3); }
                    .gallery { display:grid; grid-template-columns:repeat(3,1fr); gap:4px;
                               border-radius:16px; overflow:hidden; }
                    .shot { aspect-ratio:1; background:#fff; display:block; }
                    .shot img { width:100%%; height:100%%; object-fit:cover; display:block; }
                    .bio { padding:16px; font-size:15px; line-height:1.6; white-space:pre-wrap; word-break:break-word; }
                    .pets { display:grid; grid-template-columns:repeat(2,1fr); gap:12px; }
                    .pet { background:#fff; border:1px solid var(--line); border-radius:16px; overflow:hidden;
                           box-shadow:0 1px 2px rgba(15,21,18,.05), 0 2px 10px rgba(15,21,18,.04); }
                    .thumb { aspect-ratio:1; background:var(--canvas); }
                    .thumb img { width:100%%; height:100%%; object-fit:cover; display:block; }
                    .thumb img.blank { opacity:.5; }
                    .pet-text { padding:10px 12px 12px; display:flex; flex-direction:column; gap:2px; min-width:0; }
                    .pet-text b { font-size:15px; font-weight:700; display:flex; align-items:center; gap:4px;
                                  overflow:hidden; white-space:nowrap; }
                    .pet-text .nm { min-width:0; overflow:hidden; text-overflow:ellipsis; }
                    .pet-text .sex { font-size:14px; flex:none; }
                    .pet-text small { font-size:12px; color:var(--ink2); overflow:hidden; text-overflow:ellipsis;
                                      white-space:nowrap; }
                    .card.none { padding:24px 16px; text-align:center; font-size:14px; color:var(--ink3); }
                    .card.empty { padding:32px 24px; text-align:center; }
                    .card.empty .avatar { margin:0 auto 16px; background:var(--brand50); }
                    .card.empty h1 { justify-content:center; font-size:20px; font-weight:700; }
                    .note { margin:20px 4px 0; font-size:13px; color:var(--ink3); }
                    .code { margin:24px 0 0; text-align:center; font-family:ui-monospace,SFMono-Regular,Menlo,monospace;
                            font-size:11px; font-weight:700; letter-spacing:.14em; color:#B6C4BC; }
                    /* 설치 유도 — 브랜드 면 한 장 (2026-12-08 사용자 요청: 앱 보기 한 줄은 눈에 안 띈다) */
                    .cta { width:min(480px,100%%); margin:28px auto 0; padding:0 24px; }
                    .cta-box { background:var(--brand700); color:#fff; border-radius:20px; padding:20px; }
                    .cta-head { display:flex; align-items:center; gap:12px; }
                    .cta-head img { width:44px; height:44px; border-radius:12px; background:#fff; flex:none; }
                    .cta-head b { display:block; font-size:17px; font-weight:800; letter-spacing:-.3px; }
                    .cta-head p { margin:3px 0 0; font-size:13px; line-height:1.45; color:#CDEFDD; word-break:keep-all; }
                    .stores { display:grid; grid-template-columns:1fr 1fr; gap:8px; margin-top:16px; }
                    .store { display:flex; align-items:center; justify-content:center; gap:8px; height:48px;
                             border-radius:12px; background:#fff; color:var(--ink); font-size:14px; font-weight:700; }
                    .store svg { width:18px; height:18px; flex:none; }
                    .store > span { display:flex; flex-direction:column; line-height:1.15; }
                    .store em { font-style:normal; font-size:10px; font-weight:600; color:var(--ink3); }
                    .store.soon { background:rgba(255,255,255,.14); color:#fff; }
                    .store.soon em { color:#CDEFDD; word-break:keep-all; }
                    a.store:active { opacity:.85; }
                    footer { padding:16px 24px 32px; font-size:12px; color:var(--ink3); text-align:center; }
                  </style>
                </head>
                <body>
                %s
                  <section class="cta"><div class="cta-box">
                    <div class="cta-head"><img src="/brand/icon-512.png" alt="">
                      <div><b>테일로그 앱에서 확인하세요</b><p>몸무게, 급여, 가계도까지<br>쉽게 기록하고 오래 기억하세요.</p></div>
                    </div>
                    <div class="stores">%s</div>
                  </div></section>
                  <footer>%s</footer>
                </body>
                </html>
                """.formatted(title, body, stores, footerLead);
    }

    private static String escape(String raw) {
        if (raw == null) return "";
        return raw.replace("&", "&amp;")
                .replace("<", "&lt;")
                .replace(">", "&gt;")
                .replace("\"", "&quot;")
                .replace("'", "&#39;");
    }
}
