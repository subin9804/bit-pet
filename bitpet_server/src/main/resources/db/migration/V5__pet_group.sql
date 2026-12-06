-- 개체 그룹 (2026-12-06)
-- 사용자가 이름을 붙여 개체를 묶는다 (랙·용도·라인 등 쓰는 사람 마음). 안 쓰면 아무것도 안 생긴다.
-- 그룹은 **사람마다** 따로다 — 공유받은 개체도 내 그룹에 넣을 수 있고 소유자 목록엔 영향이 없다.
-- 그래서 개체에 붙이는 자리는 pet_mst 가 아니라 사람-개체 연결(pet_keeper_rls)이다. 1개체 1그룹.
CREATE TABLE pet_group_mst (
    id         bigserial PRIMARY KEY,
    user_id    bigint NOT NULL REFERENCES user_mst (id) ON DELETE CASCADE,
    name       varchar(20) NOT NULL,
    sort_order integer NOT NULL DEFAULT 0,
    created_at timestamp with time zone NOT NULL DEFAULT now(),
    updated_at timestamp with time zone NOT NULL DEFAULT now(),
    CONSTRAINT uq_pet_group_user_name UNIQUE (user_id, name)
);

COMMENT ON TABLE pet_group_mst IS '개체 그룹 — 사용자 지정 이름. 사람마다 따로';

ALTER TABLE pet_keeper_rls
    ADD COLUMN group_id bigint REFERENCES pet_group_mst (id) ON DELETE SET NULL;

CREATE INDEX idx_pet_keeper_group ON pet_keeper_rls (group_id) WHERE group_id IS NOT NULL;

COMMENT ON COLUMN pet_keeper_rls.group_id IS '이 사람이 이 개체를 넣은 그룹. NULL = 그룹 없음. 그룹을 지우면 NULL 로 돌아간다';
