-- 사육자 자기소개 (2026-12-07)
-- 마이페이지에서 적고, 공개 프로필(앱의 사용자 프로필 · 웹 tailog.me/u/{id})에 보인다.
-- 비워 두면 아무것도 안 뜬다. 길이는 프로필 한 단락 분량으로 묶는다.
ALTER TABLE user_mst ADD COLUMN bio varchar(150);

COMMENT ON COLUMN user_mst.bio IS '자기소개 — 공개 프로필에 노출. NULL 이면 없음';
