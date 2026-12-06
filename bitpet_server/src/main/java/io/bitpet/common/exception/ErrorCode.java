package io.bitpet.common.exception;

import lombok.Getter;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;

@Getter
@RequiredArgsConstructor
public enum ErrorCode {

    // --- Generic ---
    INTERNAL_ERROR(HttpStatus.INTERNAL_SERVER_ERROR, "Internal server error"),
    INVALID_INPUT(HttpStatus.BAD_REQUEST, "Invalid input"),
    UNAUTHORIZED(HttpStatus.UNAUTHORIZED, "Authentication required"),
    FORBIDDEN(HttpStatus.FORBIDDEN, "Access denied"),
    NOT_FOUND(HttpStatus.NOT_FOUND, "Resource not found"),
    CONFLICT(HttpStatus.CONFLICT, "Resource conflict"),

    // --- Auth ---
    AUTH_INVALID_CREDENTIALS(HttpStatus.UNAUTHORIZED, "Invalid email or password"),
    AUTH_LOGIN_LOCKED(HttpStatus.TOO_MANY_REQUESTS, "10분 후 다시 시도해주세요"),
    AUTH_EMAIL_ALREADY_EXISTS(HttpStatus.CONFLICT, "Email already registered"),
    AUTH_EMAIL_DOMAIN_NOT_ALLOWED(HttpStatus.BAD_REQUEST, "지원하지 않는 이메일이에요. 네이버·카카오·다음·지메일 등 자주 쓰는 메일로 가입해 주세요."),
    AUTH_NICKNAME_ALREADY_EXISTS(HttpStatus.CONFLICT, "이미 사용 중인 닉네임입니다"),
    AUTH_NICKNAME_INVALID(HttpStatus.BAD_REQUEST, "사용할 수 없는 닉네임입니다"),
    AUTH_AGREEMENT_REQUIRED(HttpStatus.BAD_REQUEST, "필수 약관에 동의해야 합니다"),
    AUTH_INVALID_TOKEN(HttpStatus.UNAUTHORIZED, "Invalid or expired token"),
    AUTH_REFRESH_TOKEN_NOT_FOUND(HttpStatus.UNAUTHORIZED, "Refresh token not found"),
    AUTH_USER_NOT_FOUND(HttpStatus.NOT_FOUND, "User not found"),
    AUTH_OAUTH_PROVIDER_NOT_SUPPORTED(HttpStatus.BAD_REQUEST, "Unsupported OAuth provider"),
    AUTH_OAUTH_USER_INFO_MISSING(HttpStatus.BAD_REQUEST, "OAuth provider returned insufficient user info"),

    // --- 보호자 / 자녀 계정 (V12) ---
    GUARDIAN_NOT_ELIGIBLE(HttpStatus.FORBIDDEN, "자녀 계정은 다른 자녀 계정을 만들 수 없습니다."),
    GUARDIAN_CHILD_AGE_INVALID(HttpStatus.BAD_REQUEST, "자녀 계정은 만 14세 미만만 만들 수 있습니다."),
    GUARDIAN_CHILD_LIMIT(HttpStatus.CONFLICT, "한 계정이 만들 수 있는 자녀 계정 수를 넘었습니다."),
    GUARDIAN_HAS_CHILDREN(HttpStatus.CONFLICT, "자녀 계정이 남아 있어 탈퇴할 수 없습니다. 자녀 계정을 먼저 삭제해 주세요."),
    CHILD_NOT_FOUND(HttpStatus.NOT_FOUND, "자녀 계정을 찾을 수 없습니다."),
    CHILD_BOARD_ONLY(HttpStatus.FORBIDDEN, "어린이 회원은 어린이 게시판에서만 글과 댓글을 남길 수 있습니다."),
    KIDS_BOARD_FORBIDDEN(HttpStatus.FORBIDDEN, "어린이 게시판입니다."),
    CHILD_COMMUNITY_DISABLED(HttpStatus.FORBIDDEN, "보호자가 커뮤니티를 허용하면 이용할 수 있어요."),
    COMMUNITY_SUSPENDED(HttpStatus.FORBIDDEN, "커뮤니티 이용이 정지된 계정입니다."),

    // --- 가입 이메일 인증 (2026-11-06) ---
    SIGNUP_CODE_NOT_FOUND(HttpStatus.BAD_REQUEST, "인증 코드가 없거나 만료되었어요. 코드를 다시 받아 주세요."),
    SIGNUP_CODE_INVALID(HttpStatus.BAD_REQUEST, "인증 코드가 올바르지 않아요."),
    SIGNUP_CODE_TOO_MANY_ATTEMPTS(HttpStatus.BAD_REQUEST, "인증 코드를 여러 번 틀렸어요. 코드를 다시 받아 주세요."),
    SIGNUP_CODE_COOLDOWN(HttpStatus.TOO_MANY_REQUESTS, "잠시 후 다시 요청해 주세요."),
    SIGNUP_EMAIL_NOT_VERIFIED(HttpStatus.BAD_REQUEST, "이메일 인증을 먼저 완료해 주세요."),

    // --- Password Reset ---
    PASSWORD_RESET_CODE_NOT_FOUND(HttpStatus.BAD_REQUEST, "인증 코드가 존재하지 않거나 만료되었습니다."),
    PASSWORD_RESET_CODE_INVALID(HttpStatus.BAD_REQUEST, "인증 코드가 올바르지 않습니다."),
    PASSWORD_RESET_CODE_TOO_MANY_ATTEMPTS(HttpStatus.BAD_REQUEST, "인증 코드를 여러 번 틀렸어요. 코드를 다시 받아 주세요."),
    PASSWORD_RESET_CODE_COOLDOWN(HttpStatus.TOO_MANY_REQUESTS, "잠시 후 다시 요청해 주세요."),
    PASSWORD_RESET_TOKEN_INVALID(HttpStatus.BAD_REQUEST, "재설정 토큰이 유효하지 않거나 만료되었습니다."),

    // --- Pet ---
    PET_NOT_FOUND(HttpStatus.NOT_FOUND, "Pet not found"),
    PET_SERIAL_GENERATION_FAILED(HttpStatus.INTERNAL_SERVER_ERROR, "Failed to generate a unique pet serial number"),
    PET_ACCESS_DENIED(HttpStatus.FORBIDDEN, "You do not own this pet"),
    PET_ORPHANED(HttpStatus.CONFLICT, "소유자가 없는 개체는 새로 연결할 수 없습니다."),
    PET_NAME_DUPLICATE(HttpStatus.CONFLICT, "같은 이름의 개체가 이미 있습니다."),
    PET_GROUP_NOT_FOUND(HttpStatus.NOT_FOUND, "그룹을 찾을 수 없습니다."),
    PET_GROUP_NAME_DUPLICATE(HttpStatus.CONFLICT, "같은 이름의 그룹이 이미 있습니다."),
    PET_GROUP_LIMIT_EXCEEDED(HttpStatus.CONFLICT, "그룹은 최대 30개까지 만들 수 있습니다."),
    PET_LIMIT_EXCEEDED(HttpStatus.CONFLICT, "개체는 최대 100마리까지 등록할 수 있습니다."),
    USER_PROFILE_HIDDEN(HttpStatus.FORBIDDEN, "프로필을 공개하지 않은 사용자입니다."),

    // --- Species ---
    SPECIES_NOT_FOUND(HttpStatus.NOT_FOUND, "Species not found"),

    // --- Morph ---
    MORPH_NOT_FOUND(HttpStatus.NOT_FOUND, "Morph not found"),
    MORPH_SPECIES_MISMATCH(HttpStatus.BAD_REQUEST, "Morph does not belong to the given species"),

    // --- Pet Relation ---
    PET_RELATION_NOT_FOUND(HttpStatus.NOT_FOUND, "Pet relation not found"),
    PET_RELATION_DUPLICATE(HttpStatus.CONFLICT, "Pet relation already exists"),
    PET_RELATION_SELF(HttpStatus.BAD_REQUEST, "자기 자신을 부모로 등록할 수 없습니다."),
    PET_RELATION_CYCLE(HttpStatus.CONFLICT, "이미 반대 방향으로 연결된 개체입니다."),

    // --- Mating ---
    MATING_NOT_FOUND(HttpStatus.NOT_FOUND, "Mating record not found"),
    MATING_OWNER_REQUIRED(HttpStatus.BAD_REQUEST, "At least one pet must be owned by you"),
    MATING_PET_NOT_FEMALE(HttpStatus.BAD_REQUEST, "petIdFemale must be a female pet"),
    MATING_PET_NOT_MALE(HttpStatus.BAD_REQUEST, "petIdMale must be a male pet"),

    // --- Laying ---
    LAYING_NOT_FOUND(HttpStatus.NOT_FOUND, "Laying record not found"),
    LAYING_PET_NOT_FEMALE(HttpStatus.BAD_REQUEST, "Laying pet must be female"),
    LAYING_FERTILE_EXCEEDS_TOTAL(HttpStatus.BAD_REQUEST, "Fertile egg count exceeds total egg count"),
    LAYING_MATING_MISMATCH(HttpStatus.BAD_REQUEST, "Mating female pet does not match laying pet"),
    HATCH_NOT_FOUND(HttpStatus.NOT_FOUND, "Hatch record not found"),
    HATCH_INVALID_STATUS_TRANSITION(HttpStatus.BAD_REQUEST, "Invalid hatch status transition"),
    HATCH_ALREADY_REGISTERED(HttpStatus.BAD_REQUEST, "Hatch is already registered as a pet"),
    LAYING_NOTE_NOT_FOUND(HttpStatus.NOT_FOUND, "Laying note not found"),

    // --- Memo ---
    MEMO_NOT_FOUND(HttpStatus.NOT_FOUND, "Memo not found"),
    MEMO_VET_EXT_REQUIRED(HttpStatus.BAD_REQUEST, "VET tag memo requires vetExt fields"),
    MEMO_TAG_INVALID(HttpStatus.BAD_REQUEST, "Invalid tag code"),

    // --- Calendar ---
    CALENDAR_MONTH_INVALID(HttpStatus.BAD_REQUEST, "yearMonth format must be YYYY-MM"),

    // --- Record ---
    WEIGHT_NOT_FOUND(HttpStatus.NOT_FOUND, "Weight record not found"),
    FEEDING_NOT_FOUND(HttpStatus.NOT_FOUND, "Feeding record not found"),
    FEEDING_FOOD_TYPE_REQUIRED(HttpStatus.BAD_REQUEST, "거식이 아닌 급여 기록에는 먹이 종류가 필요합니다."),
    CLEANING_NOT_FOUND(HttpStatus.NOT_FOUND, "Cleaning record not found"),
    HEALTH_LOG_NOT_FOUND(HttpStatus.NOT_FOUND, "Health log not found"),
    RECORD_ACCESS_DENIED(HttpStatus.FORBIDDEN, "You do not own this record"),

    // --- Routine ---
    ROUTINE_NOT_FOUND(HttpStatus.NOT_FOUND, "Routine not found"),
    ROUTINE_ACCESS_DENIED(HttpStatus.FORBIDDEN, "You do not own this routine"),
    ROUTINE_NO_PETS(HttpStatus.BAD_REQUEST, "No pets subscribed to this routine"),
    ROUTINE_LOG_NOT_FOUND(HttpStatus.NOT_FOUND, "Routine log not found"),
    ROUTINE_WEIGHT_REQUIRED(HttpStatus.BAD_REQUEST, "Weight value is required to complete a weight routine"),
    ROUTINE_POSTPONE_DATE_INVALID(HttpStatus.BAD_REQUEST, "Postpone date must be a future date"),
    ROUTINE_NOT_POSTPONED(HttpStatus.CONFLICT, "This routine has nothing to undo"),
    ROUTINE_POSTPONE_EXPIRED(HttpStatus.CONFLICT, "The postponed date has arrived and can no longer be undone"),

    // --- Notification ---
    NOTIFICATION_NOT_FOUND(HttpStatus.NOT_FOUND, "Notification not found"),

    // --- Photo ---
    PHOTO_NOT_FOUND(HttpStatus.NOT_FOUND, "Photo not found"),
    PHOTO_ENTITY_TYPE_INVALID(HttpStatus.BAD_REQUEST, "Invalid entityType"),
    /** 등록하려는 키가 이 대상에 서버가 발급한 업로드 키가 아니다 (storage.UploadKeys.isIssued) */
    PHOTO_KEY_INVALID(HttpStatus.BAD_REQUEST, "업로드 정보가 올바르지 않아요. 사진을 다시 올려 주세요."),

    // --- Pet Share / Transfer ---
    SHARE_CODE_INVALID(HttpStatus.BAD_REQUEST, "존재하지 않는 공유 코드입니다."),
    SHARE_SELF(HttpStatus.BAD_REQUEST, "자기 자신에게는 공유·입분양할 수 없습니다."),
    SHARE_ALREADY_KEEPER(HttpStatus.CONFLICT, "이미 이 개체의 사육자입니다."),
    SHARE_INVITATION_NOT_FOUND(HttpStatus.NOT_FOUND, "공유 요청을 찾을 수 없습니다."),
    SHARE_INVITATION_ALREADY_PENDING(HttpStatus.CONFLICT, "이미 대기 중인 공유 요청이 있습니다."),
    SHARE_INVITATION_NOT_PENDING(HttpStatus.BAD_REQUEST, "이미 처리된 공유 요청입니다."),
    SHARE_INVITATION_EXPIRED(HttpStatus.GONE, "만료된 공유 요청입니다."),
    SHARE_INVITATION_FORBIDDEN(HttpStatus.FORBIDDEN, "이 공유 요청에 대한 권한이 없습니다."),
    SHARE_BULK_NO_VALID_PET(HttpStatus.CONFLICT, "초대할 수 있는 개체가 없습니다. (이미 공유했거나 대기 중)"),
    SHARE_PET_DECEASED(HttpStatus.CONFLICT, "이별한 개체는 공유·분양할 수 없습니다."),
    SHARE_AUTO_NOT_PARTNER(HttpStatus.CONFLICT, "내 개체를 함께 키우는 사람에게만 자동 공유를 켤 수 있습니다."),

    // --- NFC Tag ---
    TAG_NOT_FOUND(HttpStatus.NOT_FOUND, "유효하지 않은 태그입니다."),
    TAG_ALREADY_LINKED(HttpStatus.CONFLICT, "이미 다른 개체에 등록된 태그입니다."),
    // 내 태그가 내 다른 개체에 붙어 있는 경우. TAG_ALREADY_LINKED(남의 태그, 되돌릴 수 없음)와
    // 달리 사용자가 확인만 하면 옮길 수 있다 — 앱이 확인 다이얼로그를 띄우고 rebind=true 로 재요청한다
    TAG_REBIND_CONFIRM_REQUIRED(HttpStatus.CONFLICT, "이 태그는 다른 개체에 연결되어 있습니다."),
    TAG_ACCESS_DENIED(HttpStatus.FORBIDDEN, "이 태그에 대한 권한이 없습니다."),
    TAG_REVOKED(HttpStatus.GONE, "사용이 중지된 태그입니다."),

    // --- Community ---
    POST_NOT_FOUND(HttpStatus.NOT_FOUND, "Post not found"),
    POST_ACCESS_DENIED(HttpStatus.FORBIDDEN, "You do not own this post"),
    COMMENT_NOT_FOUND(HttpStatus.NOT_FOUND, "Comment not found"),
    COMMENT_ACCESS_DENIED(HttpStatus.FORBIDDEN, "You do not own this comment"),
    POST_PHOTO_LIMIT_EXCEEDED(HttpStatus.BAD_REQUEST, "Post can have at most 5 photos"),
    CATEGORY_NOT_FOUND(HttpStatus.NOT_FOUND, "Category not found"),

    // --- Report / Block ---
    REPORT_SELF(HttpStatus.BAD_REQUEST, "자신의 글은 신고할 수 없습니다."),
    REPORT_DUPLICATE(HttpStatus.CONFLICT, "이미 신고한 내용입니다."),
    REPORT_NOT_FOUND(HttpStatus.NOT_FOUND, "신고를 찾을 수 없습니다."),
    REPORT_ALREADY_HANDLED(HttpStatus.CONFLICT, "이미 처리된 신고입니다."),
    SUSPENSION_NOT_FOUND(HttpStatus.NOT_FOUND, "정지 기록을 찾을 수 없습니다."),
    BROADCAST_QUIET_HOURS(HttpStatus.BAD_REQUEST, "광고성 푸시는 밤 9시부터 아침 8시 사이에 보낼 수 없어요."),
    BLOCK_SELF(HttpStatus.BAD_REQUEST, "자기 자신은 차단할 수 없습니다."),
    BLOCK_NOT_FOUND(HttpStatus.NOT_FOUND, "차단하지 않은 사용자입니다."),
    // 차단 관계는 양방향으로 가린다 — '차단당한 쪽'에게 이유를 알리지 않기 위해 메시지를 뭉뚱그린다
    POST_BLOCKED(HttpStatus.FORBIDDEN, "볼 수 없는 게시글입니다."),
    USER_HIDDEN(HttpStatus.FORBIDDEN, "볼 수 없는 사용자입니다."),

    // --- Inquiry ---
    INQUIRY_TOO_MANY(HttpStatus.TOO_MANY_REQUESTS, "오늘은 더 보낼 수 없어요. 내일 다시 보내 주세요."),
    ;

    private final HttpStatus status;
    private final String defaultMessage;
}
