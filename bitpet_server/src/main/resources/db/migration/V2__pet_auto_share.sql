-- 새 개체 자동 공유 (2026-12-03)
-- 소유자가 '새 개체도 자동으로 공유'를 켜 둔 상대. 켜져 있으면 소유자가 새 개체를 갖게 될 때
-- (등록·알 부화 등록·분양 받기) 상대가 그 개체의 KEEPER 로 바로 붙는다.
-- 이미 함께 키우는(내 개체를 하나 이상 공유받은) 사람에게만 켤 수 있다 — 서버가 확인한다.
CREATE TABLE pet_auto_share_rls (
    owner_user_id  bigint NOT NULL REFERENCES user_mst (id) ON DELETE CASCADE,
    target_user_id bigint NOT NULL REFERENCES user_mst (id) ON DELETE CASCADE,
    created_at     timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT pk_pet_auto_share_rls PRIMARY KEY (owner_user_id, target_user_id),
    CONSTRAINT ck_pet_auto_share_rls_not_self CHECK (owner_user_id <> target_user_id)
);

CREATE INDEX idx_pet_auto_share_rls_target ON pet_auto_share_rls (target_user_id);

COMMENT ON TABLE pet_auto_share_rls IS '새 개체 자동 공유 — owner 가 새 개체를 가지면 target 을 KEEPER 로 붙인다';
