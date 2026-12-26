# tailog(테일로그) 프로젝트 가이드

반려 파충류 사육자를 위한 개체 관리 + 커뮤니티 크로스플랫폼 앱.
모노레포: `bitpet_server` (Java 백엔드) + `bitpet_app` (Flutter 프론트엔드)

---

## 🏷️ 네이밍 규칙 (2026-08-02 개명)

`bit-pet` → **`tailog`** (한글 **테일로그**). tail + log. 도메인 `tailog.me` 보유.

**사용자 눈에 닿는 곳은 무조건 `tailog` / `테일로그`.** 새 UI 문자열·메일·랜딩·스토어 문구를
작성할 때 `bit-pet`, `비트펫`을 절대 쓰지 말 것.

내부 식별자는 **의도적으로 옛 이름을 유지**한다 (바꿀 실익이 없고 깨질 곳만 늘어남).
아래 값들을 발견해도 "고쳐야 할 잔재"가 아니므로 건드리지 말 것:

| 유지 (사용자 비노출) | 값 |
|---|---|
| 서버 Java 패키지 | `io.bitpet.**`, `BitPetApplication` |
| 디렉토리·Flutter 패키지명 | `bitpet_app/`, `bitpet_server/`, pubspec `name: bitpet_app` |
| DB명·계정 | `bitpet` |
| 환경변수 접두사 | `BITPET_*` (~25개) |
| 알림 채널 ID | `bitpet_default_channel` (3곳 일치 필요) |
| 로컬 캐시 파일 | `bitpet.sqlite` |
| GitHub 레포 | `github.com/subin9804/bit-pet` |

| 변경됨 (사용자 노출) | 값 |
|---|---|
| Android applicationId / iOS 번들 ID | **`me.tailog.app`** (양 플랫폼 동일. Play 업로드 후 영구 고정) |
| 앱 표시 이름 | `tailog` (AndroidManifest label, iOS CFBundleDisplayName/Name) |
| 딥링크·NFC 도메인 | **`tailog.me`** (구 `bitpet.kr`) |
| 메일 발신 | `noreply@tailog.me`, 제목 `[tailog]` |
| JWT issuer | `tailog` / 테스트 `tailog-test` (검증 시 issuer를 대조하지 않아 무해한 변경) |
| Firebase 프로젝트 ID | **`tailog-bba42`** (구 `bit-pet` 폐기. `tailog` 선점으로 접미사 자동 부여) |

---

## 레포지토리 & 문서

- **GitHub**: https://github.com/subin9804/bit-pet
- **기획서 v5**: https://www.notion.so/36cdadff16ba81c1b77dc015a57875a2
- **ERD v3**: (Notion — ERD v3)
- **API 정의서 v2**: (Notion — API 정의서 v2)
- **Notion 진행상황 홈**: https://www.notion.so/Bit-pet-358dadff16ba805aaa90f9f4764c26bf
- **Swagger (로컬)**: http://localhost:8080/swagger-ui.html — 운영(prod 프로필)에선 꺼져 있다 (2026-11-24)

---

## 기술 스택

### 백엔드 (bitpet_server)
| 항목 | 내용 |
|------|------|
| 언어 | Java 21 |
| 프레임워크 | Spring Boot 3.5.x |
| 빌드 | Gradle Kotlin DSL |
| ORM | JPA / Hibernate 6 |
| DB | PostgreSQL 16 (Docker) |
| 캐시 | Redis 7 (Docker) |
| 마이그레이션 | Flyway (validate 모드) |
| 인증 | JWT (Access 30m / Refresh 14d, Redis) + OAuth2 |
| 이미지 | AWS S3 서울 (로컬 개발: LocalStack) |
| 패키지 루트 | `io.bitpet` |

### 프론트엔드 (bitpet_app)
| 항목 | 내용 |
|------|------|
| 언어 | Dart / Flutter |
| 상태관리 | flutter_riverpod |
| 라우팅 | go_router |
| HTTP | dio |
| 로컬 DB | drift (sqflite 래퍼) |
| 인증 저장 | flutter_secure_storage |
| 베이스 URL | `http://localhost:8080/api/v1` (로컬) |

---

## 로컬 실행

```bash
# 백엔드
cd bitpet_server
docker compose up -d        # PostgreSQL + Redis + LocalStack
./gradlew bootRun --args='--spring.profiles.active=local'

# Flutter
cd bitpet_app
flutter pub get
adb reverse tcp:8080 tcp:8080   # 실기기 연결 시 (10.0.2.2는 Windows 방화벽에 막히는 경우 있음)
flutter run
```

### 앱 빌드 — 서버 주소 주입

`kBaseUrl`(`lib/core/api/api_client.dart`)은 `String.fromEnvironment('API_BASE_URL')`이고,
값을 안 주면 `http://localhost:8080/api/v1`로 떨어진다.

```bash
flutter run                       # 기본값(localhost) — 개발
flutter run --release             # 릴리즈 모드도 localhost + adb reverse 로 실기기 검증 가능
flutter build appbundle --dart-define=API_BASE_URL=https://tailog.me/api/v1   # Play 업로드
flutter build apk      --dart-define=API_BASE_URL=https://tailog.me/api/v1   # 사이드로딩
```

⚠️ **배포 빌드에 `--dart-define`을 빠뜨리면** 앱이 폰 자기 자신을 찾다가 모든 요청이 실패한다.
증상이 "네트워크 에러"라 원인이 안 보인다.

ℹ️ `kReleaseMode`로 분기하지 않는 건 의도적이다 — 그러면 실기기 릴리즈 빌드 테스트가 막힌다.
주소는 빌드 **환경**의 문제이지 빌드 **모드**의 문제가 아니다.

### 릴리즈 서명 (2026-08-11)

- 서명 정보는 **`android/key.properties`** (gitignore). 템플릿은 `android/key.properties.example`.
- 키스토어(`.jks`)는 **레포 밖**에 둔다. 잃어버리면 앱 업데이트를 영구히 못 올린다.
- `key.properties` 가 없으면 `build.gradle.kts` 가 **디버그 키로 폴백**한다 — 키스토어 없는
  환경에서도 `flutter run --release` 실기기 검증이 되게 하기 위한 것. 대신 빌드 로그에
  경고를 찍는다. 디버그 키로 서명된 AAB 는 Play 가 거부한다.

### 안드로이드 네트워크 설정 (2026-08-11)

- `INTERNET` 권한은 **`src/main/AndroidManifest.xml`** 에 있다. Flutter 템플릿은 이걸
  `debug`/`profile` 매니페스트에만 넣어주기 때문에, 옮기지 않으면 **릴리즈 빌드만 통신이
  전부 막힌다** — 개발 중에는 절대 안 드러나는 종류의 사고다. 지우지 말 것.
- `res/xml/network_security_config.xml` 은 평문(http)을 **`localhost` / `10.0.2.2` 에만**
  허용한다. Android 9+ 는 평문이 기본 차단이라, 이게 없으면 `flutter run --release` +
  `adb reverse` 로 실기기 검증을 할 수 없다. 나머지는 전부 https 강제 그대로다
  (`usesCleartextTraffic="true"` 로 전체를 열지 않는 이유).

ℹ️ Play는 AAB를 받아 **자기 앱 서명 키로 재서명**한다. 그래서 최종 앱의 지문이 업로드 키
지문과 다르고, `assetlinks.json`에는 **둘 다** 넣어야 한다 (NFC 딥링크 항목 참고).

---

## 패키지 구조

### 백엔드 (`io.bitpet`)
```
auth/         인증·OAuth2 (JWT, 회원가입·로그인·탈퇴)
pet/          개체 CRUD, 가계도
              ※ mating은 record/mating 으로 이전 (v5)
record/
  domain/     WeightDtl, FeedingDtl, CleaningDtl (레거시 공유 도메인)
  memo/       MemoDtl, MemoTagCd, MemoVetExtDtl + CRUD API
  mating/     MatingDtl + CRUD API (구 mating_rls → mating_dtl)
  laying/     LayingDtl, LayingHatchDtl + CRUD API
  calendar/   월별 기록 집계 (JdbcTemplate UNION)
  timeline/   통합 타임라인 (JdbcTemplate, 카테고리 필터)
  controller/ RecordController (weight/feeding/cleaning)
              HealthLogController (410 Gone — /api/v1/pets/{petId}/memos 로 이전)
routine/      루틴 도메인 (user 소유, routine_pet_rls, routine_log_dtl)
notification/ 알림 로그 + NotificationType enum
scheduler/    RoutineScheduler (@Scheduled 루틴 알람)
nfc/          NFC 태그 이름표 (nfc_tag_mst + nfc_tag_bind_hst, 스캔·바인딩·해제, assetlinks.json, /t/{tagCd} 랜딩)
community/    게시글·댓글·좋아요
photo/        폴리모픽 사진 (photo_dtl: PET/MEMO/MATING/LAYING)
              PhotoController (/api/v1/photos/**)
              PetPhotoController (구 /api/v1/pets/{petId}/photos/** 하위 호환)
storage/      S3Service (presignPut/presignGet/delete)
sync/         오프라인 동기화 API (resources: pet/weight/feeding/cleaning/memo/mating/laying/laying_hatch)
common/       공통 (exception, entity, config, api 응답 포맷)
              entitlement/ 유료 티어 권한 판정 자리 — 현재 StubEntitlementService 가 항상 true.
                           ⚠️ 아직 **어떤 기능에도 적용되어 있지 않다**. 결제 연동 시 구현체만 교체
```

### 프론트엔드 (`lib/`)
```
core/
  api/          DioProvider, ApiResponse, AuthInterceptor
  auth/         TokenStorage
  db/           AppDatabase (Drift) + tables/
  nfc/          NfcPetScanSheet (개체 선택 자리의 '태그로 찾기'), NfcReader(NDEF 읽기+리더모드 선점), tag_url 파서
  router/       AppRouter (go_router)
  theme/        AppColors, AppTextStyles, AppTheme
  widgets/      공통 위젯 (EmptyState, SkeletonLoader, Toast, ConfirmModal)

features/
  auth/         로그인·회원가입
  pet/          개체 CRUD, 개체 상세
  record/       기록 화면 (weight/feeding/cleaning/memo/mating/laying)
  routine/      루틴 관리 (SCR-08A, SCR-08, SCR-12)
  notification/ 알림 목록
  nfc/          NFC 태그 (TagResolverScreen, 연결 모달, 이름표 관리)
  community/    커뮤니티 피드·게시글 상세
  home/         대시보드 (FAB → FabRecordSheet)
  my/           마이페이지
```

---

## Flyway 마이그레이션 현황

**2026-11-26 3차 스쿼시 (출시 직전 마지막) — 2차 베이스라인 + 구 V2~V5 가 `V1__baseline_schema.sql` 하나로 합쳐졌다.**
구 V2~V5 는 파일 끝에 원문 그대로 이어 붙였고, 빈 DB 두 개(구 V1~V5 순차 / 새 V1)의 덤프 diff 0 으로 검증했다.
운영 DB 는 이와 함께 백업 후 초기화했다 — NFC 이름표 코드(`nfc_tag_mst`)만 연결을 비운 채 복원.

(2차: 2026-11-09, 구 V1~V23 → V1)
(1차: 2026-08-19, 구 V1~V55 → V1)

베이스라인은 구 V23까지 적용한 DB를 `pg_dump` 로 뽑은 것이라 순차 적용 결과와 동일하다.
빈 DB에 새 V1만 적용해 다시 덤프한 뒤 diff 로 검증 — 스키마·시드·시퀀스 차이 0.
(일부 CHECK 가 `col IN (...)` 표기인 건 PostgreSQL 재정규화로 덤프가 어긋나지 않게 원래 표기로 되돌린 것)

- **운영 DB는 이 스쿼시와 함께 백업 후 초기화했다** (출시 전, 실사용자 데이터 없음). 이후 운영 DB는
  새 V1 이력만 갖는다. 다음 스쿼시가 필요하면 그때는 운영 데이터가 있으므로 아래 repair 방식으로 한다.
- ⛔ **push 된 마이그레이션 파일은 절대 수정 금지** (`V1__baseline_schema.sql` 포함). 고치면 체크섬이
  바뀌어 이미 적용된 모든 DB가 `validate` 단계에서 기동을 거부한다.
- ✅ **push 전이고 로컬에서만 돌린 파일은 고쳐도 된다.** 체크섬 검사는 DB마다 따로라, 운영은 아직 그
  파일을 본 적이 없다. 로컬 DB만 아래처럼 초기화하면 된다.
- 🔄 **로컬 DB 초기화** (구 이력이 남은 로컬 DB는 새 V1 체크섬 불일치로 기동 실패한다. 로컬 데이터 전부 삭제):
  `docker exec bitpet-postgres psql -U bitpet -d bitpet -c "DROP SCHEMA public CASCADE; CREATE SCHEMA public;"`
  → 서버 재기동하면 Flyway 가 V1 + R__ 시드를 새로 깐다. Redis 의 옛 토큰·캐시도 지우려면
  `docker exec bitpet-redis redis-cli FLUSHALL`.
- ℹ️ **운영 데이터가 생긴 뒤의 스쿼시**도 가능하다. 절차만 늘어난다:
  ① 파일 합치기 → ② 운영 DB에 `flyway repair` 1회(히스토리 행 체크섬을 새 파일 기준으로 재정렬)
  → ③ `spring.flyway.ignore-migration-patterns: "*:missing"` (히스토리엔 있고 파일은 없는 버전 허용).
  ⚠️ `repair` 는 **운영 히스토리 테이블을 수정**한다 → 실행 전 Lightsail 스냅샷 필수, 배포와 겹치지 않게.
  검증은 같은 방식 — 빈 DB에 새 베이스라인만 적용해 덤프 뜨고 순차 적용 결과와 diff.
- **3차 스쿼시로 V1 에 합쳐진 것** (기록용): 구 V2(`user_mst.community_enabled` — 보호자의 자녀 커뮤니티 허용 스위치, 기본 false), V3(`inquiry_dtl` — 개발자에게 문의하기. 답장 없는 일방향 건의함, 운영자는 `/admin/inquiries` 에서 본다 · 메일 알림 없음 · 24시간 10건 · 탈퇴 시 `AuthService.withdraw` 가 삭제). V4(`home_banner_mst` — 서버가 관리하는 홈 배너), V5(`user_suspension_dtl` 커뮤니티 정지 · `push_broadcast_dtl` 전체 푸시 이력).
- **스쿼시 이후 새 버전**: V2(개체 자동 공유) · V3(루틴 알림 방식 + `pet_owner_transfer_hst`) · V4(`routine_mst.record_enabled`) · V5(`pet_group_mst` + `pet_keeper_rls.group_id` — 개체 그룹). **다음은 V6.**
- 코드성 시드(`memo_tag_cd`, `post_category_cd`, `serial_pool_stat_mst`)는 베이스라인 하단에 들어 있다.
  종·모프 마스터는 그대로 `R__01`/`R__02` 담당.
- ⚠️ **`R__02` 는 파일에 없는 공식 모프를 매 실행마다 지운다** (개체가 물고 있으면 FK RESTRICT 라
  지우지 않고 **사용자 정의 모프로 전환** — `created_by` = 그 개체의 OWNER).
  공식 모프를 DB 에 직접 INSERT 하지 말고 반드시 `R__02` 에 추가할 것. 사용자 정의 모프는 대상 아님.
- **안 쓰는 사용자 정의 모프는 매일 03:20 지워진다** (`MorphCleanupScheduler`, 2026-10-30 사용자 결정).
  조건: `is_user_defined` + `updated_at` 이 하루 지남 + `pet_morph_rls` 참조 0. 하루 유예는 앱이 모프를
  **먼저 만들고 개체 저장 때 붙이기** 때문 — 유예가 없으면 저장 직전 모프가 지워진다. 전환된 공식 모프도 같이 정리된다
- **개체 목록은 개체 수와 무관하게 쿼리 수가 고정이다** — 최신 체중은 `WeightDtlRepository.findLatestByPetIds`
  (DISTINCT ON 한 번), 대표사진은 `findAllById` 한 번. ⛔ `listByOwner` 안에서 개체마다 조회하지 말 것
- 새 subcategory 를 추가하면 앱 `species_bottom_sheet.dart` 의 라벨·순서 목록에도 넣어야 레일에 뜬다.
- 어떤 컬럼이 왜 생겼는지 추적할 땐 git 이력을 본다:
  `git log --diff-filter=D --name-only -- 'bitpet_server/src/main/resources/db/migration/V*'`

<details>
<summary>구 V2~V23 이력 (2차 스쿼시로 V1 에 합쳐짐, 기록용)</summary>

- V2(자유), V3(`user_agreement_dtl` — 약관·마케팅 동의 원장),
  V4(`user_notification_pref` — 알림 종류별 수신 설정 + `notification_log_dtl` 상태에 `SKIPPED` 추가),
  V5(`post_category_cd` 에 NOTICE 공지사항 카테고리 시드),
  V6(`notification_log_dtl.sent_at` 인덱스 — 보존기간 정리 배치용),
  V7(`morph_cd.is_user_defined` + `created_by` — 사용자 정의 모프),
  V8(`species_cd.category` CHECK 에 포유류 `M` 추가 — subcategory `SMALL_MAMMAL`),
  V9(`routine_mst.postponed_at` / `postponed_from` — 루틴 미루기 이력),
  V10(`user_mst.profile_color` — 프로필 아바타 색 팔레트 키. 사진이 있으면 테두리 색으로 쓰인다),
  V11(`user_block_rls`·`post_report_dtl` 신설 + `post_mst`/`post_comment_dtl` 에 `blinded_at`/`blinded_by`),
  V12(`user_mst.birth_date`·`guardian_user_id` + `user_agreement_dtl` CHECK 확장(GUARDIAN/GUARDIAN_CONSENT)
  + `post_category_cd` 에 KIDS 어린이 게시판 시드),
  V13(`photo_dtl.thumb_s3_key` — 앱이 업로드 시점에 만들어 같이 올리는 썸네일 키. NULL 허용 =
  기존 사진 백필 안 함, 앱이 `thumbnailUrl ?? url` 로 폴백).
  V14(먹이 없이 완료한 급여 루틴의 `feeding_dtl` 백필 — `food_type=''`),
  V15(메모 없이 완료한 CUSTOM 루틴의 `memo_dtl` 백필 — `content=''`),
  V16(`laying_hatch_dtl.egg_index` 추가·클러치별 1부터 백필 + `laying_note_dtl` 신설 —
  클러치 **단위** 날짜별 관찰 메모. 알 단위 메모가 아니다),
  V17(`pet_mst.keeping_report_yn`·`cites_report_yn` — 야생생물법 신고 **여부만**),
  V18(삭제된 개체를 가리키는 `laying_hatch_dtl.hatched_pet_id` 를 NULL 로 정리 — 개체 삭제가
  소프트 삭제라 FK `ON DELETE SET NULL` 이 돌지 않아 남은 유령 링크. `status` 는 건드리지 않는다).
  V19(`routine_mst.cycle_mode`·`cycle_days_of_week`·`cycle_days_of_month` — 루틴 반복 방식.
  요일·날짜 지정이 `cycle_days` 하나로 뭉개지던 버그 수정, 기존 행은 전부 INTERVAL).
  V20(`pet_keeper_rls.sort_order` — 사람별 개체 순서), V21(탈퇴 계정 개인정보 정리),
  V22(`user_oauth_rls` provider CHECK 에 `APPLE` 추가),
  V23(`user_mst.guardian_released_at` — 만 14세 보호자 연결 해제 시각. `guardian_user_id` 는 남긴다).

</details>

<details>
<summary>구 V1~V55 이력 (파일은 삭제됨, 기록용)</summary>

| 버전 | 내용 |
|------|------|
| V1 | user_mst, user_oauth_rls |
| V2 | pet 임시 테이블 |
| V3 | pet_mst, species_cd, post_category_cd |
| V4 | weight/feeding/cleaning/health_memo_dtl |
| V5 | routine_mst 초기 (alarm_mst 포함 — V13에서 제거됨) |
| V6 | pet_photo_dtl |
| V7 | pet_relation_rls, mating_rls |
| V8 | post_mst, post_comment_dtl, post_photo_dtl, post_like_rls |
| V9 | notification_log_dtl, device_token_rls, notification_template_cd |
| V10 | 오프라인 sync 컬럼 + fn_bump_sync_version 트리거 |
| V11 | admin_role_rls, serial_pool_stat_mst |
| V12 | morph_cd |
| V13 | 루틴 재설계 — alarm_mst 제거, routine_mst user 소유 전환, routine_pet_rls·routine_log_dtl 신설, feeding_dtl에 routine_id/feed_response 추가, notification_log_dtl에 pet_count 추가 |
| V14 | notification_log_dtl에 notification_type·reference_id 추가 |
| V15 | health_memo_dtl → memo_dtl 리네임, content/logged_at/sync 컬럼 추가, 데이터 마이그레이션 |
| V16 | memo_tag_cd 신설 + 시드 데이터 (VET/SHED/BEHAVIOR/ETC) |
| V17 | memo_tag_rls, memo_vet_ext_dtl 신설 |
| V18 | mating_rls → mating_dtl 리네임, external_partner/duration/is_successful/season_label/tried_at 등 컬럼 추가 |
| V19 | laying_dtl, laying_hatch_dtl 신설 |
| V20 | photo_dtl 폴리모픽 신설, pet_photo_dtl 데이터 이전(ID 보존), pet_photo_dtl 삭제 |
| V21 | weight_dtl/feeding_dtl/cleaning_dtl 캘린더용 부분 인덱스 추가 |
| V22 | (이전 작업) |
| V23 | morph_cd v3.1/v3.2 — alias_list·has_health_concern 컬럼 추가, name_ko/name_en 100자 확장, pet_morph_rls 신설(N:N), pet_mst.morph_id·environment_memo 제거 |
| V24 | breeding_group 관련 |
| V25 | feeding_restructure |
| V26 | breeding_group_invite_code_drop |
| V27 | pet_mst.private_yn CHAR(1) 추가 — 'Y'=비공개(기본), 'N'=공개(전체 검색 허용) |
| V28 | pet_mst.private_yn CHAR(1) → VARCHAR(1) 타입 변경 (Hibernate 호환) |
| V29 | weight_dtl.routine_id 추가 (루틴 완료로 생성된 체중 기록 구분용) |
| V30 | pet_mst.hatching_date_precision 추가 (DAY/MONTH) |
| V31 | pet_mst.hatching_date_approximate 추가 |
| V32 | routine_mst.last_notified_at 추가 (알림 중복 발송 방지) |
| V33 | routine_mst.next_due_at/last_executed_at 타입 timestamptz → date |
| V34 | routine_mst.group_id 추가 — 루틴 소속 user → breeding_group 전환, 소유자 현재 그룹으로 백필 |
| V35 | routine_mst.start_date 추가 — 루틴 시작일 고정 보존(캘린더 표시 하한), created_at 기준 백필 |
| V36~V48 | (표 미반영 — 실제 파일 기준: cleaning/memo routine_id, pet_deceased_at, memo_tag POOP, routine soft delete, pet_keeper_rls, user_share_code, pet_share_invitation 3종, breeding_group 제거, record_created_by_user, routine_log_link_dtl, post_pinned) |
| V49 | nfc_tag_mst 신설 — NFC 태그 이름표 (tag_cd PK, pet_id/user_id nullable, default_action_cd) |
| V50 | feeding_dtl.refused_yn 추가 (거식) — food_type NOT NULL 해제 + CHECK로 둘을 묶음(Y면 food_type NULL / N이면 NOT NULL), 거식 부분 인덱스 |
| V51 | nfc_tag_mst 보완 — chip_type/batch_no/status 추가(+상태 백필), tag_cd 대문자 CHECK, scan_cnt·last_scan_at 제거 |
| V52 | nfc_tag_mst 정정 — default_action_cd 제거(축이 잘못된 설계), tag_cd 포맷을 Crockford Base32 6자 `^[0-9A-HJKMNP-TV-Z]{6}$` 로 확정 |
| V53 | pet_mst.user_id NOT NULL 해제 — 탈퇴 익명화 개체(가계도에서 '정보 없음') 지원. 권한 판정은 계속 pet_keeper_rls |
| V54 | 탈퇴 개체 처리 — pet_mst.is_orphaned, user_mst.show_nickname_in_pedigree, s3_delete_queue_dtl(커밋 후 S3 삭제 재시도 큐) 신설 |
| V55 | nfc_tag_bind_hst 신설 — 태그 연결 이력(append-only, BIND/REBIND/UNBIND/REVOKE). 태그 소유권 분쟁 판정 근거. FK 없음(개체·유저가 사라져도 이력은 남아야 함) |

</details>

---

## 핵심 설계 결정사항

### 루틴 도메인 (v3.1 → v6 그룹 소속)
- **v6: 루틴은 사육 그룹 소속** (`routine_mst.group_id`). user_id는 생성자로 유지
  - 조회·접근제어 모두 그룹 기준: 그룹 멤버면 그룹 전체 루틴 조회/완료 가능
  - `group_id NULL` = 그룹 미소속 유저의 개인 루틴 (본인만 접근)
  - 그룹 가입/탈퇴/해산 시 `routineRepo.assignGroupToUserRoutines`/`removeGroupFromUserRoutines`/`removeGroupFromAllRoutines`로 pet과 함께 동기화
  - 개체 검증도 그룹 기준: `verifyPetAccessible` (본인 개체 OR 같은 그룹 개체)
  - 스케줄러(알림)는 전역 스캔 유지 — 그룹과 무관
- **반복 방식** (`cycle_mode`, V19, 2026-10-16): `INTERVAL`(cycleDays 일마다, 완료일 기준 전진) /
  `WEEKDAY`(ISO 요일 1=월…7=일, CSV) / `MONTHDAY`(1~31, 32=말일, CSV — 그 달에 없는 날은 건너뜀).
  - 요일·날짜 모드의 `cycle_days` 는 서버가 7/30 으로 맞춘다 — 미루기 프리셋 길이로만 쓰인다
  - 수정 요청의 `cycleMode` 가 null 이면 **기존 방식 유지** (활성 토글이 방식 없이 보낸다)
  - **수정 요청의 `petIds` 로 대상 개체를 바꾼다** (2026-12-22). null 이면 유지(활성 토글), 값이 오면 그 목록과 같아지게 끊고 잇는다(`RoutineService.syncPets`), 빈 목록은 400. 활성 재계산은 연결 0 → 1 이상일 때만 — 꺼 둔 루틴을 다시 켜지 않게. 전엔 필드가 없어 앱이 보내도 버려졌다
  - 방식·요일·날짜가 **실제로 바뀔 때만** 예정일 재계산 + 미룸 해제 (`RoutineMst.changeCycle`)
  - 다음 해당일 계산은 서버 `RoutineMst.nextOccurrenceOnOrAfter` / 앱 `RoutineCycle.nextOnOrAfter` 가 같은 규칙
- **미루기** (V9): `postpone` 은 `postponed_from` 에 직전 예정일을 남긴다 — **마지막 1회만** 되돌릴 수 있다.
  선택지는 프리셋뿐(내일 / 이번만 건너뛰기 / 오늘 기준으로 다시). ⛔ '날짜 직접 고르기'는 2026-10-30 제거 — 기준이 애매했다
  - ⛔ **미룬 날짜가 오늘이 되면 되돌릴 수 없다** (2026-10-30 사용자 결정 — 알림 도구라 지난 날로 돌릴 이유가 없다).
    서버 `RoutineMst.isPostponeExpired` → 409 `ROUTINE_POSTPONE_EXPIRED`, 앱 `Routine.canUndoPostpone` 이 false 면 되돌리기 버튼을 숨긴다
  - 미룸 표시는 완료(`markExecuted`)·방식 변경·**미룬 날짜까지 놓쳐 롤오버**(`advanceDueDate`)될 때 지워진다
  - ⛔ 루틴 카드의 수행 캘린더(`_CalendarSheet`)는 2026-11-05 삭제 — 사용자도 안 보게 되더라는 판단. 카드엔 대상 마릿수만 보인다
- `routine_pet_rls`: 루틴-개체 다대다 연결
- `routine_log_dtl`: 개체별 수행 기록, status = COMPLETED / REFUSED
- REFUSED + 메모 없음 → INSERT 안 함
- FEEDING 완료 → `feeding_dtl` + `routine_log_dtl` 양쪽 INSERT
- WEIGHT 완료 → `weight_dtl` + `routine_log_dtl` 양쪽 INSERT
- CLEANING 완료 → `cleaning_dtl` + `routine_log_dtl` / CUSTOM 완료 → 메모가 있으면 `memo_dtl` + `routine_log_dtl`
  (`routine_log_dtl.extra_data` JSONB 에 타입별 메타)
- **'기록 남기기' 스위치 (`routine_mst.record_enabled`, 평탄화 V4, 2026-12-04)**: 끈 루틴은 완료해도
  `routine_log_dtl`(체크)만 남기고 feeding/cleaning/memo dtl 을 만들지 않는다 → 캘린더·타임라인에 안 보인다.
  기본 켬. WEIGHT 는 늘 켬(DB CHECK + `changeRecordEnabled`). 수정 요청에서 null 이면 유지.
  앱: 루틴 폼 1단계 스위치(꺼질 때만 회색 설명 한 줄, 토글 시 토스트), 완료 시트는 급여·메모 칸을 숨긴다

#### ⛔ 루틴과 기록은 별개다 (2026-10-07 확정)

루틴은 **정기적으로 할 일을 챙기고 했는지 확인하는 도구**일 뿐이다. 기록은 루틴을 수행할 때
같이 저장되지만 루틴에 종속되지 않는다 — **루틴이 삭제돼도 기록은 남는다**
(`feeding_dtl.routine_id` 는 `ON DELETE SET NULL`, `routine_log_id` 는 FK 없음).

- ⛔ **'루틴 전용 카드' 같은 건 없다.** 루틴 완료로 생긴 것도 전부 보통 기록이고 **전부 수정·삭제된다**
- **먹이를 하나도 안 적고 완료해도 `feeding_dtl` 한 행을 남긴다** (`food_type = ''`).
  빈 문자열은 "뭘 줬는지 아직 안 적음" 이고 거식(`refused_yn='Y'`, `food_type IS NULL`)과 다른 상태다.
  CHECK `ck_feeding_dtl_food_type_by_refused` 는 NOT NULL 만 보므로 통과한다
  - **REST 로도 만들 수 있다** (2026-10-28): 거식이 아닌데 `foodType` 이 비면 `''` 로 저장
    (`FeedingDtl.applyRefused`). FAB 에서 먹이를 안 고르고 "급여했다"만 남기는 저장이다.
    화면 표시는 그냥 **'급여'** (`FeedSession.foodlessLabel`, 루틴 제목 안 붙임)
- ⛔ **읽기 시점에 루틴 로그를 기록으로 합성하지 말 것.** 2026-10-06 에 이 방식(`editable=false`)을
  넣었다가 하루 만에 걷어냈다 — 합성 항목의 id 가 `routine_log_dtl.id` 라 수정 경로로 보낼 수 없고,
  결국 "수정 안 되는 기록"이라는 없는 개념을 사용자에게 설명하게 된다
- ⛔ **루틴 로그 ↔ dtl 짝은 반드시 `routine_log_id` 로 찾는다.** 시각 일치(`fed_at = executed_at`)로
  맞추던 코드가 `TimelineService`·`CalendarService` 에 있었는데, 기록의 **날짜를 수정하는 순간**
  짝이 끊겨 루틴 로그가 유령 항목으로 되살아나 같은 기록이 2개로 보였다
- ⛔ **캘린더·타임라인·최근기록에 보이는 것은 기록뿐이다.** 루틴 완료 로그를 읽는 쪽에서
  끌어오는 코드는 **전부 삭제했다** (`RecordService` 최근기록 SQL, `TimelineService.queryRoutineOnlyLogs`,
  `CalendarService.mergeRoutineOnlyCounts`, `MemoService.fetchCustomRoutineMemos`).
  루틴의 날짜는 **"알림이 갈 날짜"** 이고 실제 수행한 날짜가 아니다 — 기록의 날짜를 옮겨도
  루틴은 따라가지 않는다(따라가게 만들지도 말 것). 그래서 짝을 맞추려 할 게 아니라
  **루틴 로그를 기록 화면에 안 보여주는 것**이 답이다
- ⛔ **내용이 있는 기록에 `routineTitle` 을 붙이지 않는다.** `[루틴제목] 내용` 같은 접두사는 제거했다.
  **단 하나의 예외: 메모 없이 완료한 CUSTOM 루틴(빈 메모)은 `[루틴이름] 완료`** (아래)
- ⛔ **`editable` 플래그는 없다.** `MemoResponse.editable`, `Memo.editable`, `RecordEntry.editable`,
  잠금 아이콘·"수정할 수 없어요" 토스트 전부 삭제 — 기록은 전부 수정된다
- **`'완료'` 라는 것 자체가 기록이다.** CUSTOM 루틴을 **메모 없이 완료해도 `memo_dtl` 한 행**을
  남긴다 (`content = ''`, V15 백필). `food_type = ''` 와 같은 취급 — "아직 안 적음"이라는
  사실 그대로의 상태다. 표시는 **`[루틴이름] 완료`** (2026-10-15 사용자 결정 — '메모 미입력' 은 빠뜨린 것처럼 읽힌다).
  루틴을 못 찾을 때만 '메모 미입력'. 앱 `Memo.displayContent` · 서버 `RecordService.emptyMemoLabel`(홈 날짜 시트·최근 기록) ·
  `TimelineService` MEMO 요약이 같은 규칙이다 — 2026-12-21 까지 서버 두 곳이 '메모 미입력' 으로 남아 홈 캘린더에서 틀리게 보였다
- ⚠️ **빈 행 보충은 완료(COMPLETED)에서만.** 미완료(REFUSED)는 수행하지 않은 것이라
  입력한 내용이 없으면 남길 기록도 없다 (`RoutineService.saveSingleLog` 의 status 가드)
- 메모 수정은 **빈 내용을 허용**한다 (`MemoUpdateRequest.content` 는 `@NotNull`).
  메모 없이 완료한 기록의 **날짜만** 고치는 경우가 있다. 새로 만들 때는 여전히 내용이 필요하다
- ℹ️ 남은 예외: **WEIGHT 루틴은 체중 없이 완료할 수 없다**(체중 필수 원칙) —
  값이 없으면 기록할 게 없는 종류라 급여·메모와 같은 답이 아니다

### 홈 캘린더 날짜 시트 — 일괄 날짜 변경 · 삭제 (2026-10-19)

날짜를 잘못 고른 채 여러 마리를 적으면 개체마다 기록 화면에 들어가 하나씩 고쳐야 했다.
홈 캘린더 → 날짜 → 종류 묶음 시트(`dashboard_tab.dart` `_CategoryDetailSheet`)에서 바로 처리한다.

- 기록 줄 `⋯` → 그 한 건의 **날짜 변경 / 내용 수정(상세 화면으로) / 삭제**. 체중은 수정 API 가 없어 '상세 보기'
- '선택' → 체크 → 주 버튼 **'N건 날짜 변경'**, 도구줄 '삭제'. 개체 이름을 누르면 그 개체 기록 전체 토글
- 서버 `POST /api/v1/records/bulk-move {items:[{recordType,id}], date}` · `POST /records/bulk-delete {items}`
  (`RecordBulkService`). **한 트랜잭션** — 남의 기록이 하나라도 끼면 아무것도 안 바뀐다
  - 한 건 처리는 **각 종류 서비스에 위임**한다(권한·딸린 행 정리가 거기 있다). ⛔ 여기서 다시 짜지 말 것
  - **날짜만 바꾸고 시각(한국시간)은 유지** — `RecordDates.onDate`. 메이팅 `season_label` 은 기본값(연도)일 때만 따라간다
- 시트는 넘겨받은 리스트가 아니라 `homeDayRecordsProvider` 를 **직접 본다** — 옮긴 기록이 그 날에서 빠져야 해서

**캘린더·날짜 시트·최근 기록은 사육하는 개체 전체(OWNER+KEEPER)** (2026-11-25). `pet_mst.user_id`(소유자)로 보던 탓에
공유받은 개체(자녀 '내 개체 전체 공유' 포함)의 기록이 홈에 안 떴다. ⚠️ sync pull 은 아직 소유자 기준이다

**하루치 조회는 반열린 구간 [00:00, 다음날 00:00)** (2026-11-03). 개체 상세(`record_detail_screen`)는 날짜만 골라
기록을 **그날 00:00 KST** 로 저장하는데, `getRecordsByDate` 가 파생 쿼리 `...Between`(양끝 포함)을 써서
11/2 00:00 메모가 11/1 시트에도 떴다. 급여·체중·청소·메모 repo 의 `findDay`(JPQL `>= :from AND < :to`)로 교체.
⛔ 날짜 경계 조회에 `Between` 파생 쿼리 쓰지 말 것. 캘린더 점(`CalendarService`)은 `DATE(... AT TIME ZONE)` 이라 원래 맞았다.
- 응답 `RecentRecordResponse.tags` = 메모 분류 코드(VET/SHED/POOP/…). 카테고리 행 칩에 분류 아이콘, 시트 메모 줄 앞에 분류 알약
- 카테고리 행 칩은 **개체당 하나** (petId 기준 묶음 — 메모 2건이면 이름이 두 번 서던 버그)

**FAB 여러 마리 = 모든 종류에서 일괄/개별 선택** (같은 날 요청). 전엔 급여만 물었다.
개별 탭 화면은 급여의 것(`_buildFeedPerPet`)을 같이 쓰고, 폼 칸은 일괄과 같은 `_buildSimpleFields` 다 —
탭을 옮길 때 `_SimpleDraft` 로 값만 갈아끼운다. 저장은 **푸터 'n마리 저장' 에서 입력한 개체를 한꺼번에** (2026-10-28 — 개체마다 버튼을 눌러야 저장되는 건 불편하다는 사용자 결정). 루틴 개별 완료(`PerPetConfirmSheet`)도 같다 — **완료 체크까지 전부 'n마리 저장' 한 번에**.
⚠️ **루틴 개별 완료 = 개체 이름 옆 '완료' 체크 알약** (2026-12-22 사용자 결정). 누르면 켜고 끄기만 하고(즉시 저장 아님), **내용(급여·체중·메모)을 적으면 저절로 켜진다.** 푸터 저장 때 켜진 개체는 COMPLETED 로그 + 기록, 서버에 완료였는데 끈 개체는 로그를 지운다(완료 취소). 내용이 있는 개체의 체크를 끄면 확인 후 입력도 비운다. 헤더 카운터는 켜진 개체 수. 전(10-28~12-22)엔 큰 '○○ 완료' 버튼만 즉시 저장이라 '적고 저장하면 완료돼요 · 적을 게 없으면…' 같은 설명 문구가 붙어 있었다 — ⛔ 즉시 저장 버튼·설명 문구를 되살리지 말 것. 적은 개체가 저장 시 완료되는 건 그대로(12-21 — 그 전엔 내용만 적고 저장하면 다시 열 때 비어 보였다). WEIGHT 는 체크된 개체에 몸무게가 없으면 저장 때 그 개체로 넘겨 토스트로 막는다.
푸터: 첫 개체 [다음 · 이름 ›] / 중간 [‹] [저장 n] [다음 ›] (저장·다음 같은 폭) / 마지막 [‹] [n마리 저장] (없으면 '닫기'). 이전은 글자 없는 ‹ 칸 — 전엔 작은 '저장 n' 이 이전 자리에 있어 헷갈렸다.
⛔ '미완료 + 내용' 상태(REFUSED 로그·로그 없는 보통 기록 저장)를 되살리지 말 것 — 예전(2026-10-28)엔 완료 안 누른 개체의 내용을 로그 없이 보통 기록으로 저장했다. 두 시트 모두 `enableDrag: false` + PopScope 확인 — 끌어 내리기는 PopScope 를 우회해 입력이 확인 없이 날아간다. 확인창은 **'n마리 저장할까요?' [저장 안 함] [저장]** (`ConfirmModal.showChoice` — 바깥 탭 = null = 시트로 돌아감, 2026-12-22. 전엔 '입력한 내용을 버릴까요?'). FAB 는 저장이 끝나면 마무리 화면 대신 바로 닫고 토스트.
**'직전 급여 불러오기'(자동 입력)는 없다** (2026-12-23 사용자 결정으로 뺐다). '모두 완료'에 있었는데(12-16 개체별로 바꿈), **그 루틴으로 먹이를 적어 완료한 로그**만 찾아서 FAB 로 적어 온 사람에겐 버튼이 한 번도 안 떴다 — 기준이 애매했다. '모두 완료' 급여는 공통 편집기 하나 = 모두에게 같은 내용. 개체마다 다르게 주려면 개체별 완료 시트의 '최근 급여' 칩(`recentFeedsProvider` — 기기 캐시, 비면 서버 급여 기록 전체로 채움). ⛔ 루틴 로그 기준 자동 입력을 되살리지 말 것. '모두 완료' 대상 개체 칩은 이름만(사진 없음, 12-23).
**여러 마리 입력 방식 이름은 '모두 ○○' / '개체별 ○○' 로 통일** (12-23) — 루틴 '모두 완료'·'개체별 완료', FAB '모두 입력'·'개체별 입력'(전엔 '일괄 입력'·'개별 입력'). 개체 '일괄 등록'은 다른 기능이라 그대로.
**FAB 기록의 메모는 비우면 비운 채로 저장한다** (2026-12-26 사용자 지적). 전엔 `_autoMemo` 가 종류 이름('몸무게'·'청소')을 메모 칸에 채워 넣어 쓰레기 메모가 쌓였다. 목록 한 줄은 서버가 값(`85g`·'전체 청소')으로 따로 만들어 메모가 비어도 빈칸이 안 된다. ⛔ 자동 채우기를 되살리지 말 것. 메모 기록(note)만 본문 필수. 개체 상세 몸무게 화면(`weight_screen`)도 메모 칸 + 히스토리 메모 줄이 생겼다 — 전엔 메모를 받지도 보여주지도 않았다
**급여 편집기(`FeedItemsEditor`)는 모양 셋으로 가른다** (2026-12-22) — 담긴 것 = 흰 테두리 카드 + 초록 ✓(굵은 14px), 담기 버튼 = 공용 `AppActionButton`(진한 초록 면) `급여 추가` — 처음엔 연초록 테두리 버튼을 손으로 그렸다가 흐릿하고 가이드 위반이라 바꿨다, 최근 급여 = 연초록(`brandTint`) 알약 + ＋ (캡션 '최근 급여 · 눌러서 담기'). 전(12-21)엔 칩을 회색 `_AddZone` 칸에 넣었는데 시트 바탕(canvas)도 같은 회색이라 칸이 묻혀 칩과 담긴 항목이 여전히 똑같은 흰 상자로 보였다. 이미 담긴 조합은 칩에서 뺀다. ⛔ 칩을 흰 면·테두리로 되돌리지 말 것. 스크린샷 검수는 흰 카드로 감싸지 말고 canvas 바탕에서(`feed_quick_add_shot_test`)

### 커뮤니티 화면 디자인 가이드 정렬 (2026-10-19)

커뮤니티 4화면만 헤더·버튼을 손으로 그려 다른 탭과 달랐다. 지금 기준:
- 헤더는 전부 **`AppBar(backgroundColor: canvas)`** — 목록 '커뮤니티'(영문 소제목·32px 제목 제거), 상세는 게시판 이름 + ⋮,
  작성은 ✕ + '새 글 작성/글 수정' + 브랜드 `ElevatedButton` '등록/저장', 차단 목록도 같은 형식
- 목록 알림 점은 `unreadNotificationCountProvider > 0` 일 때만(전엔 항상 떠 있었다). 검색창은 `AppSearchField(autofocus)`
- 눌리는 주 행동(글쓰기 FAB·등록·댓글 보내기)·포커스 밑줄은 `brandAction`. ⛔ `AppColors.primary` 는 먹색이다
- **메모 입력칸은 전부 `core/widgets/app_memo_field.dart`** (2026-11-13) — 3줄에서 6줄까지 늘어나는 박스, 14px, 포커스 테두리 brandAction. ⛔ 화면마다 TextField 로 다시 그리지 말 것 (개체 폼 메모만 6~10줄)
- **빈 곳을 누르면 입력 포커스가 풀린다 — 앱 전체** (2026-12-25, `core/widgets/tap_to_unfocus.dart` 를 `MaterialApp.builder` 에서 한 번 감쌈). 버튼·다른 입력칸·스크롤은 영향 없음, 바텀시트·다이얼로그도 적용. ⛔ 화면마다 `GestureDetector(onTap: unfocus)` 를 또 달지 말 것
- 게시판 고르기는 `AppChip`, 오류·빈 상태는 `EmptyState`, 알림은 `showToast`(SnackBar 금지), 작성자 아바타는 bgAlt + person 로 통일
- `pale*` 별칭 대신 실토큰(`ink2/ink3/line/bgAlt/bg`)

### 개체 그룹 (V5, 2026-12-06)

개체가 많으면 종 필터만으로는 찾기 힘들다는 요청. **용도는 사용자 지정** — 랙, 브리딩 라인, 분양 예정 등 쓰고 싶은 대로 쓰고, 안 쓰면 화면이 전과 똑같다.

- `pet_group_mst`(user_id, name) + `pet_keeper_rls.group_id`(nullable, FK `ON DELETE SET NULL`). **그룹은 사람마다 따로** — 순서(`sort_order`)와 같은 자리에 둔 이유. 공유받은 개체도 내 그룹에 넣을 수 있고 소유자 화면엔 영향 없다
- **1개체 1그룹.** 그룹을 지우면 개체는 그룹 없음으로 돌아간다(개체는 안 지워진다)
- API: `GET/POST /api/v1/pet-groups`, `PATCH/DELETE /pet-groups/{id}`(이름 변경·삭제), `PUT /pets/{id}/group {groupId|null}`. 개체 등록 `PetCreateRequest.groupId`, 응답 `PetResponse.groupId/groupName`
- 앱 관리: 마이페이지 '개체 그룹'(`/my/pet-groups`, `PetGroupScreen`). 개체 등록·수정 5단계 '그룹과 메모'에서 고르기 + **'+ 새 그룹'** 즉석 생성(`showPetGroupNameSheet`)
- 표시: **그룹 있는 개체만** — 갤러리 칸은 사진 왼쪽 아래 이름표, 목록 모드는 종 옆 이름표(`PetGroupTag`), 프로필 정보 카드는 모프 줄 오른쪽 반 칸(입양일 열)에 '그룹' — 모프는 왼쪽 반 칸에서 아래로 접힌다, 그룹 없으면 모프가 한 줄 전체. 없으면 그 자리 자체가 없다(부모 표시와 같은 원칙)
- 필터: `SpeciesFilterChips` 에 `onGroupChanged` 를 주면 맨 앞에 `그룹 ▾` 칩 + 구분선. **그룹 있는 개체가 하나도 없으면 칩이 없다.** 그룹은 시트로 고르고 종과 **AND**. 그룹을 바꿀 때 고른 종이 그 그룹에 없으면 종 필터를 푼다. 칩 목록은 그룹 API 가 아니라 **개체 목록에서 뽑는다**(빈 그룹은 안 뜬다)
- 필터를 단 곳: 내 개체, 루틴 대상 고르기(폼 Step2·완료 시트), FAB 개체 고르기, NFC 태그 연결, 부모 개체 고르기. ⛔ 메이팅 상대 고르기는 이성 몇 마리뿐이라 일부러 안 달았다
- 필터 중에는 순서 바꾸기도 막힌다(`_noFilter` — 검색·종·그룹)

### 내 개체 순서 바꾸기 · 갤러리 3열 (2026-10-19)

- 순서는 **사람마다 따로**: `pet_keeper_rls.sort_order`(V20, 작을수록 위). 공유받은 쪽이 옮겨도 소유자 목록은 그대로.
  V20 은 기존 행을 pet_id 오름차순(그때 보이던 등록 순)으로 채웠다
- `PUT /api/v1/pets/order {petIds}` — 보이는 순서 그대로 0,1,2… 재부여. 남의 id 는 무시, 빠진 내 개체는 뒤로 붙임(저장 실패시키지 않음)
- **소유권 이전 이력 `pet_owner_transfer_hst`** (V3, 2026-12-03, append-only, FK 없음): 분양 수락(TRANSFER, 초대 id 포함)과 탈퇴 승계(WITHDRAWAL)를 남긴다.
  초대 행은 개체 영구 삭제·탈퇴 때 지워지지만 이건 남는다. 기존 수락된 분양은 V3 가 백필. 아직 조회 API·화면 없음
- **새 개체·공유 수락은 맨 위**(`topSortOrder` = 그 사람 최솟값 − 1). 분양(소유권 이전)은 새 소유자 자리만 유지 — 기존 소유자·KEEPER 는 전부 빠진다(2026-11-25 B안, 깨끗한 인계. 지켜보려면 먼저 공유 → 나중에 분양). 그 개체의 다른 대기 초대도 CANCELED
- **이별 개체는 순서값과 무관하게 맨 뒤** — 서버 `listByOwner`·앱 `_sorted` 둘 다. `GET /pets` 는 이제 순서대로라 홈 등 다른 화면도 같은 순서
- 앱: **길게 누르기 = 순서 이동**(전엔 공유·분양 선택 진입 → 이제 AppBar '공유·분양' 버튼만). 목록 모드는 왼쪽 `≡` 핸들(바로 끌림)
  또는 타일 길게 누르기, 갤러리는 길게 눌러 끌기(`LongPressDraggable`+`DragTarget` 직접 구현 — 격자 Reorderable 위젯이 없다)
- ⛔ **종 필터·검색 중엔 순서 못 바꿈** — 핸들 숨김, 길게 누르면 "순서는 '전체'에서 바꿀 수 있어요" 토스트. 일부만 보일 때 옮긴 결과가 전체 어디에 떨어질지 예상 불가
- ⚠️ 갤러리 칸은 `GridView(children:)` + `ValueKey` — builder 로 바꾸면 끄는 중 Draggable 이 재사용돼 `onDragEnd`(저장)가 안 불린다
- 갤러리 **3열, 카드에서 체중 제거**(이름·종 두 줄, 목록 모드·상세엔 체중 유지). 칸 높이는 비율 대신 `사진 정사각형 + 글자 두 줄(textScaler 반영)`
- 알려진 한계: 갤러리 드래그는 화면 끝 자동 스크롤이 없다(목록 모드는 있음)

### 마이페이지·하위 화면 정리 (2026-10-19)

- **헤더 = 캔버스.** 테마 기본 AppBar 는 흰색(`bg`)이라 캔버스 바디 위에서 띠처럼 뜬다. 탭 화면은
  `AppBar(backgroundColor: canvas, titleSpacing: xl)`, 하위 화면은 `canvas + titleSpacing: 0 + 기본 뒤로가기`
  (커스텀 `arrow_back_ios` 리딩·가운데 정렬 제목·제목 스타일 덮어쓰기 금지)
- 공용 `features/my/presentation/widgets/menu_group.dart` — `MenuCard`(흰 cardRaised 한 장 + 들여 그은 구분선,
  `dividerIndent` 아이콘 줄 52 / 글자만 16) · `MenuGroupTitle`. 마이·알림 설정·앱 정보·자녀 계정이 같이 쓴다
- 마이 히어로: `brandTintSoft` → **`brandAction` 진한 면 + 흰 글씨**(이메일 brand100). 연녹은 캔버스와 명도가 같아 안 보였다.
  카메라 배지는 흰 테두리 1.5. 프로필 에러에 '다시 시도' 없음 — authStateProvider invalidate 는 세션 초기화가 다시 돈다
- ⚠️ **내 게시글 '작성한 글' 탭이 통째로 안 뜨던 원인**: 썸네일 `Container(color:, clipBehavior:)` — clip 은 decoration 이
  있어야 해서 assert. → `decoration: BoxDecoration(color, brMd)`. 글·댓글 행은 흰 카드(`_RowCard`), 로딩은 스켈레톤
- 앱 정보 버전 줄이 잘리던 원인: `SizedBox(height: 18)` < caption 한 줄(19.5). 고정 높이 대신 빈 값이면 공백 `' '` 을 그린다
- 자녀 계정: SnackBar → 토스트, 빈/에러는 `EmptyState`, 자녀 행은 카드 + brandTint 아바타(petClay 제거)

### 커뮤니티 피드 — 커서 페이지네이션 (2026-11-17)

`GET /posts?categoryId=&cursor=&size=` → `{content, nextCursor, hasMore}` (`PostFeedResponse`). 전엔 page 번호(offset)라
스크롤 중 새 글이 올라오면 다음 묶음 첫 글이 겹쳤다.
- 순서는 **id DESC**, 커서 = 마지막 일반 글 id. ⛔ `created_at` 을 커서로 쓰지 말 것 — 같은 값이 나오면 경계에서 글이 빠진다
- 고정 글은 따로 읽어 **cursor 없는 첫 요청에만** 맨 위에 붙인다. size 상한 50, 하나 더 읽어 hasMore 판단(COUNT 없음)
- 차단·어린이 게시판 제외는 센티널 `-1` 로 항상 걸어 쿼리가 한 벌이다(빈 `NOT IN` 회피)
- 내 글·내 댓글 목록은 아직 page 방식 (내 것만 보여 밀릴 일이 거의 없다)
- **검색 `q`** (2026-12-03): 제목+본문(댓글 제외), 대소문자 무시, 같은 커서로 무한스크롤. 검색 중엔 고정 글을 위로 올리지 않고,
  **가려진 글(`blinded_at`)은 뺀다** — 가린 본문이 검색으로 새면 안 된다. `%`·`_` 는 글자 그대로(`ESCAPE '!'`, `PostService.searchPattern`), 50자 제한.
  인덱스 없는 `LIKE '%…%'` 라 글이 많아지면 pg_trgm 인덱스를 붙일 것. 앱은 300ms 디바운스(`feedQueryProvider`), 검색 결과는 피드 캐시에 안 넣는다

### 커뮤니티 카드화 (2026-10-19)

- 피드: 글 한 건 = `AppDecor.cardRaised` 한 장(좌우 lg, 사이 sm). 고정 글은 `commPinnedBg` + `brand200` 테두리.
  ⛔ 캔버스 위 밑줄 행으로 되돌리지 말 것 — 화면 전체가 회색 한 면으로 읽힌다
- 상세: 본문(게시판 칩~좋아요)과 댓글(헤더~목록)을 각각 `_SectionCard` 로. 입력바는 그대로 흰 바
- 글쓰기: `_Field` 하나 = 카드 한 장(밑줄 구분 제거)

### Memo 도메인 (v5)
- `health_memo_dtl` → `memo_dtl` (V15 마이그레이션)
- 태그: `memo_tag_cd` + `memo_tag_rls` (다대다)
- VET 태그 시 `memo_vet_ext_dtl` 필수 (clinicName, cost, nextVisitAt)
- 공개 엔드포인트: `GET /api/v1/memo-tags` (인증 불필요)

### Mating 도메인 (v5)
- `mating_rls` → `mating_dtl` (V18 마이그레이션)
- male_pet_id / female_pet_id 모두 nullable (외부 개체 지원)
- `season_label`: SPRING/SUMMER/FALL/WINTER (tried_at 기준 자동 계산 가능)
- 구 `POST /api/v1/pets/matings` → 410 Gone
- 신규: `POST /api/v1/pets/{petId}/matings`

### Laying 도메인 (v5)
- 암컷 pet만 산란 가능 (FEMALE 검증)
- `laying_hatch_dtl.status`: PENDING / HATCHED / FAILED / SLUG
- `POST /api/v1/layings/{layingId}/hatches/{hatchId}/register-pet` → 새 개체 + 계보 자동 생성
- **산란 ↔ 메이팅 연결** (2026-11-13): 서버는 처음부터 `matingId` 를 받아 알 등록 시 그 메이팅의 수컷을 **아비로 자동 연결**했는데, 앱에 고르는 칸이 없어 한 번도 채워진 적이 없었다.
  `widgets/mating_link_picker.dart` 하나를 산란 폼(FAB·개체 상세)과 클러치 상세 '메이팅' 줄이 같이 쓴다.
  기본값 = 산란일 **이전**의 가장 최근 메이팅(실패 표시는 건너뜀), '연결 안 함' 가능. FAB 여러 마리는 칸을 숨기고 개체마다 기본값으로 연결
  - 🚨 **`PUT /layings/{id}` 는 통째 교체다** (`LayingDtl.update`). 메이팅만 바꿀 때도 `laidAt`·`eggCountTotal`·`eggCountFertile`·
    `incubationTemp`·`incubationHumidity`·`memo` 를 **전부 다시 보낼 것** — 빠진 필드는 null 로 지워진다 (개체 상세 수정이 실제로 온도·습도·연결을 지우고 있었다)

#### 포유류는 '산란'이 아니라 '출산' (2026-10-14)

종 대분류가 `M`(포유류)이면 같은 기록을 **출산**으로 적는다. 치환은 **포유류 개체 전역**이다 —
폼·상세만 바꾸면 한 군데 남은 '산란'이 오히려 더 눈에 띈다.

| | 비포유류(R/A) | 포유류(M) |
|---|---|---|
| 기록 이름 | 산란 / 산란일 | **출산 / 출산일** |
| 개수 칸 | 알 총 개수 (개) | **새끼 수 (마리)** |
| 유정란 칸 | 있음 | **없음** |
| 날짜 라벨 | 해칭일 / 해칭 | **출생일 / 출생** |

- 🔴 **`species_cd.category` 는 `character(2)`라 PostgreSQL 이 공백을 채워 돌려준다**(`"M "`).
  `"M".equals(getCategory())` 는 **Java 에서 항상 false** 다. SQL 안에서는 bpchar 비교가 꼬리
  공백을 무시해 드러나지 않고 **Java/앱에서만 터진다.** 판정은 반드시
  `SpeciesCd.isMammal()` / `normalizedCategory()`(서버), `BreedingTerms.of()`(앱)로 할 것
- 서버는 `PetResponse`·`PetCardResponse`·`SpeciesCdResponse`·`LayingResponse` 네 곳에서
  `normalizedCategory()` 로 **trim 한 값**을 내린다. 앱의 `BreedingTerms.of` 도 한 번 더
  `trim().toUpperCase()` 한다(구버전 서버·로컬 캐시 대비)
- 앱 용어의 **단일 소스는 `core/species/breeding_terms.dart`** 하나다.
  ⛔ 화면에서 `category == 'M'` 같은 비교를 직접 하지 말 것. 모델이 들고 다닌다 —
  `Pet.terms` / `PetCard.terms` / `LayingRecord.terms` / `Anniversary.terms`
- **마이그레이션은 없다 — `laying_dtl` 을 그대로 쓰고 구분 컬럼도 두지 않는다.**
  저장할 게 `laid_at` + `egg_count_total` 둘뿐이고, `is_mammal` 플래그는 종에서 파생되는 값의
  복제라 종을 수정하는 순간 어긋난다. `RecordCategory.BIRTH` 를 새로 만들면 캘린더·타임라인
  UNION·sync·앱의 색/아이콘/라벨 맵이 전부 두 벌이 되는데 사용자가 얻는 건 0 이다
- **서버가 포유류 값을 버린다**(`LayingService`): `eggCountFertile`·`incubationTemp`·
  `incubationHumidity` 는 null 로, `syncEggRows` 는 **알 칸을 아예 만들지 않는다**.
  `getMyLayings` 도 포유류 개체를 제외해 **'알' 탭에 출산 기록이 뜨지 않는다**
- **FAB 기록 시트는 종류 선택이 개체 선택보다 먼저**라 박스를 그릴 때는 종을 모른다.
  전부 포유류면 '출산', 전부 아니면 '산란', 모르거나 섞이면 **'산란 · 출산'** 으로 둘을 같이 적는다
  (한쪽만 띄우면 반대편 사육자가 "그런 기록은 없다"고 읽고 지나간다). 홈 캘린더의 날짜별
  묶음도 같은 규칙
- **산란/출산은 한 번에 한 쪽만 고를 수 있다** (`_PetSelectStep._lockedMammal`). 다중 선택이라
  게코+햄스터를 같이 고르면 같은 폼에 '알 총 개수'와 '새끼 수'를 동시에 담을 수 없다 →
  첫 선택이 카테고리를 고정하고 나머지는 걸러낸다. 수컷 제외와 **같은 방식**(걸러내고 이유를
  캡션에 적는다)이고, 제외 사유는 `수컷 N마리 제외 · 포유류 외 N마리 제외` 로 **나눠 적는다**
- ⛔ `core/legal/legal_documents.dart` 의 '산란'·'해칭일' 은 **약관 전문**이라 건드리지 않는다
#### 클러치(유정란) 관리 — 알 칸 탭 순환 (V16, 2026-10-13)

'내 개체' 화면의 **`개체 | 알` 탭**(`petScreenTabProvider` + `EggTab`)에서 클러치를 보고,
`/layings/:layingId`(`ClutchDetailScreen`)에서 알 상태와 관찰 메모를 다룬다.

- **알 칸은 누를 때마다 상태가 돌아간다** — `PENDING → HATCHED → FAILED(무정) → PENDING`
  (`POST /layings/{id}/hatches/{hatchId}/cycle`, `LayingHatchDtl.cycleStatus`).
  부화 폼을 띄우지 않는 이유는 "몇 번 알이 부화했다"가 한 번의 탭으로 끝나는 동작이기 때문이다
- ⛔ **등록된 알은 순환에서 빠진다.** 서버가 `HATCH_ALREADY_REGISTERED` 로 막고, 앱은 탭하면
  그 개체 상세로 보낸다. 개체가 이미 생긴 뒤 상태를 되돌리면 계보만 남고 근거가 사라진다
- **등록한 개체를 삭제하면 알의 연결이 끊긴다** (`LayingMaintenanceService.onPetDeleted`, V18, 2026-10-14).
  개체 삭제는 **소프트 삭제**라 FK 의 `ON DELETE SET NULL` 도, 물리 삭제 경로(`PetPurgeRepository`)의
  링크 해제도 돌지 않는다 — 안 끊으면 알 칸이 '등록됨'으로 보이는데 눌러도 없는 개체로 가고,
  위 가드 때문에 상태를 되돌릴 수도 없는 유령 상태가 된다. 조회 쪽도 함께 막는다:
  `HatchResponse.of` 는 개체를 못 찾으면 `hatchedPetId` 도 내리지 않는다 (앱의 '등록됨' 판정 기준)
  - ⛔ `status` 는 `HATCHED` 로 남긴다 — 부화는 실제로 일어난 일이고 개체를 지운 것과 별개다.
    `PENDING` 으로 되돌리면 "부화한 적 없는 알"이 되어 기록이 거짓이 된다. 연결이 끊긴 뒤에는
    알 칸을 다시 눌러 순환시킬 수 있으므로 되돌리고 싶으면 사용자가 누르면 된다
  - ⛔ 개체를 다시 만들지도, 알을 지우지도 않는다. 알은 부화 기록이고 개체는 사육 대상이라 수명이 다르다
- 드문 조작(부화일 수정·실패/무정 지정·대기 복귀)은 **롱프레스 옵션 시트** → `PATCH .../hatches/{hatchId}`.
  ⚠️ `hatchedAt` 은 `OffsetDateTime` 이라 앱은 **UTC ISO-8601 전체**를 보낸다(날짜만 보내면 파싱이 깨진다)
- **메모는 알이 아니라 클러치 단위**다 (`laying_note_dtl`: laying_id + note_date + content).
  알마다 메모를 달면 10알짜리 클러치에서 입력칸이 10개가 된다 — 실제로 적는 건 "캔들링 결과" 같은
  **그날의 관찰**이고 알 번호는 본문에 적으면 된다
- `laying_hatch_dtl.egg_index` = 클러치 내 알 번호(1부터). 화면 표시와 등록 시 이름 프리필(`루나-3`)에 쓴다
- **개체 등록 시트는 이름 + 성별, 그리고 선택으로 첫 몸무게뿐**(`HatchRegisterSheet`).
  종·해칭일·부모는 클러치가 아는 값이라 서버가 채운다
  - ⛔ 시트에 '부화 상태/부화일' 블록을 다시 넣지 말 것 — **부화 다음이 개체 등록**이고 부화일과
    해칭일은 같은 값이다
  - `weightG` 는 `pet_mst` 컬럼이 아니라 **`weight_dtl` 1행**으로 들어간다
    (`measuredAt` = 해칭일, `source=MANUAL`). 체중의 단일 소스는 언제나 `weight_dtl` 이다
  - 모프·사진은 칸을 넣지 않고 **등록 후 `/pets/{id}/edit`** 로 보낸다('이름+성별만' 전제 유지)

### 급여 거식 (V50)
- `feeding_dtl.refused_yn = 'Y'` → **먹이 정보 없이 메모만** 남는 기록. `food_type`은 NULL
- 불변식을 **DB CHECK + 엔티티 양쪽**에서 강제 (`ck_feeding_dtl_food_type_by_refused`, `FeedingDtl.applyRefused`)
  → REST·루틴 완료·오프라인 sync 어느 경로로 저장해도 "거식인데 먹이가 남은" 행이 생기지 않는다
- 요청 DTO의 `refused`는 **부분 수정 시 모드 전환 신호** — null이면 그대로, 값이 오면 먹이 필드를 통째로 갈아끼운다
- 앱: `FeedFormData.isRefused` (폼 최상단 토글). 켜면 종류·사이즈·마릿수·영양제가 사라지고 메모만 남으며,
  `FeedItemsEditor`에서 거식은 **단독 항목** — 추가 시 기존 목록을 비우고 컴포저를 감춘다
- 먹이 종류 `직접입력`(`FoodType.custom`)은 **이름 + 급여량 글**만 받는다 (2026-11-23 — 사이즈·마릿수 없음, 급여량은 `size_label`). 예전 사이즈·마릿수 기록은 불러올 때 "소 3마리" 한 줄로 합친다
- 글자 수 제한은 **UTF-16 길이**(`_Utf16LengthLimit`) — `maxLength` 는 이모지를 1자로 세서 서버 `@Size` 를 넘는다. 이름 50 · 급여량 10
- 급여량 자유 입력은 `size_label`(VARCHAR 10)에 저장 — 재로딩 시 값이 칩 목록에 없으면 직접입력 모드로 복원

### Photo 도메인 (v5)
- `photo_dtl` 폴리모픽: entity_type IN (PET/MEMO/MATING/LAYING) + entity_id
- 신규 통합 API: `/api/v1/photos/**`
- 구 `/api/v1/pets/{petId}/photos/**` → PetPhotoController 하위 호환 유지
- `pet_photo_dtl` 삭제됨 (V20)

### 오프라인 Sync (v5)
- Pull 지원 리소스: `pet, weight, feeding, cleaning, memo, mating, laying, laying_hatch, post, comment, like`
- Push 지원 리소스: `pet, weight, feeding, cleaning, memo` (mating/laying/laying_hatch push는 REST API 전용 — 도메인 검증 복잡성)
- `health_memo` 리소스명 → `memo` 로 변경 (클라이언트 업데이트 필요)

### JSONB (Hibernate 6)
hypersistence-utils 없이 Hibernate 6 내장 방식 사용:
```java
@JdbcTypeCode(SqlTypes.JSON)
private Map<String, Object> extraData;
```

### 알림 타입 (v3.2)
`alarm_mst` 대신 `notification_log_dtl.notification_type` 컬럼으로 분기:
- `ROUTINE_ALARM` — 루틴 스케줄 알람
- `COMMUNITY_COMMENT` — 댓글 알림 (referenceId = commentId)
- `COMMUNITY_LIKE` — 좋아요 알림 (referenceId = postId)
- `AI_CONSULTING` — AI 컨설팅 완료 (2차 예정)
- `SYSTEM` — 공지·점검

### 알림 수신 설정 (V4, 2026-08-20)

`user_notification_pref` — **유저당 1행, 종류당 1컬럼**(routine / comment / post_like).
행이 아니라 컬럼인 이유: 이 조회는 알림을 보낼 때마다 도는 경로다.

- **행이 없으면 전부 켜짐.** 처음 하나를 끌 때 lazy 하게 생성한다 → 기존 유저 백필이 필요 없다
- **끈 것은 푸시일 뿐 기록이 아니다.** 억제돼도 `notification_log_dtl` 행은 그대로 쌓여 앱 내
  알림함에 보인다. 상태는 `SKIPPED` — `SENT` 로 두면 발송 통계가 거짓이 되고 `FAILED` 는 장애 알람을 울린다
- **억제 지점은 `NotificationService.save()` 한 곳.** 모든 발송이 여기를 지나므로 다른 데서 검사하지 말 것
- **`SYSTEM`(공지)은 끌 수 없다** — 요청 DTO에 필드 자체가 없다. 끌 수 없는 항목의 필드를 열어두고
  서버가 조용히 무시하면 "껐는데 계속 온다"가 된다. 응답에는 `system: true` 로 내려 앱이 '항상 켜짐'을 표시
- **마케팅의 단일 진실은 `user_agreement_dtl`(법적 원장)이지 이 테이블이 아니다.**
  `NotificationPrefService` 는 `AgreementService.changeOptionalAgreement` 로 위임만 한다. ⛔ 여기에 컬럼을 만들지 말 것
- `UserNotificationPref.allows()` 의 default 는 **true**(보낸다) — 새 타입이 조용히 안 가는 것보다 가는 게 눈에 띈다
- 앱: `/my/notifications` → `NotificationSettingsScreen`. 낙관적 갱신 + 실패 시 롤백.
  OS 알림 권한이 꺼져 있으면 상단 경고 배너(권한 없으면 앱 안 토글이 다 켜져 있어도 알림이 안 와 앱 버그로 보인다)

### 알림함 — 바로가기·삭제 (2026-11-02)

- 앱: `features/notification/presentation/notification_list_screen.dart` (전엔 라우터 안 `ListTile` 목록).
  캔버스 헤더 + 흰 카드 + 종류별 원형 아이콘(토큰 색), 안 읽음은 `brandTintSoft` 바탕 + 점
- 카드 탭 = **읽음 처리만**, **✕ 삭제**, 왼쪽으로 밀어도 삭제. ⋮ = 모두 읽음 · 전체 삭제(**확인 모달 없음**) · 알림 설정.
  삭제·읽음은 낙관적 — `Dismissible` 은 사라진 뒤 같은 키로 다시 그려지면 예외라 서버 응답을 못 기다린다
- 2026-11-03: **'바로가기' 버튼·탭 이동 제거** (사용자: "그냥 읽음처리나 삭제처리만"). 서버 `postId` 는 남겨 둠
- 서버: `PATCH /notifications/read-all`, `DELETE /notifications/{id}`, `DELETE /notifications`(하드 삭제 — 이력일 뿐).
  응답에 **`postId`** — 좋아요는 referenceId 그대로, 댓글은 referenceId 가 comment_id 라 목록 조회 때 한 번에 풀어 준다
  (지운 댓글은 `@SQLRestriction` 으로 빠져 null → 바로가기 숨김)
- ⚠️ 사용자가 지운 알림은 아래 '장애 조사용 90일 보존'에서도 사라진다. 알고 감수한 것

### 알림 로그 수명 (V6, 2026-09-09)

`notification_log_dtl` 은 원래 **지워지는 경로가 하나도 없었다.** 루틴 알람은 유저당 하루 몇 건씩
쌓이므로 이 테이블만 단조 증가한다. 두 갈래로 막는다.

**① 보존기간 정리** — `NotificationRetentionScheduler`, 매일 Seoul 03:30, 기본 90일
(`bitpet.notification.retention-days`, `0` 이하면 꺼짐).

- 앱 알림함이 `findTop50` 이라 보존기간이 지난 행은 **어떤 화면에서도 조회되지 않는다**
- 그런데도 90일이나 두는 건 장애 조사용이다 — "알림이 안 왔다"는 며칠 뒤에 들어오고
  그때 `status`(SENT/SKIPPED/FAILED)와 `error_message` 를 봐야 한다
- 삭제는 `LIMIT` 배치 + **배치마다 독립 트랜잭션**(`NotificationRetentionService.purgeBatch`).
  ⛔ 한 트랜잭션으로 묶지 말 것 — 첫 실행이 수백만 행일 수 있고, 도중에 터지면 지운 것까지 되살아난다
- 03:10 의 고아 개체 정리와 시각을 벌려 뒀다 (둘 다 대량 삭제라 I/O 를 서로 뺏는다)

**② 받을 기기가 없으면 루틴 알람은 행을 만들지 않는다** — `NotificationService.isUndeliverableRoutineAlarm`.

- 판정 기준은 **`device_token_rls` 에 행이 0개**. 앱을 지우면 FCM 이 `UNREGISTERED` 를 주고
  `FcmSender` 가 토큰 행을 지우므로, 결국 0이 된다
- ⛔ **"마지막 로그인 N개월" 같은 임계값을 쓰지 말 것.** Refresh 가 14일 rotation 이라
  `last_login_at` 은 앱을 매일 쓰는 사람도 몇 달째 그대로다. 활동(기록 작성) 기준은 더 나쁘다 —
  겨울 쿨링이면 두세 달 기록이 없는 게 정상이고, **그때가 루틴 알람이 가장 필요한 시점**이다
- **ROUTINE_ALARM 만** 거른다. 루틴 알람은 그 시각에 알리는 게 전부라 지나면 가치가 없지만,
  댓글·좋아요·공지는 "무슨 일이 있었나"의 기록이라 재설치 후에 열어봐도 값어치가 있다
- 알림 설정 OFF(`SKIPPED`)와 **다른 것**이다. 그건 행을 남기고 푸시만 건너뛴다 (볼 사람은 있다)
- ⚠️ 로컬에서 앱을 한 번도 안 띄웠으면 토큰이 없어 루틴 알람이 안 쌓인다.
  "알림이 왜 안 생기지"의 첫 확인 대상 (`log.debug` 로 남는다)

### FCM 푸시 알림
- Firebase 프로젝트: `tailog-bba42` (project_number `326050818454`), Android 패키지 `me.tailog.app`
  - `tailog` 는 전역 선점되어 있어 콘솔이 접미사를 붙였다. 사용자 비노출 값이라 그대로 쓴다.
  - 구 프로젝트 `bit-pet`(`531955989389`)은 개명과 함께 폐기 — 기기 토큰이 프로젝트 스코프라 전부 재등록된다.
- **클라이언트 설정**: `bitpet_app/android/app/google-services.json` + `lib/firebase_options.dart` (둘 다 같은 값 — 하나 바뀌면 같이 갱신)
  - **둘 다 gitignore 됨** (레포가 public이라 API 키 노출 방지) → 새 PC에서 클론하면 이 두 파일이 없어 **빌드 실패**함
  - Firebase Console > 프로젝트 설정 > 내 앱 > `google-services.json` 다운로드 → `bitpet_app/android/app/`에 배치
  - `firebase_options.dart`는 google-services.json 값을 그대로 옮긴 것 (apiKey/appId/messagingSenderId/projectId/storageBucket)
- **서버 자격증명**: `bitpet_server/secrets/firebase-service-account.json` (gitignore 됨)
  - Firebase Console > 프로젝트 설정 > 서비스 계정 > 새 비공개 키 생성
  - 경로 변경은 `BITPET_FCM_CREDENTIALS`, 끄려면 `BITPET_FCM_ENABLED=false`
  - **키가 없으면 푸시만 꺼지고 서버는 정상 기동** — 알림은 `notification_log_dtl`에 계속 쌓이므로 앱 내 알림함은 동작
- **발송 흐름**: `NotificationService.save()` → `FcmSender.send()` → 유저의 `device_token_rls` 토큰 전체로 멀티캐스트
  - `UNREGISTERED`/`INVALID_ARGUMENT` 응답 토큰은 자동 삭제
  - 푸시 실패는 알림 이력을 롤백시키지 않음 (status만 FAILED)
  - data 페이로드: `notificationId, type, petId, routineId, referenceId, petCount`
- **토큰 API**: `POST /api/v1/device-tokens` (upsert) / `DELETE /api/v1/device-tokens?deviceToken=` (로그아웃)
- **앱 측**: `core/push/push_service.dart` — 로그인 성공/앱 시작 시 `initialize()`, 로그아웃 시 `unregisterToken()`
  - 알림 채널 ID `bitpet_default_channel` 은 AndroidManifest·서버 설정·PushService 3곳이 일치해야 함
  - 포그라운드 알림은 OS가 안 띄우므로 `flutter_local_notifications`로 직접 표시
  - 🚨 **MainActivity 에 `FLUTTER_NOTIFICATION_CLICK` intent-filter 필수** (2026-11-13). 서버가 notification 페이로드에 `click_action` 을 실어 보내서,
    받는 액티비티가 없으면 **알림을 눌러도 앱이 열리지 않는다**
  - **루틴 알림 = 일반 푸시 하나** (2026-12-17 사용자 결정). 알람 방식(끌 때까지 반복 + 잠금화면 알람 화면 `RoutineAlarmScreen` + 알림의 '끄기' 버튼 + `USE_FULL_SCREEN_INTENT`)을 통째로 걷어냈다.
    - 이유: 폰을 쓰는 중엔 OS 가 배너를 몇 초 만에 접는다(삼성·Android 15, 전체화면 권한 허용 상태에서도). 배너를 놓친 사람에겐 이유 모를 반복 진동만 남고, 알림창을 내리면 반복이 멈춰 '끄기'도 의미가 없었다
    - 서버는 그대로(`routine_alert_mode` 컬럼·enum, data-only 발송). 앱이 SOUND/VIBRATE 도 채널 `routine_alert_push`(한 번 울림)로 그린다. 알림 설정의 '알림 방식' 칸은 없다. 옛 채널(alarm·silent·sound·vibrate)은 앱 시작 때 지운다
    - 루틴 알림을 누르면 홈. `MainActivity` 는 빈 FlutterActivity — ⛔ showWhenLocked·전체화면을 되살리려면 위 이유부터 다시 볼 것
- **iOS 미구현**: Apple 개발자 계정 + APNs 인증 키 + `GoogleService-Info.plist` 필요. 현재 iOS는 `firebase_options.dart`에서 `UnsupportedError` → main에서 catch되어 푸시 없이 실행

### NFC 태그 이름표 (v2)
- **핵심 원칙**: 태그에는 `https://tailog.me/t/{tagCd}` **URL만** 굽혀 있고, 태그↔개체 연결은 **서버 DB에만** 존재
  - 일반 사용자 경로에서 앱은 태그에 **쓰지 않는다**. **유일한 예외는 관리자 연속 굽기**(2026-11-06):
    마이페이지 > '이름표 굽기 (관리자)' (`/my/tag-writer`, `TagWriterScreen` + `core/nfc/NfcTagWriter`).
    - 코드는 `/admin/tags/issue?count=1` 로 **한 장씩** 받고 1장만 미리 받아 둔다(남는 STOCK 최소화).
      이미 우리 코드가 든 태그는 건너뛴다. **쓰다 실패한 코드는 반쯤 써졌을 수 있어 재사용하지 않고 버린다**
    - ⚠️ iOS 는 태그마다 세션을 닫고 1초 뒤 다시 연다. nfc_manager 3.x 의 `invalidateAfterFirstRead:false` 는
      Dart 콜백을 기다리지 않고 `restartPolling()` 해서 태그 연결이 끊겨 write 가 실패한다
    - 잠금(writeLock)은 선택·기본 꺼짐(되돌릴 수 없음). 메뉴의 '코드만 발급' 은 업체 인코딩용 CSV 를 클립보드로 복사한다
  - 읽기는 두 경로다:
    1. **딥링크** — 앱이 꺼져 있거나 배경일 때. OS가 URL을 열고 `TagResolverScreen` 이 받는다
    2. **앱 내 스캔** — `core/nfc/NfcPetScanSheet`. `nfc_manager`(3.x) 로 NDEF(URL)만 읽는다. **UID는 쓰지 않는다**
  - ⚠️ **v1의 "앱은 NFC를 읽지 않는다 → `nfc_manager` 불필요"는 폐기됐다.** 뒤집은 이유는 읽기가 아니라 **선점**이다.
    앱이 떠 있는 상태에서 태그를 탭하면 App Link 인텐트가 발동해 현재 화면이 개체 상세로 갈아엎힌다
    (부모 개체를 고르던 중에 그 개체 상세로 튕겨나간다). `NfcManager.startSession` 은 Android 에서
    `enableReaderMode` 를 켜므로 그동안 인텐트가 우리 콜백으로 대신 들어온다.
    **시트를 닫을 때 `stop()` 을 빠뜨리면 리더 모드가 살아남아 딥링크가 통째로 죽는다** — `dispose` 에서 반드시 해제
  - URL 파싱은 관대하게: `core/nfc/tag_url.dart`. 호스트 접미 일치(`www.`·서브도메인) + `/t/{code}` 세그먼트에서 코드만 뽑아 **대문자 정규화**.
    우리 호스트가 아니면 '**tailog 이름표가 아닙니다**' 안내
- `tag_cd` = **Crockford Base32 랜덤 6자** (`TagCodeGenerator`, `0123456789ABCDEFGHJKMNPQRSTVWXYZ` — I/L/O/U 제외).
  **일련번호와 완전히 다른 체계, 절대 순차 금지** (순차면 남의 태그 주소를 추측 가능)
  - V52 이전은 `BP` + 랜덤 4자였다. 고정 접두사가 경우의 수를 32⁴(105만)로 묶어버려 접두사를 떼고 6자 전부 랜덤(32⁶ ≈ 10.7억)으로 넓혔다
  - **생성기 POOL 과 DB `ck_nfc_tag_mst_cd_format` 은 같은 집합이어야 한다.** 구 POOL 은 L/U 를 허용했으므로 V52 는 위반 행이 있으면 코드를 찍어주고 멈춘다
  - 조회 시 서버가 `toUpperCase()` 정규화 후 처리하고, DB 도 `ck_nfc_tag_mst_cd_upper` 로 소문자 행을 막는다 (정규화가 빠지면 PK 가 갈라져 같은 태그가 두 행이 됨)
- ⛔ **태그별 기본 동작(`default_action_cd`)은 V52에서 제거됐다 — 되살리지 말 것.**
  축이 잘못된 설계였다. 작업 종류는 태그가 아니라 **그날의 작업**에 종속된다 (급여일엔 전부 급여, 체중 재는 날엔 전부 체중).
  태그마다 동작을 고정해두면 오히려 방해가 된다. 스캔하면 개체 상세로만 들어간다
- **태그 생애주기** `nfc_tag_mst.status` (V51): `STOCK`(미판매) → `SOLD`(판매·미연결) → `BOUND`(연결됨) / `REVOKED`(분실·복제로 영구 차단)
  - `unlink()` 는 `STOCK` 이 아니라 **`SOLD`** 로 되돌린다 — 이미 유저 손에 넘어간 태그다
  - `chip_type` 기본 `NTAG203` — **패스워드 보호 불가 세대라 락 미적용 출고**. `batch_no` 는 불량 회수 단위
  - **REVOKED 는 404 가 아니라 `TagStatus.REVOKED`** 로 내려 "사용 중지된 태그" 안내를 띄운다 (실재하는 코드와 위조 코드를 구분). 연결 시도는 `TAG_REVOKED` 410
  - 어드민 회수: `POST /admin/tags/revoke?tagCds=`, `POST /admin/tags/revoke-batch?batchNo=` (되살리는 API 는 없음)
- **스캔 횟수는 서버에 쌓지 않는다** (V51에서 `scan_cnt`/`last_scan_at` 제거) — 스캔마다 UPDATE 가 도는 구조였다. 사용률은 클라이언트 애널리틱스 이벤트로 본다
- **테이블 분리**: `pet_mst`의 컬럼이 아니라 `nfc_tag_mst` 별도 테이블 — 재사용·해제·분실 처리가 깔끔
  - `unlink()`는 `pet_id`/`user_id`만 비우고 **`linked_at`은 남긴다** → "판매됐지만 미연결(온보딩 이탈)" 재고 쿼리가 가능해짐
  - 재고 쿼리: 미판매 = `pet_id IS NULL AND linked_at IS NULL` / 판매·미연결 = `pet_id IS NULL AND linked_at IS NOT NULL`
- **API** (`io.bitpet.nfc`) — 스캔·바인딩은 `/api/v1/nfc`, 태그 관리는 구 `/api/v1/tags`:
  - `GET /api/v1/nfc/tags/{tagCd}/resolve` → `NfcScanResponse{status, tagCd, pet}`. 상태 + **개체 카드**(`PetCardResponse`)를 한 번에.
    개체 상세를 다시 부르면 남의 개체에서 403 이 나기 때문에 카드를 여기서 같이 내린다
  - `POST /api/v1/nfc/bindings {tagCd, petId, rebind}` — **사육자(OWNER/KEEPER)면 붙일 수 있다** (`assertKeeper`).
    이름표는 개체 이름이 새겨진 채 팔려서 어느 개체용인지가 실물에 이미 박혀 있다 → 붙이는 데 소유권 판단이 필요 없고,
    같이 키우는 사람이 이름표를 샀는데 못 붙이는 쪽이 이상하다. 해제·이력 조회도 같은 기준
    ⛔ `pet_mst.user_id` 로 판정하지 말 것 (표시용 비정규화 값이고 고아 개체에선 null 이 된다)
    ⛔ 태그 권한을 `tag.user_id`(붙인 본인)만으로 보지 말 것 — 공동사육자가 붙인 이름표를 소유자가 못 떼게 된다.
    `assertCanManage` 는 "붙인 본인 **또는** 현재 붙어 있는 개체의 사육자"를 본다 (미연결 재고 태그는 개체가 없으므로 전자가 필요)
  - 구 경로는 태그 관리 화면이 계속 쓴다: `GET /api/v1/tags/{tagCd}`, `POST /{tagCd}/link`(**deprecated** — `bind`로 위임), `DELETE /{tagCd}/link`, `GET /tags/my`
- **남의 개체 스캔 시 필드 축소는 서버가 한다.** `PetCardResponse` 자체가 "남에게 보여도 되는 전부"(이름·종·모프·성별·해칭일)라
  사육기록·체중·커뮤니티 활동은 애초에 담기지 않고, `owner` 는 OWNED_BY_OTHER 에서 **null 로 비워 내보낸다**.
  ⛔ 클라이언트 숨김 처리로 대체하지 말 것 — 숨김은 응답을 까 보면 무너진다 (`NfcScanBindIntegrationTest` 가 이걸 검증한다)
- **남의 개체 이름표 → 프로필(히어로 + 최근 체중)** (2026-11-20): `GET /api/v1/nfc/tags/{tagCd}/profile` → `NfcPetProfileResponse{pet: PetCard, latestWeightG}`.
  **비공개 개체도 연다** — 실물 이름표 코드가 있어야 닿는 경로라서다. 연결된 개체가 없으면(미연결·차단·삭제·고아) 404.
  갤러리는 넣었다가 뺐다(사용자 결정 2026-11-20) — 대표사진 한 장만. 체중은 **최신 값 하나**만 (사용자 요청 2026-11-20, PetCard 가 아니라 이 응답에만 — PetCard 는 가계도에도 나간다). ⛔ 갤러리·기록·체중 이력·메모를 더하지 말 것. 소유자는 스캔과 같은 규칙(사육자에게만)
  - 앱: `TagResolverScreen` 의 OWNED_BY_OTHER 가 `NfcPetProfileView` 를 그린다 (`PetHeroCard.card` + 밴드에 걸친 최근 체중 칸).
    프로필을 못 받으면 예전 '이미 등록된 이름표' 안내로 떨어진다
- **개체 메모(`pet_mst.description`) 노출** (2026-12-16 사용자 요청 — 적어도 어디에도 안 보여 의미가 없었다): 내 개체 정보 카드 맨 아래 · 남의 **공개** 개체(앱 이름표/공개 화면) · 웹 `/t`·`/p` 페이지에 '메모' 칸.
  `PetCardResponse.description` 은 **사육자이거나 공개 개체일 때만** 채운다. ⚠️ 이름표 경로는 비공개 개체도 열리지만 **비공개면 메모는 빠진다** (`TagLandingPet.description` 도 같은 규칙). 앱 공용 위젯 `PetMemoBlock`, 비면 칸 자체가 없다
- **비공개 개체 일련번호는 남에게 안 보낸다** (2026-12-16): `PetCardResponse.serialNo` 가 사육자·공개 개체가 아니면 null — 이름표 히어로의 일련번호 칩·가계도 바텀시트 어디에도 안 뜬다
- **재연결(rebind)은 확인을 강제한다**: 내 다른 개체에 붙어 있는 태그면 409 `TAG_REBIND_CONFIRM_REQUIRED`(어느 개체인지 메시지에 담김)
  → 앱이 확인 다이얼로그를 띄우고 `rebind=true` 로 재요청. 남의 개체에 붙은 태그는 409 `TAG_ALREADY_LINKED` — 확인으로 넘길 수 없다
  - ℹ️ **rebind 는 "이름표를 다른 개체로 옮기는 기능"이 아니다.** 이름이 각인돼 있어 실제 이동은 성립하지 않는다.
    실사용은 **잘못 붙인 걸 되돌리는 것**(각인은 '레오'인데 목록에서 옆 개체를 눌러버림) 하나뿐이므로, 막지 말고 확인만 받는다
- **연결 이력** `nfc_tag_bind_hst` (V55, append-only): BIND/REBIND/UNBIND/REVOKE. 실물 태그는 손을 옮겨 다니고
  "내 태그를 가로챘다"는 신고는 현재 상태만으로 판정할 수 없다. 개체 물리 삭제·차단으로 끊긴 것도 `actor_id = NULL` 로 남긴다
  - 어드민: `POST /api/v1/admin/tags/issue?count=&chipType=&batchNo=` (재고 발급), `GET /api/v1/admin/tags/stats` (unsold/linked/released/revoked),
    `POST /api/v1/admin/tags/bindings?tagCd=&petId=` (**출고 전 사전 연결** — 사육자 검증 없음. 태그 소유자는 어드민이 아니라 **개체의 소유자**로 달고, 이력 `actor_id` 에 어드민을 남긴다)
- 🚨 **`/api/v1/admin/**` 은 URL 로 보호되지 않는다.** `SecurityConfig` 는 `publicPaths` 외 전부 `anyRequest().authenticated()` 뿐이라
  **로그인만 하면 아무나 도달한다.** 어드민 컨트롤러는 메서드마다 `AdminGuard.assertAdmin(principal.userId())` 를 직접 호출할 것
  (`admin_role_rls` 조회. JWT role 클레임은 발급 시점 스냅샷이라 권한 회수가 즉시 반영되지 않으므로 쓰지 않는다).
  ⛔ 새 어드민 엔드포인트를 추가하면서 가드를 빠뜨리지 말 것 — 태그 영구 차단처럼 되돌릴 수 없는 동작이 열려 있다
- **딥링크 공개 경로** (`public-paths`): `/.well-known/**`, `/t/**`
  - `AssetLinksController` — 지문 미설정 시 **404 반환** (지문 없는 파일은 autoVerify를 조용히 실패시켜 링크가 브라우저로 샌다)
  - `TagLandingController` — 미설치·비로그인용 랜딩. 모르는 코드도 404 대신 일반 랜딩
    - 노출: 이름·종·모프·성별·대표사진 + **주인 닉네임** + **마지막 기록의 종류·시점**(급여 · 2일 전)
    - ⛔ **기록의 '내용'은 절대 넣지 말 것** — 체중 값, 급여 품목, 메모 본문. 종류와 시점까지가 한계다.
      코드만 알면 로그인 없이 열리는 공개 URL 이라 "돌봐지고 있다"는 사실까지만 보여준다
    - 주인 닉네임은 가계도와 **같은 규칙**(`show_nickname_in_pedigree`) — false 면 '비공개'.
      거기서 숨긴 사람이 이름표에서 드러나면 설정의 의미가 없다. 소유자 판정은 `pet_keeper_rls`(OWNER)
    - 합사·산란은 제외 — 번식 활동은 공개 이름표에 띄울 성질이 아니다
    - **부모는 이름만**(`TagLandingParent`). 가계도 부모 등록은 상대 승인이 없는 구조라 부모 칸엔
      **남의 개체가 들어올 수 있고**, 그 주인은 이 이름표에 동의한 적이 없다.
      모프는 ① 부모가 공개 개체(`private_yn='N'`) 이거나 ② 부모의 주인이 이 개체의 주인과 같을 때만 붙인다.
      ⛔ 부모의 사진·성별·주인·일련번호는 넣지 말 것. 고아 개체는 이름을 남긴다(익명화 보존의 목적이 혈통 식별)
    - 설치 유도는 **맨 아래 한 줄뿐**. 버튼으로 키우지 말 것 (광고로 보이는 순간 이름표의 신뢰가 깎인다)
- 🚨 **assetlinks.json 최대 함정**: AAB 업로드 시 Google이 **재서명**하므로 업로드 키 지문이 아니라
  **Play 앱 서명 키 지문**(Play Console > 설정 > 앱 서명, 업로드 후에만 보임)이 필요. 로컬 빌드 테스트를 위해 **둘 다** 넣을 것
  - **CI APK 는 레포의 `ci-debug.keystore` 로 서명된다** (SHA256 `4A:98:EA:83:…:F5:A3:F8`). 이 지문도 `BITPET_ANDROID_SHA256` 에
    콤마로 넣어야 CI APK 로 태그를 찍었을 때 앱이 열린다 — 빠지면 앱이 떠 있어도 브라우저 랜딩으로 간다 (2026-11-12 실제 증상).
    지문을 고친 뒤엔 앱을 **재설치**해야 안드로이드가 다시 검증한다
  - 설정: `bitpet.deeplink.*` (`BITPET_ANDROID_SHA256` 등 환경변수)
- **앱 측**: `features/nfc/`
  - AndroidManifest — `autoVerify="true"` intent-filter (`https` / `tailog.me` / pathPrefix `/t/`) + `flutter_deeplinking_enabled` 메타데이터
  - 🚨 **`NDEF_DISCOVERED` intent-filter 가 필수.** 태그를 폰에 대면 NFC 디스패처가 보내는 건 VIEW 가 아니라 NDEF_DISCOVERED 다.
    받는 앱이 없으면 BROWSABLE 없는 VIEW 로 폴백하는데, 이건 App Links 검증을 타지 않아 assetlinks 가 맞아도 브라우저가 열린다 (2026-11-12 실제 증상)
    - ⚠️ 콜드 스타트: 앱이 꺼진 상태의 첫 링크는 go_router 초기화보다 먼저 도착 → 위 메타데이터 없으면 **홈으로 빠진다**. 반드시 앱 완전 종료 상태로 실기기 테스트
  - `/t/:tagCd` → `TagResolverScreen` (경유 화면, ShellRoute 바깥). status로 분기, 로그아웃 상태면 `PendingTagLink`에 담아두고 로그인 후 복귀
  - 개체 진입은 `context.go('/home')` → `context.push('/pets/:id')` — 홈을 스택 하단에 깔지 않으면 뒤로가기 한 번에 앱이 종료됨
  - 태그 스캔은 **기록 시트를 자동으로 열지 않는다** (V52). `?openRecord=feed|scale` 자동 오픈 자체는 `PetDetailScreen`에 남아 있지만 태그 경로에서는 쓰지 않는다
  - 마이페이지 > 이름표 관리(`/my/tags`) — 연결 해제만 (양도 시 원 소유자가 해제 → 새 주인이 재연결). 목록 캡션에 `사용 중지됨`/`chip_type` 표시
- **제작·출고**: 랜덤 코드 100개 발급(`/admin/tags/issue`, 배치번호 함께) → 칩(현재 입고분 **NTAG203**)에 URL 굽기 → 재고.
  주문이 들어오면 각인 이름을 받아 **PETG**(PLA는 사육장 열·습도에 변형) 3D 프린팅 → 재고 태그 하나를 부착.
  **이때 어느 개체용인지가 이미 정해지므로**(각인 이름 = 그 개체) `POST /admin/tags/bindings` 로 **출고 전에 붙여서 내보낸다**. 고객은 받아서 찍기만 하면 된다
  - 앱에서 고객이 직접 붙이는 경로(`POST /api/v1/nfc/bindings`)도 계속 유지한다 — 미연결로 나간 재고와 사전 연결 실패분 대비
- **v1.1+**: 양도 플로우, 사육장 단위 태그, iOS Universal Links (제품 라인업은 각인·외형으로만 구분 — 태그 데이터는 1종)

### 개체 권한 경계 — OWNER / KEEPER (2026-08-09 확정)

판정의 단일 소스는 `pet_keeper_rls` (`PetKeeperService`). ⛔ `pet_mst.user_id` 로 판정하지 말 것 —
표시용 비정규화 값이고 고아 개체에선 null 이 된다.

| | 범위 |
|---|---|
| `assertKeeper` (OWNER + KEEPER) | 기록·조회·루틴 / 프로필 수정·대표사진·`privateYn` / **이별 표시·취소** / **가계도 부모 연결·해제** / NFC 이름표 부착·해제 |
| `assertOwner` (OWNER 전용) | 개체 삭제·벌크 삭제 / 공유 초대·해제 / 입분양(소유권 이전) |

**기준은 "되돌릴 수 있는가 / 소유권이 움직이는가"** 이지 중요도가 아니다.

**보낸 공유 초대함** (2026-12-16 사용자 지적 — 받은 초대함만 있고 보낸 초대는 개체 화면마다 들어가야 보였다):
마이 > 공유 관리 > '보낸 공유 초대'(`/share/sent`, `ShareInboxScreen(sent: true)` — 받은 초대함과 같은 배치 카드, 배지는 '분양').
서버 `GET /pets/share/invitations/sent/batches`(내가 보낸 PENDING, 만료는 EXPIRED 로 넘기고 뺀다) ·
`POST /pets/share/batches/{batchId}/cancel`(보낸 사람의 PENDING 만, 없으면 `SHARE_INVITATION_NOT_FOUND`). 취소 후 `petSentInvitationsProvider` 도 갱신

두 역할은 실질적으로 공동 사육자이고 **대부분 가족**이라, 일상 동작을 소유자에게 묶어두면 함께
키우는 쪽이 계속 막힌다. 동시에 **사장-직원처럼 수직 관계**일 수도 있으므로 되돌릴 수 없거나
개체가 남에게 넘어가는 동작만 소유자에게 남긴다. 그 사이 것들은 전부 반대 동작이 있다
(이별↔이별 취소, 관계 등록↔해제).

- **이별(폐사)이 KEEPER 인 이유**: 소유권 판단이 아니라 **일어난 사실의 기록**이고, 그 사실을 먼저
  아는 사람이 소유자라는 보장이 없다. 소유자 계정을 기다리면 기록 시점이 어긋난다
- **가계도**: 판정 축이 **'자식 쪽'**이라는 게 핵심이고 OWNER냐 KEEPER냐가 아니다. 부모 쪽 소유자에게
  권한을 주면 그게 곧 차단 절차가 되어 '승인 없음' 원칙이 깨진다 (아래 V53 항목)
- **`privateYn` 은 KEEPER 유지** — 되돌릴 수 있고 소유권과 무관. 폼의 한 필드라 분리하지 않는다
  (2026-08-07 미결이었던 항목, 여기서 닫힘)
- ⚠️ **REST 와 sync push 의 경계는 반드시 같아야 한다.** `SyncService` 의 pet upsert 가 `assertOwner`
  로 남아 있어 "REST 로는 이름이 고쳐지는데 오프라인 동기화만 403" 이던 불일치가 있었다
- **역할 세분화(STAFF 등)는 실제 수직 관계 사용자가 생긴 뒤에** 한다. `PetKeeperRole` enum 에 값을
  더하는 쪽이, 열어둔 권한을 나중에 회수하는 것보다 싸다

### 운영자 권한 — SUPER_ADMIN / MODERATOR (2026-09-09)

**개체 권한(OWNER/KEEPER)과 완전히 다른 축이다.** 전자는 "이 개체에 대해" 무엇을 할 수 있나이고,
후자는 "서비스 전체에 대해"다. 서로를 대체하지 않는다 — 어떤 개체의 OWNER 라고 공지를 쓸 수 없고,
SUPER_ADMIN 이라고 남의 개체 기록을 고칠 수 없다.

- 저장소는 `admin_role_rls` (user_id, role) — **유니크가 (user_id, role) 이라 한 사람이 여러 등급을 가진다**
- 판정은 `AdminGuard`. `assertAdmin`(등급 무관) / `assertRole(userId, AdminRole.X)`(특정 등급) / `rolesOf`
- ⛔ **등급을 포함 관계로 보지 말 것.** SUPER_ADMIN 이 MODERATOR 를 자동으로 갖지 않는다.
  둘 다 주려면 행을 2개 넣는다. 코드에 상하 관계를 박으면 "MODERATOR 만 되고 SUPER_ADMIN 은 안 되는
  동작"이 생겼을 때 되돌릴 수 없다
- **확장은 두 단계**: `AdminRole` enum 에 상수 추가 → 마이그레이션으로 `ck_admin_role_rls_role` CHECK 를
  **넓힌다**. 넓히는 방향이라 무중단 배포 중에도 안전하다(구버전은 모르는 값을 안 쓸 뿐).
  반대로 좁히는 건 2회 배포로 나눠야 한다
- `/api/v1/auth/me` 응답의 `adminRoles`(문자열 배열, 일반 유저는 `[]`)는 **앱이 버튼을 켤지 정하는 용도만**.
  실제 차단은 매 요청 서버가 DB로 다시 본다. ⛔ 다른 응답(게시글 작성자 등)에 붙이지 말 것 —
  누가 운영자인지가 전체 사용자에게 노출된다

**공지사항 (V5)**: 별도 테이블이 아니라 `post_category_cd` 의 `NOTICE` 카테고리 하나다.
목록·상세·신고가 전부 같아서 테이블을 나누면 모든 경로를 두 벌 만들게 된다.

- **SUPER_ADMIN·MODERATOR 둘 다 작성 가능**(`PostService.verifyNoticePermission` → `AdminGuard.assertAnyRole`)
- ⛔ **여기에 `assertAdmin`(등급 무관)을 쓰지 말 것.** 등급을 나열하는 이유는 나중에 등급이 추가될 때
  그 등급이 공지 권한을 **조용히 물려받지 않게** 하기 위해서다. 새 등급을 만드는 시점에 다시 판단하게 만든다
- **생성뿐 아니라 수정에서도 검사한다.** 안 하면 "자유게시판에 쓴 뒤 카테고리만 공지로 변경"이 우회로가 된다
- ⛔ **카테고리 id(5)로 판정하지 말 것 — `code == 'NOTICE'` 로 본다.** id 는 DB 마다 갈릴 수 있어
  박아두면 "개발에선 되는데 운영에선 아무나 공지를 쓴다"가 된다
- 공지는 작성 즉시 `pinned` 로 만든다 (고정 API 를 따로 부르게 두면 그 사이 묻히고, 잊으면 영영 안 고정된다)

### 커뮤니티 신고 / 차단 (V11, 2026-09-17)

아동·청소년이 쓰는 UGC 앱의 최소선이자 Play 심사 요건. **신고와 차단은 사용자가 따로 고른다.**

- **신고하면 차단도 된다. 차단하면 차단만 된다.** 신고한 글이 계속 눈앞에 보이면 신고한 의미가
  없고, 반대로 "이 사람 글이 내 눈에 안 보이면 좋겠다"는 "규칙을 어겼으니 조치해달라"와 다른 요청이다
- ⛔ **신고 취소 API 를 만들지 말 것.** 접수된 사건의 이력이라 지우면 "몇 번 신고당했는지"가 사라진다.
  마음이 바뀐 사용자는 **차단만 해제**하면 된다 (`DELETE /api/v1/blocks/{userId}`)
- ⛔ **누적 신고 수로 자동 블라인드하지 말 것.** 여럿이 몰려가면 멀쩡한 글이 사라지는 조리돌림
  도구가 된다. `reportCount` 는 운영자 큐의 우선순위 신호까지다
- **차단은 양방향으로 가린다** (`UserBlockRlsRepository.findRelatedUserIds`). 단방향이면 차단당한
  쪽이 상대 글에 계속 댓글을 달 수 있어 차단이 괴롭힘을 막지 못한다
- ⛔ **차단 사실을 상대에게 알리지 말 것.** 에러도 방향 구분 없이 `POST_BLOCKED` 하나
  ("내가 차단함"/"차단당함"을 구분하면 그게 보복의 신호가 된다). 목록에선 그냥 조용히 빠진다
- **목록에서 빼는 것만으로 부족하다** — 알림·딥링크로 직접 들어오는 경로가 남아서
  `getPost`/`createComment`/`toggleLike`/`listComments` 가 각각 `assertNotBlocked` 를 거친다
- ⚠️ `findAllOrderedExcluding`/`findByCategoryOrderedExcluding` 는 **정렬이 필터 없는 버전과
  완전히 같아야 한다**. 차단 유무로 피드 순서가 달라지면 사용자가 눈치챈다.
  JPQL `NOT IN (:list)` 는 빈 리스트에서 터지므로 `hiddenUserIds()` 가 비면 필터 없는 쿼리로 분기
- **블라인드는 삭제가 아니다.** `blinded_at`/`blinded_by` 는 `deleted_at` 과 **별개 컬럼**이다 —
  삭제는 작성자가, 블라인드는 운영자가 한 일이라 분쟁 시 원문이 남아야 한다.
  내용은 지우지 않고 **응답 DTO 의 `of()` 안에서만 치환**한다 (`BlindMask`).
  ⛔ 서비스에서 엔티티 내용을 바꾸지 말 것 — 그대로 영속화돼 원문이 사라진다
  - `@SQLRestriction` 은 `deleted_at` 만 보므로 **블라인드 행은 조회에 계속 잡힌다**(의도된 것).
    블라인드된 댓글은 자리를 남긴다 — 대댓글이 달려 있으면 부모가 사라질 때 대화가 통째로 무너진다
- **운영자 큐**: `GET/POST /api/v1/admin/reports/**`. 🚨 URL 로 보호되지 않으므로
  메서드마다 `adminGuard.assertAnyRole(SUPER_ADMIN, MODERATOR)` 를 직접 호출한다
- **`SUSPEND` = 커뮤니티 정지 (V5 `user_suspension_dtl`, 2026-11-24)**. 막는 건 **커뮤니티 쓰기뿐**(글·댓글·좋아요·사진·신고) —
  개체 기록·루틴은 그대로 (사용자 결정). 기간 1일/7일/30일/영구(`SuspensionDuration`), `RESOLVED` 일 때만, 기간 필수(없으면 400).
  신고된 글·댓글도 **같이 가린다**(이미 지워졌으면 건너뛰고 정지만).
  - 판정은 `SuspensionService.assertNotSuspended` → 403 `COMMUNITY_SUSPENDED`(메시지에 언제까지인지). **만료는 행의 `ends_at` 으로 계산** — 풀어 주는 배치 없음
  - 해제 `POST /admin/suspensions/{id}/release` 는 정지만 푼다. 가린 글은 `POST /admin/reports/{id}/unblind` 로 따로 되돌린다
- 만 14세 미만 가입은 이것이 붙은 뒤 V12 에서 처리했다 (아래 '만 14세 미만 아동 계정' 항목)

**앱 쪽 (`features/community`)**
- `presentation/report_actions.dart` 가 신고·차단 진입점의 **단일 지점**이다.
  게시글·댓글 어디서 열든 같은 두 줄(`신고하기` / `차단하기`)이 나온다 — 새 화면에서 직접 시트를 짜지 말 것
- 신고 사유 라벨은 `GET /reports/reasons` 로 받는다. **앱에 박아두면 사유를 늘릴 때마다 스토어 심사를 기다려야 한다**
- `post_detail_screen._showMenu` 는 `authStateProvider.id == post.userId` 로 갈린다 —
  내 글이면 수정/삭제, 남의 글이면 신고/차단. ⚠️ 예전엔 소유자 판정 없이 수정/삭제를 보여줬다(서버는 403 이었지만 화면이 거짓말을 했다)
- 차단 목록은 `/my/blocks`. **내가 차단한 사람만** 보여준다 — "나를 차단한 사람"은 만들지 말 것
- `Post.isBlinded`/`PostComment.isBlinded` (서버 키는 `blinded`) 는 문구를 가리는 용도가 **아니다**
  — 치환은 서버가 이미 했다. 앱은 회색 이탤릭 표시 + 좋아요·신고 버튼을 접는 데만 쓴다

### 만 14세 미만 아동 계정 — 보호자 동의 + 어린이 게시판 (V12, 2026-09-17)

만 14세 미만은 **직접 가입할 수 없다.** 보호자가 먼저 가입한 뒤 마이페이지 > 자녀 계정에서
만들어 준다 (`POST /api/v1/guardian/children`). 동의를 누르는 사람과 동의 주체가 같은 자리에
있어야 하기 때문 — 보호자 이메일로 링크를 보내는 방식은 아이가 아무 주소나 적어도 통과한다.

- `user_mst.birth_date`(NULL = 성인) + `guardian_user_id`(`ON DELETE RESTRICT`, 자기참조 금지 CHECK).
  **`isChild` 는 저장하지 않고 조회 시점에 계산한다** — 생일이 지나면 그날부터 일반 회원이어야 하는데
  저장해두면 그 전환이 영영 일어나지 않는다
- **동의 항목 집합이 성인과 다르다.** `AgreementType.Scope{ALL, ADULT_ONLY, CHILD_ONLY}` 로 나뉘고
  `forSignup()`(CHILD_ONLY 제외) / `forChildSignup()`(ADULT_ONLY 제외) 두 집합이 있다.
  ⛔ **`values()` 를 그대로 순회하지 말 것** — GUARDIAN 이 성인 가입에 필수로 끼어 전원 가입 실패가 된다
  - `AGE_14` 는 자녀에게 남기지 않는다. '만 14세 이상이다'라는 확인인데 이 계정은 그 반대라 **기록 자체가 거짓**이 된다.
    그 자리를 `GUARDIAN`(source `GUARDIAN_CONSENT`)이 대신한다. 행의 `user_id` 는 **동의 대상인 자녀**이고,
    누가 눌렀는지는 `guardian_user_id` 를 따라가면 나온다
- **보호자는 자녀가 남아 있으면 탈퇴할 수 없다** (`GUARDIAN_HAS_CHILDREN`). 우리 탈퇴는 소프트 삭제라
  DB 의 RESTRICT 가 안 걸려서, 막지 않으면 '법정대리인 없는 아동 계정'이 남는다.
  ⛔ **자녀를 같이 지우는 쪽으로 바꾸지 말 것** — 아이 계정과 기록이 부모의 버튼 하나로 사라지고 아이는 관여하지 못한다
- ⛔ **'자녀 계정으로 로그인' 같은 대리 진입을 만들지 말 것.** 아이 계정으로 쓴 글의 작성자가 누구인지 답할 수 없게 된다.
  '자녀 활동 보기'는 보류했다 (2026-11-06). 만들게 되면 **아이 본인 글 본문만**, 댓글은 빼야 한다
  (다른 아이들 댓글이 어른에게 보이게 된다)
- **만 14세가 되면 보호자 연결이 해제된다 (V23 `guardian_released_at`, 2026-11-06).**
  `UserMst.isUnderGuardian()` 이 나이를 매번 계산하므로 생일 당일부터 보호자 권한(목록·삭제·탈퇴 차단)이 사라진다.
  `GuardianReleaseScheduler`(매일 Seoul 09:00)는 해제 시각을 찍고 **보호자에게 알림을 한 번** 보낸다
  - ⛔ `guardian_user_id` 를 NULL 로 지우지 말 것 — 법정대리인 동의 기록의 근거다. 해제 여부는 `guardian_released_at` 으로만 본다
  - 자녀 목록·자녀 수 제한·보호자 탈퇴 차단은 모두 `findChildrenUnderGuardian` 하나를 쓴다. 기준이 갈라지면
    "목록엔 없는데 탈퇴는 막힌다"가 된다
  - 알림은 해제 트랜잭션 **커밋 뒤에** 보낸다 (롤백돼도 알림이 나가 다음 날 중복되는 걸 막는다)
- `MAX_CHILDREN = 5` — 보호자 한 명이 계정을 무한히 찍어내는 통로가 되지 않게.
  자녀 이메일도 가입과 같은 코드 인증을 거친다 (2026-11-25). 생년월일은 앱이 만 14세 미만 + 어제까지만 고르게 한다 (서버 `@Past`)
- 남의 자녀 조회는 403 이 아니라 **404**(`CHILD_NOT_FOUND`) — 403 이면 "그 id 가 누군가의 자녀"라는 사실이 샌다
- 자녀 삭제는 `AuthService.withdraw` 를 그대로 탄다 (개체·기록·사진 정리가 전부 거기 있다)
- **내 개체 전체 공유** (2026-11-18): `POST /guardian/children/{id}/share-all-pets` → 보호자 소유(삭제 안 된) 개체를 자녀에게 KEEPER 로 **초대·수락 없이** 바로 붙인다.
  이미 공유된 건 건너뛰어 여러 번 눌러도 새 개체만 붙는다(응답 = 새로 붙은 수). 자동 공유·자녀→보호자 방향은 없다 (사용자 결정). 만 14세 알림 본문은 일반 회원 전환 + 게시판 변화만 (비밀번호 안내 없음)

**어린이 게시판 (`post_category_cd.code = 'KIDS'`)** — 판정은 `KidsBoardPolicy` 한 곳.

- **아동은 일반 게시판을 읽을 수 있지만 글·댓글·좋아요는 KIDS 에서만** (`CHILD_BOARD_ONLY`)
- **성인은 KIDS 를 읽지도 못한다** (`KIDS_BOARD_FORBIDDEN`). ⛔ "읽기만 되게" 로 완화하지 말 것 —
  읽을 수 있으면 그 자체가 아동에게 접근하는 통로다. 카테고리 목록에서도 빠지고 전체 피드에서도 빠진다
- **예외는 운영자의 읽기뿐. 운영자도 쓰지 못한다** — 쓰기를 열면 "글쓴이 전원이 아동"이라는 이 게시판의
  안전 전제가 깨진다. 전체 피드에서는 운영자에게도 KIDS 글이 섞이지 않는다
  - 앱의 **KIDS 탭은 아동에게만** 보인다(`visibleCategoriesProvider`, 2026-10-16). 운영자도 탭으로는 못 들어가고
    신고 큐에서 글로 직접 들어갈 때만 읽는다. 서버 `visibleCategories` 는 운영자에게 KIDS 를 계속 내린다 —
    `categoriesProvider` 가 그 목록으로 신고된 KIDS 글의 카테고리 라벨을 푼다
- 앱 글 상세: 아동이 **일반 게시판 글**을 열면 좋아요·댓글 입력바를 숨기고 안내 한 줄로 바꾼다
  (`post_detail_screen` `readOnly`). 누른 뒤 서버가 거절하면 쓴 댓글을 버리게 된다
- 목록에서 빼는 것만으로 부족하다(신고/차단과 같은 이유) — `getPost`/`listComments`/`createComment`/`toggleLike`
  가 각각 `assertCanRead`/`assertCanWrite` 를 거친다. `updatePost` 도 검사한다(카테고리 변경 우회로 차단)
- ⛔ **카테고리 id(6)로 판정하지 말 것 — `code == 'KIDS'`** (NOTICE 와 같은 이유)
- ⚠️ KIDS 제외 쿼리(`findAllOrderedExcludingCategory*`)는 **정렬이 제외 없는 버전과 한 글자도 다르면 안 된다**
- 앱: `features/guardian/`(목록 `/my/children` + 생성 폼), 약관 전문은 `guardianConsentDocument`.
  ⚠️ 이 문서는 `legalDocuments` 목록에 **의도적으로 넣지 않았다** — 일반 가입 3단계에 뜨면 안 된다
- `/auth/me` 응답의 `isChild` 는 **화면 안내용**(자녀 계정 메뉴 숨김 등). 실제 차단은 서버가 매 요청 판정한다

**커뮤니티 허용 스위치 (V2, 2026-11-10, Play 가족 정책)** — 자녀 계정은 보호자가 켜기 전엔 커뮤니티를 **읽지도 쓰지도** 못한다.
- `user_mst.community_enabled` 기본 false. 판정은 `UserMst.isCommunityAllowed()` = `communityEnabled || !isChild()` — 성인·만 14세가 지난 계정은 항상 허용
- 서버 `KidsBoardPolicy.assertCommunityAllowed` → 403 `CHILD_COMMUNITY_DISABLED`. `assertCanRead/Write`·`visibleCategories`·`excludedCategoryIdFor` 맨 앞 +
  `PostService` 의 사진 presign/등록·댓글 수정. **자기 글·댓글 삭제와 '내 글'은 꺼져도 된다** (지울 권리는 남긴다). 끈다고 기존 글을 지우지 않는다
- 보호자: 자녀 생성 폼 스위치(`communityEnabled`) + 목록의 자녀별 토글 → `PATCH /guardian/children/{id}/community {enabled}` (남의 자녀 404)
- 응답: `/auth/me` 의 `communityAllowed`(계산값), `ChildResponse.communityEnabled`(저장값)
- 앱: 꺼져 있으면 커뮤니티 탭이 피드 provider 를 **보기 전에** 잠금 안내로 바뀐다(403 요청 자체를 안 보낸다).
  자녀 글쓰기 화면 맨 위엔 닫을 수 없는 안전 안내(`_ChildSafetyNotice`)
- 매니페스트는 `AD_ID` 권한을 `tools:node="remove"` 로 뺀다 (광고 없음. 광고를 붙이면 자녀·나이 모름에선 비맞춤 광고 + 광고 ID 미전송)
- **Crashlytics 는 자녀 계정에서도 켜 둔다** (2026-11-12 사용자 결정). 자녀 로그인 중 끄는 코드를 하루 넣었다가 되돌렸다 —
  보내는 건 오류·기기 모델·설치 UUID 라 가족 정책의 금지 식별자(광고 ID·하드웨어 ID)가 아니고, 끄면 자녀 화면 크래시를 못 본다.
  데이터 보안 설문에 '충돌 로그·진단(앱 기능)' 으로 적는다

### 가계도 부모 등록 (V53)
- **부모는 항상 실존 개체(`pet_mst`) 참조.** 텍스트 직접 입력 없음. 폐사(DECEASED) 개체도 부모로 등록 가능
- **소유자와 무관하게 등록 가능. 승인·차단 절차 없음** — 남의 개체를 내 가계도에 부모로 걸 수 있다
  - `addRelation`은 **자식만** 사육자 검증(`assertKeeper`), 부모는 실존 여부만 본다
  - `deleteRelation`도 **자식 쪽 사육자만**. 부모 소유자에게 삭제권을 주면 그게 곧 차단 절차가 되어 "승인 없음" 원칙이 깨진다
  - ℹ️ 판정 축은 **'자식 쪽'**이지 OWNER/KEEPER 가 아니다 (2026-08-09 `assertOwner`→`assertKeeper`). 위 권한 경계 항목 참고
  - 자기 자신(`PET_RELATION_SELF`)·역방향 중복(`PET_RELATION_CYCLE`)만 막는다
- ⛔ **검증/승인 도메인은 만들지 않는다** (`pedigree_verify_req`, `verify_status`, `verify_source` 등). 사칭 억제는 아래 소유자 노출로 대신한다
- **소유자 노출**: 가계도 노드에 `owner { userId, nickname, isMe, isOrphaned }`.
  `isMe`/`isOrphaned`는 **서버가 판정해서 내린다** — 앱이 currentUserId와 비교하게 두면 같은 분기가 화면마다 흩어진다
  - `isOrphaned` = `user_id IS NULL`(V53 익명화) **또는 탈퇴로 소프트 삭제된 계정**. 화면에선 둘 다 '정보 없음'
- **가계도 노드는 `PetResponse`가 아니라 `PetCardResponse`** — 남의 개체가 섞이는 자리라 메모·입양일·최근 체중이 따라 나가면 안 된다
  - `isKeeper`(전체 상세 가능) / `canOpenDetail`(= isKeeper || 공개)을 서버가 파생시켜 내린다
- API: `GET /pets/{petId}/genealogy`, `GET /pets/{petId}/public-profile`(이름표와 같은 `NfcPetProfileResponse`, 비공개는 404 · 2026-12-16. 구 `/public` 은 남아 있으나 앱이 안 쓴다), `GET /users/{userId}/profile`,
  `GET /pets/by-serial/card`(부모 선택용 — **정확 일치**로만 남의 개체를 연다. 목록 열람은 없음)
- 앱: `PedigreeParentCard`(썸네일 + 소유자 12sp / 개체명 15sp, **탭 타겟 분리**), 비공개 개체는 최소 정보 바텀시트(모프 한글 이름),
  **공개 개체는 이름표 화면(`NfcPetProfileView(viaTag: false)` — 뒤로가기 + '개체 정보')을 그대로 쓴다** (2026-12-16 사용자 요청. 전용 '개체 정보' 목록 화면은 걷어냄),
  화면 `/pets/:id/public`·`/users/:userId`
  - 소유자 줄은 `isMe`면 **아예 렌더링하지 않는다**. 유저명이 보인다 = 남의 개체라는 신호
- **가계도 탭** (2026-10-16): 개체 상세 `기록 | 캘린더 | 갤러리 | 가계도`. **부모가 하나라도 등록된 개체에만** 탭이 생긴다
  (`Genealogy.hasParents`). `PedigreeTab` — 조부모 · 부모 · 이 개체 · 자식 **4세대까지만**, 세로 배치.
  아비 쪽은 왼쪽, 어미 쪽은 오른쪽 반폭에 고정한다. **미등록 개체는 자리표시 없이 생략**하고(2026-10-17 사용자 요청),
  조부모가 한 마리도 없으면 그 줄을 통째로 뺀다. 한쪽 반폭이 비어도 반폭 자리는 비워 둔다(카드가 쏠리면 좌우 혈통이 무너진다)
  - **동배** (`siblings`, 2026-10-17): 이 개체 바로 아래, 같은 세대라 선 없이. 서버 `PetService.findClutchmates` 가
    ① 같은 클러치(`laying_hatch_dtl.laying_id`) ② 부모 구성 + 해칭일이 같은 개체를 합친다(부모만 보면 다른 시즌 형제가 섞인다).
    ⛔ **내가 사육하거나 공개된 개체만** 싣는다 — 부모 등록에 승인이 없어서, 남의 개체를 부모로 걸면 그 자식(남의 비공개 개체)
    목록을 훑는 통로가 된다
  - 서버 응답 `grandparents: [{ parentPetId, parents: [PetCard] }]` — **한 세대 위까지만** 내린다. 그 위로 넓히지 말 것
    (조부모 카드도 같은 `PetCardResponse` 규칙 — 남의 비공개 개체라도 카드 정보는 보인다)
  - 자식 카드의 `relationType` 은 **가운데 개체의 역할**이라 성별 아이콘은 `asParent: false` 로 개체 자신의 `gender` 를 쓴다
  - 개체 정보 칸(`PetInfoGrid`) 순서: 날짜 줄 → 모프 → **부모** → 법정 신고

### 회원 탈퇴 개체 처리 (V54)

`AuthService.withdraw` → `PetWithdrawalService.process(userId)` → 계정 소프트 삭제까지 **한 트랜잭션**.

- **순서가 핵심**: ① 탈퇴자 개체끼리의 상호 참조(`pet_relation_rls` 부모·자식이 **둘 다** 탈퇴자 개체인 행)와
  탈퇴자 소유 `mating_dtl` 을 **먼저** 지운다 → ② 그래야 남는 게 '남이 거는 참조'뿐이라 판정이 정확해진다
  - 이 선행 처리가 없으면 "가입 → 자기 개체끼리 연결 → 바로 탈퇴" 계정의 개체가 전부 보존돼 쓰레기가 된다
  - ⚠️ **자식 쪽 행까지 참조로 세지 말 것.** 참조는 `parent_pet_id = 내 개체` 인 행만 센다.
    양방향으로 세면 참조가 절대 0이 되지 않아 정리 배치가 영원히 동작하지 않는다
- **분기** — (A) 참조 0건 → `pet_mst` + 기록·사진·루틴 전부 물리 삭제 /
  (B) 참조 1건 이상 → `user_id = NULL, is_orphaned = true` 로 **익명화 보존**
  - (B) 유지 항목: **개체명**(혈통 식별의 핵심), species, morph, sex, hatched_at, 부모 참조.
    사육 기록 전부 삭제, 사진은 **대표 1장만** 남기고 나머지 삭제
  - 양쪽 다 `nfc_tag_mst` 는 `unlink()` 로 pet_id/user_id 만 비우고 상태는 **`SOLD` 유지**.
    ⛔ **STOCK 으로 되돌리지 말 것** — 계정이 사라져도 태그 실물은 그 사람 손에 있고 굽힌 URL 은
    락이 걸려 바꿀 수 없다. 회수해 되팔 수 있는 물건이 아니라서 STOCK 으로 세면 재고 수치만 거짓이 된다
  - **공유 개체(KEEPER)는 사용자가 탈퇴 화면에서 고른다** — `DELETE /auth/withdraw?handOverSharedPets=`
    - `true`(기본) → 최초 합류 KEEPER 에게 **기록·사진째** 소유권 이전(`promoteToOwner`).
      `false` → 다른 개체와 똑같이 삭제/익명화, 공동 사육자는 접근권을 잃는다
    - 자동으로 정하지 않는 이유: "내 기록을 남의 계정에 남기고 싶지 않다"와 "함께 보던 사람에게
      남겨주고 싶다"는 둘 다 정당하다. 값이 안 오면 **넘기는 쪽이 기본** — 지운 건 되돌릴 수 없다
    - 선택 단위는 **개체별이 아니라 일괄**. 대신 `GET /auth/withdraw/preview` 로 개체명과
      받게 될 사람을 미리 보여줘 결과를 감추지 않는다 (목록이 비면 앱은 선택지를 띄우지 않는다)
    - ⚠️ 이전 순서: **탈퇴자 OWNER 행을 지우고 flush 한 뒤** 승격해야 한다. 반대로 하면 OWNER 가
      잠시 둘이 되어 `idx_pet_keeper_owner` 유니크 제약에 걸린다
- **고아 개체 신규 참조 차단은 API 레벨에서**: `PetService.addRelation`(→ `PET_ORPHANED` 409),
  `findCardBySerial`/`findBySerial`(→ 404), `MatingService.create/update`, `NfcTagService.resolve/peekPetName`.
  기존 참조는 유지되므로 가계도에는 계속 보인다 → 참조 수가 **단조 감소**해 자연 소멸한다
- **정리 배치** `OrphanPetCleanupScheduler` — 매일 03:10 KST. `pet_relation_rls`·`mating_dtl` 어디서도
  참조되지 않는 고아를 물리 삭제하고, 연쇄 삭제가 생기므로 **더 지울 게 없을 때까지 라운드를 반복**한다
- **S3 는 커밋 직후 비동기**: 트랜잭션 안에서는 `s3_delete_queue_dtl` 에 키를 적재만 하고
  (`S3DeleteQueueService.enqueue`, `Propagation.MANDATORY`), `S3DeleteQueueDrainer`가
  `@TransactionalEventListener` + `@Async` 로 **커밋된 직후 바로** 지운다
  - 큐 테이블의 목적은 "나중에 몰아 지우기"가 **아니라** S3 호출을 트랜잭션 밖으로 빼는 것이다 —
    안에서 지우면 이후 롤백 시 파일만 사라지고, 반대로 S3 장애가 탈퇴를 롤백시킨다
  - ⛔ **`@Scheduled` 는 정상 경로가 아니라 재시도 그물이다** (1시간 주기, 최대 10회).
    S3 일시 장애로 실패했거나 커밋~삭제 사이에 서버가 죽어 남은 행만 줍는다.
    주기를 분 단위로 조이지 말 것 — 평소엔 빈 큐를 확인하는 쿼리만 반복된다
  - 배치 루프를 `S3DeleteQueueService` 밖(`Drainer`)에 둔 건 프록시 경유로 **배치마다 독립 트랜잭션**을
    만들기 위해서다. 한 트랜잭션으로 묶으면 중간에 터질 때 성공 기록까지 날아가 같은 키를 또 지운다
- ⚠️ **`photo_dtl` 은 폴리모픽이라 FK 가 없다** — CASCADE 가 안 걸리므로 개체의 PET/MEMO/MATING/LAYING
  사진을 서브쿼리로 긁어 수동 삭제해야 한다 (`PetPurgeRepository.PHOTO_SCOPE`)
- ⚠️ 물리 삭제는 **네이티브 쿼리로** 한다. `@SQLRestriction("deleted_at IS NULL")` 때문에 JPQL·파생 쿼리는
  소프트 삭제된 행에 닿지 못한다

### 가계도 닉네임 공개 설정 (V54)
- `user_mst.show_nickname_in_pedigree` (기본 true). `PATCH /api/v1/auth/me` 의 `showNicknameInPedigree`
- false면 응답의 nickname 을 **'비공개'로 치환하고 `userId` 를 아예 내리지 않는다**(프로필 이동 불가).
  `GET /users/{userId}/profile` 은 열리되 **공개 개체를 비워** `petsHidden: true` 로 내린다 (2026-11-23 — 커뮤니티 닉네임으로도
  프로필에 들어오게 되면서 403 에서 바뀜. `USER_PROFILE_HIDDEN` 코드는 남아 있지만 안 쓴다). 단 **본인에게는 그대로 노출**한다

### 남의 프로필 — 닉네임 탭 (2026-11-23)
- 커뮤니티 피드·글 상세·댓글·대댓글의 작성자 아바타/닉네임 → `/users/:userId` (`community/presentation/author_link.dart`).
  ⛔ **내 닉네임은 눌리지 않는다** (사용자 결정 — 내 활동은 마이페이지에서)
- 프로필 = 헤더 + 탭 `개체 | 작성한 글 | 작성한 댓글`. 글·댓글은 `GET /users/{id}/posts`·`/comments` (`UserActivityController`),
  목록 위젯은 마이페이지 '내 게시글'의 `PostsListTab`/`CommentsListTab` 을 같이 쓴다
- 서버는 **보는 사람 기준**으로 거른다: 차단 관계(방향 무관)면 프로필·글·댓글 전부 403 `USER_HIDDEN`, 어린이 게시판 규칙(`excludedCategoryIdFor`),
  댓글은 **보는 사람이 열 수 있는 글**에 달린 것만(원글 삭제·KIDS·차단된 작성자의 글 제외), 블라인드는 `BlindMask`
- 닉네임 변경: 마이 히어로의 닉네임(연필) → 시트 → `PATCH /auth/me {nickname}`. 앱이 2~20자·`[가-힣a-zA-Z0-9_]` 를 먼저 거르고 중복은 서버 409
- **'정보 없음'(isOrphaned=주인 없음)과 '비공개'(주인은 있으나 숨김)는 다른 상태다.** 앱도 구분해 표시:
  `PedigreeParentCard`, `parent_pet_bottom_sheet`, `pet_form_screen`, `public_pet_screen` 네 곳이 같은 분기를 쓴다

### 개체 일련번호
VARCHAR(8) 고정, 32자 풀(0/O/I/1 제외), 6자리 시작, 풀 80% 시 7자리 확장.

### 야생생물법 신고 플래그 (V17, 2026-10-13)
`pet_mst.keeping_report_yn`(지정관리 야생동물 보관신고 — 관할 **지자체**) /
`cites_report_yn`(CITES 양도·양수 신고 — 관할 **유역환경청**). 둘 다 `'Y'`/`'N'`, 기본 `'N'`.

- **플래그뿐이다.** 확인증 번호·신고일·관할청·구비서류는 ⛔ 받지 않는다 — 신고 접수 창구가
  WIMS(`wims.mcee.go.kr`) 웹 신청·환경민원포털·우편뿐이고 **공공 신고 접수 API가 존재하지 않는다**
  (2026-10-13 조사). data.go.kr 의 `WIMS_지정관리분류군`(15151585)·`WIMS_CITES분류군`(15151490)은 읽기 전용.
  앱이 그 값을 들고 있어도 대조하거나 제출할 곳이 없다.
- 두 제도를 **플래그 하나로 합치지 말 것**: 관할·요건이 다르고 파충류 CITES II 종은 둘 다 대상일 수 있다.
- `PetMst.updateReports(...)` 는 null 을 "안 보냄"으로 본다 — 플래그를 모르는 경로(구버전 앱,
  sync push)가 저장할 때마다 `'N'` 으로 되돌아가면 안 된다. 등록도 빌더가 아니라 이 메서드로 올린다.
- 앱 노출 위치: **개체 수정/등록 폼의 '메모' 스텝**(선택 묶음)에 토글 2줄 + 개체 상세 `PetInfoGrid`
  맨 아래 **접힌** '법정 신고' 줄. ⛔ 목록 카드·히어로 카드에 배지를 달지 말 것 — 1년에 한 번
  들춰 보는 값이라 겉면에 상주하면 TMI 다 (2026-10-13 사용자 결정). 닫힌 상태에서는 상태를
  **내보이지 않는다**(종별 대상 판정이 없어 '안 함'과 '해당 없음'을 구별할 근거가 없다).
- 백로그: 종별 신고 대상 판정(지정관리·CITES 분류군 배치 적재 후 매핑), 신고 서류 사진 보관.


### 인증
JWT Access 30분 + Refresh 14일 (Redis 저장, Rotation).
OAuth 토큰 AES-256-GCM 암호화 (`BITPET_TOKEN_ENC_KEY` 환경변수).
비밀번호 최소 10자 + 2종류 이상 조합.

**로그인 실패 잠금 (2026-11-09)** — 이메일당 5회 실패 → 첫 실패부터 10분 잠금 (`LoginAttemptStore`, Redis).
- 잠긴 동안은 **맞는 비밀번호도 대조하지 않는다** (`AUTH_LOGIN_LOCKED` 429). 성공·비밀번호 재설정 완료 시 카운트 삭제
- 가입 안 된 이메일도 똑같이 센다 — 잠금이 가입 여부를 드러내면 안 된다
- IP 단위(여러 계정에 같은 비번 뿌리기·인증메일 남발)는 nginx `limit_req zone=auth` (분당 10 + burst 10) —
  login · signup/email-code · password-reset 만. `deploy.sh` 가 배포 끝에 `nginx -t` 통과 시 reload 한다

**강제 업데이트 (2026-11-09)** — `GET /api/v1/app/version?platform=` (public) → minVersion·latestVersion·storeUrl.
- 앱 `core/update/force_update.dart`: `MaterialApp.builder` 의 `ForceUpdateGate` 가 min 미만이면 전체를 덮는다.
  스플래시는 기다리지 않는다. 판정 실패(오프라인 등)면 **막지 않는다**
- ⚠️ `BITPET_ANDROID_MIN_VERSION` 은 스토어에 새 버전이 **풀린 뒤에** 올릴 것 — 먼저 올리면 사용자가 갇힌다

**Crashlytics (2026-11-09)** — `main.dart` `_setUpCrashlytics()`. 디버그 빌드는 수집 안 함. Firebase 초기화 성공 시에만 켠다(iOS 미설정).
- Gradle 플러그인 `com.google.firebase.crashlytics` 3.0.8 필수 — 없으면 빌드 ID 누락으로 기동 시 예외
- `firebase_crashlytics` 는 ^5 로 고정 — ^6 은 firebase_core 5·messaging 17 메이저 업그레이드를 끌고 온다

### 소셜 로그인 — 카카오·네이버·Google (2026-10-20 배선)

앱(`flutter_web_auth_2`)이 브라우저로 `https://tailog.me/oauth2/authorization/{kakao|naver|google}?app_challenge=`
를 연다 → Spring `oauth2Login` 이 제공자와 왕복 → `tailog://oauth/callback?code=` 로 복귀 →
앱이 `POST /api/v1/auth/oauth/exchange {code, verifier}` 로 토큰을 받는다.

- ⛔ **리다이렉트 URL 에 토큰을 싣지 말 것.** 커스텀 스킴은 다른 앱이 같은 스킴을 등록해 가로챌 수 있다.
  그래서 서버는 **1회용 교환 코드**(Redis 2분, `getAndDelete` — `OAuthLoginCodeStore`)만 주고,
  코드는 앱이 처음에 **해시만 보낸 verifier 원문**과 맞아야 토큰이 된다(PKCE 와 같은 구조).
  challenge 는 `AppChallengeAuthorizationRequestResolver` 가 세션에 담는다. 없으면 `error=missing_challenge`.
  틀린 verifier 한 번이면 코드는 사라진다
- 스킴 `tailog` 는 세 곳이 같아야 한다: 앱 `kOAuthCallbackScheme` · AndroidManifest `CallbackActivity` ·
  서버 `bitpet.oauth2.success/failure-redirect-uri`(기본값이 코드·compose 에 있어 `.env.prod` 에 안 넣어도 된다)
- 키는 `.env.prod` 의 `BITPET_OAUTH_{KAKAO|NAVER|GOOGLE}_CLIENT_{ID|SECRET}`. 제공자 콘솔의 Redirect URI 는
  `https://tailog.me/login/oauth2/code/{kakao|naver|google}`
- **카카오 scope 는 `profile_nickname` 하나뿐.** 콘솔 동의항목에 설정 안 된 scope 를 요청하면 KOE205 로
  로그인 자체가 막힌다. `profile_image`·`account_email` 은 콘솔에서 동의항목을 켠 **뒤에** 추가할 것
- **제공자가 확인한 이메일만 기존 계정에 자동 연결한다** (`OAuth2UserInfo.emailVerified` — 카카오
  `is_email_verified && is_email_valid`, Google `email_verified`, 네이버는 본인확인 주소라 true).
  확인 안 된 주소는 합성 이메일로 새 계정 — 안 그러면 남의 이메일로 그 사람 계정에 들어간다
- **기존 계정에 처음 붙은 순간만** 알린다 (2026-11-05): `OAuth2UserPrincipal.linkedProvider` → 교환 코드 값
  `userId:challenge:KAKAO` → `/auth/oauth/exchange` 응답 `linkedProvider` → 앱 토스트 "기존 계정에 카카오 로그인이 연결됐어요".
  로그인 화면은 곧 사라지므로 `ToastMessage.showOn` 에 **미리 잡아 둔 메신저**로 띄운다
- **이메일은 대소문자를 가리지 않는다** (2026-11-03, `EmailPolicy`). 저장은 trim + 소문자, 조회는
  `findByEmailLoose`(정확 일치 우선 → IgnoreCase 중 가장 오래된 계정), 가입 중복은 `existsByEmailIgnoreCase`.
  전엔 `Su@Gmail.com` 가입자가 구글 로그인(`su@gmail.com`)하면 새 계정이 생겼다.
  ⛔ 새 조회 코드에서 `findByEmail` 을 직접 쓰지 말 것. ⚠️ DB 유니크 인덱스는 아직 대소문자 구분 — 정규화 전 데이터 때문
- **카카오는 이메일을 안 받는다** → 항상 합성 주소 `kakao_{id}@oauth.bitpet.local` 로 새 계정. 비즈앱 전환 후
  `account_email` 동의항목을 켜고 scope 에 추가해야 기존 이메일 계정에 붙는다 (사용자 진행 중, 2026-11-03).
  앱은 합성 주소를 `UserProfile.displayEmail` 로 '카카오 계정' 처럼 바꿔 보여 준다. ⛔ 서버가 email 을 null 로
  내리지 말 것 — 구버전 앱 `UserProfile.fromJson` 이 non-null 캐스트라 깨진다
- **탈퇴 시 `user_oauth_rls` 를 지운다.** 소프트 삭제된 계정에 연결이 남으면 연관 로딩엔
  `@SQLRestriction` 이 안 걸려 탈퇴 계정으로 다시 로그인됐다. 예전에 남은 연결은 로그인 시점에 끊는다
- **약관 동의는 로그인 뒤 따로 받는다.** 소셜 가입은 약관 화면 없이 계정이 생기고, 서버는 거짓 동의 기록을
  남기지 않으려 아무것도 쓰지 않는다. 앱이 로그인·앱 시작마다 `GET /auth/me/agreements` 의
  `needsReagreement` 를 보고(`needsAgreementProvider`) 라우터가 `/agreements`(`AgreementScreen`)에 묶어 둔다.
  약관 개정 재동의도 같은 길. **자녀 계정은 건너뛴다**(항목 집합이 다르다 — 보호자 동의)
  - 동의 판정은 프로필을 받은 뒤 **상태를 내보내기 전에** 한다 (`AuthNotifier._checkAgreement`). 반대면 홈이 한 번 번쩍인다
  - 약관 행 위젯은 `features/auth/presentation/widgets/terms_item.dart` 를 가입 3단계와 같이 쓴다
- 브라우저 왕복 동안은 `authStateProvider` 를 loading 으로 두지 않는다 — 라우터가 스플래시로 보내 버린다

### 이메일 가입 — 도메인 제한 + 인증 코드 (2026-11-06)

전엔 이메일·비번·닉네임만 받아 주소가 진짜인지 몰랐다. 이제 이메일 가입은:
`POST /auth/signup/email-code` (코드 발송) → `POST /auth/signup/email-code/verify` (토큰) → `POST /auth/signup` 에 `emailVerificationToken`.
- 코드는 `auth/signup/` 패키지 (`SignupEmailVerificationService`·`SignupEmailStore`(Redis)·`SignupProperties`). 비밀번호 재설정과 키를 나눈다
- **허용 도메인**: `bitpet.signup.allowed-email-domains` (naver·kakao·daum·hanmail·nate·gmail·icloud·me·outlook·hotmail·outlook.kr·yahoo). 추가 요청은 yml 에 더하면 끝
- 코드 **5분** (가입·자녀·비밀번호 재설정 공통, 2026-11-27) · 인증 후 30분 안에 가입 · 재발송 60초 대기(429) · 오답 5회면 코드 폐기
- 업로드 키는 서버가 발급한 모양만 등록된다 (`storage/UploadKeys`) — content-type 도 확장자로 서버가 정한다. 앱 `contentTypeFor` 와 같은 표여야 한다
- 토큰은 **같은 주소**로 발급된 것만 통과하고, 가입 후 지운다 (재사용·주소 바꿔치기 차단)
- `check-email` 응답에 `domainAllowed` 추가 — false 면 '이미 가입됨'이 아니라 받지 않는 메일
- **소셜 로그인에는 안 걸린다.** **자녀 계정은 2026-11-25 부터 같은 인증을 거친다** (`ChildCreateRequest.emailVerificationToken`) —
  오타 주소는 비밀번호 재설정으로도 못 살리고, 남의 주소를 선점할 수 있었다
- ⚠️ 테스트는 `application-test.yml` 에서 인증을 끄고 example.com 을 허용한다. 인증 규칙 자체는 `SignupEmailVerificationIntegrationTest` 가 켜서 본다.
  `SignupRequest` 를 직접 만드는 픽스처는 마지막 인자(`emailVerificationToken`)에 null 을 넣는다

### Apple 로그인 (iOS 전용, 2026-11-06)

다른 소셜 로그인이 있으면 Apple 도 있어야 App Store 심사를 통과한다 (가이드라인 4.8).
카카오·네이버·구글과 달리 **브라우저 왕복이 아니라 앱 네이티브**다 — `sign_in_with_apple` 가 OS 시트를 띄우고
신원 토큰(JWT)을 받아 `POST /api/v1/auth/oauth/apple {identityToken, nonce, authorizationCode, givenName, familyName}`.

- 서버 `AppleIdTokenVerifier`: Apple JWKS 로 서명 + iss + **aud = 번들 ID(`me.tailog.app`)** + nonce 검증.
  앱은 nonce **원문**을 서버에, **SHA-256 hex** 를 Apple 에 준다 — 가로챈 토큰을 재사용 못 한다
- 계정 찾기·만들기는 웹 소셜과 같은 `OAuthAccountService.resolve` (이메일 확인된 경우만 기존 계정 연결 등 규칙 동일).
  Apple 은 `email_verified` 를 문자열 `"true"` 로 줄 때가 있다 — `AppleUserInfo` 가 둘 다 받는다
- **이름은 첫 동의 때 한 번만 온다.** 앱이 그때 받은 givenName/familyName 을 보내고 서버가 '성+이름'으로 닉네임 후보를 만든다
- **탈퇴하면 Apple 연결도 끊는다** (심사 5.1.1(v)). 로그인 때 authorization code 를 refresh 토큰으로 바꿔
  `user_oauth_rls.refresh_token` 에 암호화 저장 → 탈퇴 **커밋 후** `/auth/revoke` (`AppleTokenClient`).
  .p8 키가 없으면 로그인은 되고 revoke 만 건너뛴다. 설정: `BITPET_APPLE_TEAM_ID`·`BITPET_APPLE_KEY_ID` + `secrets/apple-signin-key.p8`
- ⚠️ `withdraw` 에서 소셜 연결 조회는 **`softDelete` 보다 먼저.** 그 조회는 user_mst 를 조인해서, 뒤에 하면
  자동 flush 로 탈퇴가 먼저 반영돼 `@SQLRestriction` 에 걸려 결과가 비고 연결이 안 지워진다 (2026-11-06 실제 버그)
- 앱: 로그인 화면 **맨 위**에 검은 'Apple로 계속하기' (iOS 에서만). 중계 이메일(`@privaterelay.appleid.com`)과
  `apple_…@oauth.bitpet.local` 은 `displayEmail` 이 'Apple 계정' 으로 보여 준다

### iOS 출시 준비 (2026-11-06)

- `ios/Runner/Runner.entitlements` — Apple 로그인 · NFC(`TAG`) · associated-domains(`applinks:tailog.me`) · aps-environment.
  **App ID 에 같은 기능이 켜져 있어야 서명된다** (Developer > Identifiers > me.tailog.app)
- Info.plist: `NFCReaderUsageDescription`(없으면 NFC 세션 여는 순간 크래시) · `FlutterDeepLinkingEnabled` ·
  `UIBackgroundModes: remote-notification` · `ITSAppUsesNonExemptEncryption=false`
- NFC 폴링은 `iso14443` 만 (`NfcReader`). 기본값(전부)은 iOS 에서 FeliCa 까지 열려다 시스템 코드 목록이 없어 실패한다
- 유니버설 링크: `GET /.well-known/apple-app-site-association` (`AppleAppSiteAssociationController`) — appID = `팀ID.me.tailog.app`,
  경로는 `/t/*` 만. **팀 ID 미설정이면 404** (`BITPET_APPLE_TEAM_ID` 를 assetlinks 와 같이 맞춘다)
- 빌드: 레포 루트 `codemagic.yaml` — 맥 없이 TestFlight 업로드. 수동 실행, Firebase 파일은 Codemagic 환경변수 그룹 `firebase`
- 푸시: Firebase 에 iOS 앱 등록 → `GoogleService-Info.plist` + `firebase_options.dart` iOS 항목 + APNs 키(.p8) 업로드가 남았다.
  그 전까지 iOS 는 푸시 없이 뜬다 (main 이 UnsupportedError 를 잡는다)

### 관리자 웹 페이지 — tailog.me/admin/* (2026-11-24)

입구 없이 **링크로만** 들어간다. 시작 주소는 **`tailog.me/admin`** (홈: 각 페이지 카드 + 대기 신고·정지·문의 수, 헤더 'tailog 관리'·'홈' 로 복귀). 이메일 로그인(`/api/v1/auth/login`) → 토큰은 sessionStorage. 어드민 판정은 서버가 매 요청 한다.
- `static/admin/{banners|reports|inquiries|push}.html` + 공통 `admin.css`·`admin.js`(로그인·헤더 메뉴·`Admin.api`). 주소는 `AdminPageController` 하나가 `/admin/{page}` → `.html` 로 forward
- 공개 경로는 `/admin/**` 하나 — 페이지는 껍데기일 뿐이고 데이터는 전부 `/api/v1/admin/**` 가드 뒤에 있다. 새 페이지는 html 추가 + 컨트롤러 정규식·`admin.js` PAGES 에 한 줄 + `index.html` 카드 (banners.html 은 admin.js 를 안 써서 메뉴가 하드코딩 — 거기도 한 줄)
- **신고·정지**(SUPER_ADMIN·MODERATOR): 신고 큐 처리(위반 인정/아님 × 조치 없음·가리기·삭제·작성자 정지) · 가림 해제 · 정지 중 목록·해제
- **문의함**(SUPER_ADMIN·MODERATOR): `GET /admin/inquiries?category=` **읽기 전용**. 답장 기능 없음
- **전체 푸시**(SUPER_ADMIN 만): `SYSTEM` 알림으로 알림함 + 푸시 (`BroadcastSender` ). **마케팅 토글**을 켜면 서버가 정보통신망법 규칙을 붙인다 —
  수신 동의자(`user_agreement_dtl` MARKETING, 만 14세 미만 제외)에게만 · 제목 `(광고) ` · 본문 끝 수신거부 안내 · **21:00~08:00 KST 발송 거부**(`BROADCAST_QUIET_HOURS`).
  ⛔ 광고성인데 토글을 끄고 보내지 말 것 — 공지는 사용자가 끌 수 없는 종류다

### 약관 공개 페이지 — tailog.me/legal (2026-10-26)
- 스토어 심사용 **앱 밖 URL**. `GET /legal`(목록) · `/legal/{tos|privacy|age|guardian|marketing}` — `common/legal/LegalPageController`, 공개 경로
- Play 콘솔에 낼 개인정보처리방침 URL: `https://tailog.me/legal/privacy`
- **정본은 앱 `lib/core/legal/legal_documents.dart`**, 서버 `resources/legal/{id}.txt` 는 사본. 시행일은 `AgreementType` 버전을 그대로 쓴다
- `LegalDocumentsSyncTest` 가 본문·제목·시행일을 앱 원문과 대조한다 (앱 소스가 없는 체크아웃이면 건너뜀).
  약관을 고치면 세 곳(dart · txt · AgreementType 버전)을 같이 바꿀 것

### tailog.me 홈 — 앱 설치 유도 페이지 (2026-10-28)
- `resources/static/index.html` 단일 파일(인라인 CSS, Pretendard CDN). Spring 웰컴 페이지라 `GET /` → `index.html` forward.
  Security 는 FORWARD 도 거르므로 public-paths 에 `/` 와 `/index.html` **둘 다** 있어야 한다 (`HomePageIntegrationTest`)
- 색·반경은 앱 토큰(`app_colors.dart`) 그대로 — 주 행동 brand700, 기능 카드는 펫 파스텔(peach 기록 · sky 루틴 · lilac 개체)
- **스토어 링크·QR 은 자리만 있다** — 파일 상단 주석의 TODO ①②③ (href 두 곳씩 + QR 이미지, 출시 후 `data-soon` 속성 제거)
- '웹에서도 곧' 섹션 = 이후 공개 개체 검색 · 내 개체 확인 · 엑셀 내보내기가 들어올 자리
- **만든 이야기 섹션 (2026-11-05)** — 맨 아래 설치 유도 바로 위. 핵심 요약(기능)이 먼저, 긴 글은 읽을 사람만 읽게 아래에 둔다. 문장은 운영자 본인이 다듬어 확정한 글이라 임의로 고치지 말 것
- **루틴은 만든 사람 것만 보인다** (`findAllByUserId…`). 개체 공유(KEEPER)로 같이 쌓이는 건 **기록**뿐 — 랜딩·스토어에 "루틴을 같이 챙긴다" 류 문구 금지
- 알림 토스트는 `.phone` 보다 뒤에 그려져 가려진다 → `z-index:2` 필수

### Soft Delete
`@SQLRestriction("deleted_at IS NULL")` 전 도메인 적용.

### API 응답 형식
```json
{ "success": true, "data": { ... } }
{ "success": false, "error": { "code": "...", "message": "..." } }
```
Base URL: `/api/v1`

---

## Deprecated 엔드포인트

| 구 URL | 상태 | 대체 |
|--------|------|------|
| `GET/POST /api/v1/pets/{petId}/health-logs` | 410 Gone | `/api/v1/pets/{petId}/memos` |
| `PATCH/DELETE /api/v1/health-logs/{logId}` | 410 Gone | `/api/v1/memos/{memoId}` |
| `POST /api/v1/pets/matings` | 410 Gone | `POST /api/v1/pets/{petId}/matings` |
| `DELETE /api/v1/pets/matings/{matingId}` | 410 Gone | `DELETE /api/v1/matings/{matingId}` |

---

## 배포 / CI-CD

`master` 에 `bitpet_server/**`·`deploy/**` 가 푸시되면 자동 배포된다 (`.github/workflows/deploy.yml`).
test → GHCR 이미지 빌드(**태그 = 커밋 SHA**) → SSH → `deploy/scripts/deploy.sh`.
절차·시크릿은 `deploy/README.md` 참고.

- ⛔ **compose 에 `build:` 나 `container_name` 을 되살리지 말 것.** 전자는 운영 인스턴스에서
  Gradle 을 돌려 OOM 을 부르고, 후자는 `--scale` 을 막아 무중단 배포를 원천 봉쇄한다
- ⛔ **`IMAGE_TAG` 를 `latest` 로 고정하지 말 것** — 롤백 지점이 사라진다
- 무중단 배포는 **아직 안 한다.** 다만 막는 요소는 전부 제거돼 있어 `deploy.sh` 교체 구간만
  바꾸면 된다. 🚨 **그 시점부터 Flyway 는 expand/contract 강제** — 교체 중 구/신 버전이 같은
  스키마에 동시에 붙으므로, 컬럼 삭제·리네임을 한 번에 올리면 살아 있는 구버전이 터진다

---

## 작업 완료 후 루틴 (매번 지킬 것)

1. **Git 커밋 + push** → `github.com/subin9804/bit-pet` master
2. **Notion 진행상황 페이지 생성** → 진행상황 홈 하위에 `진행현황 YYYY-MM-DD 제목` 형식
3. **세션 요약 txt 저장** → `C:\Users\subin\Desktop\bit-pet\sessions\YYYY-MM-DD-제목.md`

---

## 작업 스타일

- 작업 범위에 합의하면 **중간 질문 없이 자율 진행**, 끝에 요약만 보고
- 비파괴적·되돌릴 수 있는 결정만 자율 처리
- 외부 시스템 영향(push·삭제·외부 API 호출)은 확인 후 진행
- Flutter UI는 디자인 확정 전까지 **뼈대(Skeleton)만** 구현, 상세 UI는 별도 지시 대기
- 새 Flyway 마이그레이션은 **push 된(= 운영에 적용된) 파일은 절대 수정 금지**, 항상 다음 버전으로 신규 작성
  (2026-11-26 3차 스쿼시 이후 V2~V5 추가, **다음은 V6**. `V1__baseline_schema.sql` 수정 = 모든 DB 기동 불가).
  push 전이고 로컬에서만 돌린 파일은 고쳐도 된다 — 로컬 DB 만 초기화하면 된다 (Flyway 현황 섹션 참고)

---

## 주의사항 / 알려진 제약

- `build.gradle.kts`에 **hypersistence-utils 없음** → JSONB는 `@JdbcTypeCode(SqlTypes.JSON)` 사용
- OAuth2 로컬 개발 시 `application-local.yml`에 autoconfigure exclude 처리됨 (키 없어도 기동 가능)
- `alarm_mst`는 V13에서 삭제됨 — 알람 기능은 `routine_mst.alarm_time` + `routine_mst.is_alarm_enabled`로 관리
- Flutter `app_database.dart` 스키마 버전(`schemaVersion`) 변경 시 마이그레이션 콜백 필요
- `FeedResponse` enum은 Java(`io.bitpet.record.domain`)와 Flutter(`record_models.dart`) 양쪽에 존재
- `mating_rls` 테이블은 V18에서 `mating_dtl`로 리네임됨 — `MatingRls.java` 삭제됨
- `pet_photo_dtl` 테이블은 V20에서 `photo_dtl`로 이전됨 — `PetPhotoDtl.java` 삭제됨
- `health_memo_dtl` 테이블은 V15에서 `memo_dtl`로 리네임됨 — `HealthMemoDtl.java` 삭제됨
- Sync push에서 `health_memo` 리소스명 → `memo`로 변경됨 (Flutter 클라이언트 업데이트 필요)
- **`IntegrationTestBase` 에 `@Testcontainers`/`@Container` 를 붙이지 말 것.** 그 조합은 컨테이너 수명을
  테스트 클래스 단위로 관리해서, 첫 클래스가 끝나면 static 컨테이너를 멈춰버린다 → 두 번째 클래스부터
  전부 `CannotCreateTransactionException(ConnectException)`. static 블록에서 직접 `start()` 하는
  싱글턴 방식이 정답 (테스트 클래스가 하나뿐이면 드러나지 않는 함정)
- **요청 DTO 에 필드를 추가하면 테스트 픽스처가 같이 깨진다.** `compileJava` 는 통과하는데
  `compileTestJava` 에서만 터지므로 본 코드만 확인하면 못 본다. CI 의 첫 단계가 `./gradlew test`라
  여기서 깨지면 **배포가 아예 시작조차 안 된다.** 서버 코드를 고친 뒤에는 `compileJava` 가 아니라
  `./gradlew test` 를 돌릴 것.
  (실제 사례 2026-09-10: `SignupRequest` 에 약관 동의 4개가 늘면서 테스트 3곳 컴파일 실패 +
  `AuthFlowIntegrationTest` 의 JSON 본문 2곳이 400. 본 코드는 멀쩡했다)
