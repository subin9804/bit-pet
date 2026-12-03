-- 루틴 알림 울림 방식 (2026-12-03)
-- 루틴 알림을 알람처럼 '끌 때까지' 울릴지. 마이페이지 > 알림 설정에서 고른다.
--   SOUND   알람 소리 + 진동, 끌 때까지 반복 (무음·진동 모드여도 알람 음량으로 울린다)
--   VIBRATE 진동만, 끌 때까지 반복
--   SILENT  소리·진동 없이 화면에만 (기본값 — 사용자 결정)
-- 행이 없는 유저는 SILENT 와 같다 (user_notification_pref 는 처음 바꿀 때 생긴다).
ALTER TABLE user_notification_pref
    ADD COLUMN routine_alert_mode varchar(10) DEFAULT 'SILENT' NOT NULL,
    ADD CONSTRAINT ck_user_notification_pref_alert_mode
        CHECK (routine_alert_mode IN ('SOUND', 'VIBRATE', 'SILENT'));

-- 이 기기의 앱이 루틴 알림을 직접 그릴 수 있는지 (울림 방식을 지원하는 버전인지).
-- 이 버전부터 앱이 토큰을 등록할 때 true 로 보낸다. false 인 기기(구버전 앱·iOS)에는
-- 예전처럼 일반 푸시를 보낸다 — 직접 그리는 푸시(data-only)를 구버전 앱에 보내면 아무것도 안 뜬다.
ALTER TABLE device_token_rls
    ADD COLUMN alert_capable boolean DEFAULT false NOT NULL;


-- 개체 소유권 이전 이력 (2026-12-03, append-only)
-- 지금까지는 분양 초대 행(pet_share_invitation)이 사실상 이력이었는데, 개체를 영구 삭제하거나
-- 회원이 탈퇴하면 같이 지워지고, 초대함용 데이터라 정리 대상이 될 수도 있다.
-- NFC 이름표의 nfc_tag_bind_hst 처럼 따로 쌓는다. 분양 분쟁 판단 근거 + 나중의 '분양 이력' 화면용.
--
-- FK 를 두지 않는다 — 개체·회원이 사라져도 이력은 남아야 한다 (nfc_tag_bind_hst 와 같은 이유).
CREATE TABLE pet_owner_transfer_hst (
    id bigserial PRIMARY KEY,
    pet_id bigint NOT NULL,
    from_user_id bigint,
    to_user_id bigint NOT NULL,
    reason varchar(20) NOT NULL,
    invitation_id bigint,
    transferred_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_pet_owner_transfer_hst_reason CHECK (reason IN ('TRANSFER', 'WITHDRAWAL'))
);

COMMENT ON TABLE pet_owner_transfer_hst IS '개체 소유권 이전 이력 (append-only). 분양 분쟁 판정 근거';
COMMENT ON COLUMN pet_owner_transfer_hst.from_user_id IS '이전 소유자. 기록이 없던 시절이면 NULL';
COMMENT ON COLUMN pet_owner_transfer_hst.reason IS 'TRANSFER 분양 수락 / WITHDRAWAL 소유자 탈퇴로 공동 사육자에게 승계';
COMMENT ON COLUMN pet_owner_transfer_hst.invitation_id IS '근거가 된 분양 초대 (TRANSFER 만). 초대 행이 지워져도 번호는 남긴다';

CREATE INDEX idx_pet_owner_transfer_hst_pet ON pet_owner_transfer_hst (pet_id, id);

-- 이미 수락된 분양으로 지난 이력을 채운다
INSERT INTO pet_owner_transfer_hst (pet_id, from_user_id, to_user_id, reason, invitation_id, transferred_at)
SELECT pet_id, inviter_user_id, invitee_user_id, 'TRANSFER', id, COALESCE(responded_at, created_at)
FROM pet_share_invitation
WHERE invite_type = 'TRANSFER' AND status = 'ACCEPTED'
ORDER BY COALESCE(responded_at, created_at), id;
