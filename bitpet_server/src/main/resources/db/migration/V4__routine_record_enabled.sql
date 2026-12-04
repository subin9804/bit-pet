-- 루틴 완료 시 기록을 남길지 (2026-12-04)
-- false 면 완료해도 routine_log_dtl(오늘 할 일 체크)만 남고 급여·청소·메모 기록은 만들지 않는다.
-- 물그릇 확인·조명 켜기처럼 챙기기만 하면 되는 일을 위한 것. 체중 루틴은 항상 true.
ALTER TABLE routine_mst ADD COLUMN record_enabled boolean NOT NULL DEFAULT true;

COMMENT ON COLUMN routine_mst.record_enabled IS
    '완료 시 기록(feeding/cleaning/memo/weight_dtl) 생성 여부. false 면 routine_log_dtl 만 남김. WEIGHT 는 항상 true';

ALTER TABLE routine_mst ADD CONSTRAINT ck_routine_mst_weight_records
    CHECK (routine_type <> 'WEIGHT' OR record_enabled);
