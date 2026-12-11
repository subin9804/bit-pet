// 홈 대시보드 — 모던 미니멀 (Toss/당근 스타일)
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/species/breeding_terms.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/confirm_modal.dart';
import '../../../core/widgets/toast_message.dart';
import '../../../core/widgets/section_header.dart';
import '../../auth/providers/auth_provider.dart';
import '../../notification/providers/notification_provider.dart';
import '../../pet/data/models/pet_models.dart';
import '../../pet/data/anniversary.dart';
import '../../pet/presentation/widgets/anniversary_view.dart';
import '../../pet/providers/pet_provider.dart';
import '../../record/providers/record_provider.dart';
import '../../record/providers/record_invalidation.dart';
import '../../record/data/record_repository.dart';
import '../../record/data/models/record_models.dart';
import '../../record/data/food_catalog.dart';
import '../../record/presentation/widgets/memo_tag_pill.dart';
import '../../routine/data/models/routine_models.dart';
import '../../routine/providers/routine_provider.dart';
import '../../routine/presentation/bulk_confirm_sheet.dart';
import '../../routine/presentation/per_pet_confirm_sheet.dart';
import '../../routine/presentation/routine_postpone_sheet.dart';
import '../../../core/widgets/user_avatar.dart';
import '../../record/record_detail_path.dart';
import '../../../core/constants/external_links.dart';
import '../data/home_banner_repository.dart';
import 'widgets/home_banner.dart';

// ignore_for_file: prefer_const_constructors_in_immutables


class DashboardTab extends ConsumerStatefulWidget {
  const DashboardTab({super.key});

  @override
  ConsumerState<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends ConsumerState<DashboardTab>
    with WidgetsBindingObserver {

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }

  // 백그라운드에서 복귀 시 날짜가 바뀌었으면 오늘 루틴 재로드
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(todayRoutinesProvider.notifier).reloadIfStale();
    }
  }


  @override
  Widget build(BuildContext context) {
    final authAsync    = ref.watch(authStateProvider);

    final todayAsync   = ref.watch(todayRoutinesProvider);
    final unread       = ref.watch(unreadNotificationCountProvider);
    final banners      = ref.watch(homeBannersProvider).valueOrNull ?? const [];

    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Column(
        children: [
          // ── 헤더 (고정) ────────────────────────────────────────
          SafeArea(
            bottom: false,
            child: _Header(
              hasUnread: unread > 0,
              onBellTap: () => context.push('/notifications'),
              onProfileTap: () => context.push('/my'),
              profileImageUrl: authAsync.valueOrNull?.profileImageUrl,
              profileColor: authAsync.valueOrNull?.profileColor,
            ),
          ),

          // ── 본문 (스크롤) ────────────────────────────────────
          Expanded(
            child: RefreshIndicator(
              color: AppColors.primary,
              onRefresh: () async {
                ref.invalidate(todayRoutinesProvider);
                ref.invalidate(homeBannersProvider);
                // 당겨서 새로고침인데 캘린더만 옛 값으로 남아 있으면 새로고침이
                // 안 먹은 것처럼 보인다
                ref.invalidate(homeCalendarProvider);
                ref.invalidate(homeDayRecordsProvider);
                ref.read(petListProvider.notifier).load();
              },
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 110),
                physics: const AlwaysScrollableScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 8),

                    // ── 배너 (공지·이벤트·홍보) ──────────────────
                    // 서버가 준다 (웹 관리 페이지). 비었거나 못 받았으면 자리째 없다.
                    // 히어로 **위**에 두되 높이는 화면의 1/7~1/8 로 묶어,
                    // 홈을 열었을 때 '오늘 할 일'이 접히지 않게 한다.
                    if (banners.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            20, 0, 20, AppSpacing.lg),
                        child: HomeBanner(
                          items: banners,
                          onTap: (item) {
                            if (item.route != null) {
                              context.push(item.route!);
                            } else if (item.url != null) {
                              openExternalLink(context, item.url!);
                            }
                          },
                        ),
                      ),

                    // ── 오늘 할 일 ──────────────────────────────
                    //
                    // '내 개체' 가로 아바타 줄은 여기 있었는데 없앴다. 하단 탭에
                    // '내 개체'가 따로 있어서 같은 목록을 두 곳에서 보여주고 있었고,
                    // 홈의 줄은 폭이 모자라 이름이 잘려 오히려 못 알아봤다.
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                      child: _TodayHero(todayAsync: todayAsync),
                    ),

                    // ── 기록 캘린더 섹션 ─────────────────────────
                    const SizedBox(height: AppSpacing.x32),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 0, 20, 0),
                      child: SectionHeader(title: '기록 캘린더'),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 0, 20, 0),
                      child: _HomeCalendar(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── 헤더 ──────────────────────────────────────────────────────
class _Header extends StatelessWidget {
  final bool hasUnread;
  final VoidCallback onBellTap;

  /// 우상단 프로필 아바타. 하단 탭에서 '마이'를 빼고 중앙 ＋ 를 넣었으므로
  /// 설정으로 가는 유일한 입구가 여기다.
  final String? profileImageUrl;
  final String? profileColor;
  final VoidCallback onProfileTap;

  const _Header({
    required this.hasUnread,
    required this.onBellTap,
    required this.onProfileTap,
    this.profileImageUrl,
    this.profileColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, AppSpacing.md, 20, AppSpacing.lg),
      child: Row(
        children: [
          // 'tailog'(Courier 12px) + '안녕, OO님 / 오늘의 루틴 N개' 2단이었다.
          // 인사말은 **읽을 때마다 같은 말**이라 두 번째부터는 자리만 차지하고,
          // 남은 개수는 바로 아래 히어로가 `done/total` 로 이미 말한다.
          // 헤더는 "여기가 어디냐"만 답하면 된다 — 로고 하나.
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Image.asset(
                'assets/branding/inapp_logo.png',
                // 원본 2499×720(≈3.47:1). 높이만 주고 비율은 맡긴다.
                height: 26,
                fit: BoxFit.contain,
                // 워드마크가 안 뜨면 헤더가 통째로 비어 어디인지 알 수 없게
                // 된다 — 글자로라도 남긴다.
                errorBuilder: (_, _, _) => Text('tailog',
                    style: AppTextStyles.screenTitle),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          // 알림 — 각진 36×36 블록이었다. 옆의 원형 아바타와 나란히 서는
          // 자리라 둘의 모양이 다르면 한 쌍으로 안 읽힌다.
          GestureDetector(
            onTap: onBellTap,
            child: Stack(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.bgAlt,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.notifications_none_outlined,
                      size: AppIconSize.md, color: AppColors.ink),
                ),
                if (hasUnread)
                  Positioned(
                    right: 6,
                    top: 6,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: AppColors.commNotifDot,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.canvas, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          GestureDetector(
            onTap: onProfileTap,
            child: UserAvatar(
              imageUrl: profileImageUrl,
              colorKey: profileColor,
              size: 36,
              borderWidth: 2,
            ),
          ),
        ],
      ),
    );
  }
}

// ── 오늘 할 일 히어로 ─────────────────────────────────────────
//
// 예전엔 가로로 넘기는 카드 덱(PageView)이었다. 루틴이 5개면 5번 넘겨야 전부
// 보이는데, **몇 개가 남았는지는 넘겨 보기 전엔 알 수 없었다.** 홈에서 알고 싶은
// 건 "오늘 뭐가 남았나" 하나라서, 넘기지 않고 한눈에 들어오는 세로 목록으로 바꿨다.
//
// ⛔ **시간을 표기하지 않는다.** 루틴의 날짜는 '알림이 갈 날짜'일 뿐이고 수행 시각이
// 아니다. 남은 시간·다음 루틴 시각을 띄우면 **안 지켰을 때 늦은 것처럼 보이는데**,
// 루틴은 그 날 안에 했냐 안 했냐가 전부다.
//
// 행 조작은 4개다. 현행 카드의 세 버튼(일괄 완료·개별 완료·미루기)을 하나도 없애지
// 않고 행 안으로 접어 넣은 것이다 — 버튼을 지우면 "홈에서 내용까지 적는" 쓰임이
// 사라져서 개체 상세까지 다시 들어가야 한다.
//
// | 조작 | 결과 |
// |---|---|
// | 본문 탭 | 개별 완료 시트 (개체마다 먹이·체중·메모를 적는다) |
// | '모두 완료' 알약 | 연결된 개체 전원 완료 |
// | **완료된 행 탭** | 같은 시트가 **적어둔 내용이 복원된 채** 열린다 = 수정 |
// | 길게 누르기 | 미루기 |
class _TodayHero extends StatefulWidget {
  final AsyncValue<List<TodayRoutine>> todayAsync;

  const _TodayHero({required this.todayAsync});

  @override
  State<_TodayHero> createState() => _TodayHeroState();
}

class _TodayHeroState extends State<_TodayHero> {
  /// '더 보기'로 펼쳤는가. 루틴 관리 화면으로 넘기지 않고 이 자리에서 늘린다 (2026-12-10 사용자 요청)
  bool _expanded = false;

  AsyncValue<List<TodayRoutine>> get todayAsync => widget.todayAsync;

  /// 접혀 있을 때 보이는 행 수. 넘치면 '더 보기'로 이 자리에서 펼친다.
  static const _maxRows = 3;

  @override
  Widget build(BuildContext context) {
    return todayAsync.when(
      loading: () => const _HeroShell(
        child: SizedBox(
          height: 96,
          child: Center(
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: AppColors.brandAction)),
        ),
      ),
      error: (_, __) => const _HeroShell(
        child: SizedBox(
          height: 96,
          child: Center(child: Text('루틴을 불러올 수 없어요')),
        ),
      ),
      data: (all) {
        if (all.isEmpty) return const _HeroEmpty();

        // 미완료를 위로. 끝난 일이 위에 쌓여 있으면 남은 일을 찾아 읽어야 한다.
        final routines = [...all]..sort((a, b) {
            if (a.isAllCompleted == b.isAllCompleted) return 0;
            return a.isAllCompleted ? 1 : -1;
          });

        final done = routines.where((r) => r.isAllCompleted).length;
        final total = routines.length;
        final overflow = total - _maxRows;
        final shown = _expanded ? routines : routines.take(_maxRows).toList();


        return _HeroShell(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text('오늘 할 일', style: AppTextStyles.subheading),
                  const Spacer(),
                  Text('$done',
                      style: AppTextStyles.mono(15, FontWeight.w700,
                          color: AppColors.brandAction)),
                  Text(' / $total',
                      style: AppTextStyles.mono(15, FontWeight.w700,
                          color: AppColors.ink3)),
                ],
              ),
              const SizedBox(height: AppSpacing.md),

              // 진행 바 — 의미를 전달하는 비텍스트 요소라 brandIcon(3.58:1).
              ClipRRect(
                borderRadius: AppRadius.brPill,
                child: LinearProgressIndicator(
                  value: total == 0 ? 0 : done / total,
                  minHeight: 6,
                  backgroundColor: AppColors.line,
                  valueColor: const AlwaysStoppedAnimation(AppColors.brandIcon),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: shown.map((r) => _RoutineRow(routine: r)).toList(),
                ),
              ),

              if (overflow > 0)
                InkWell(
                  onTap: () => setState(() => _expanded = !_expanded),
                  borderRadius: AppRadius.brSm,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(_expanded ? '접기' : '$overflow개 더 보기',
                            style: AppTextStyles.caption.copyWith(
                                color: AppColors.brandAction,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(width: AppSpacing.xs),
                        Icon(_expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                            size: AppIconSize.sm, color: AppColors.brandAction),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 히어로 바깥 상자. 로딩·오류·내용이 같은 모양이어야 화면이 덜컥이지 않는다.
class _HeroShell extends StatelessWidget {
  final Widget child;
  const _HeroShell({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      // 부모 Column 이 start 정렬이라 폭을 안 박으면 빈 상태·로딩처럼 내용이 짧을 때
      // 상자가 글자 폭으로 줄어든다
      width: double.infinity,
      decoration: AppDecor.cardRaised,
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: child,
    );
  }
}

/// 빈 상태 — 그림 1 + 한 줄 + 버튼 1개. ⛔ 버튼을 둘 두지 말 것.
class _HeroEmpty extends StatelessWidget {
  const _HeroEmpty();

  @override
  Widget build(BuildContext context) {
    return _HeroShell(
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.brandTintSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.task_alt,
                size: AppIconSize.lg, color: AppColors.brandIcon),
          ),
          const SizedBox(height: AppSpacing.md),
          Text('오늘 예정된 루틴이 없어요', style: AppTextStyles.bodyBold),
          const SizedBox(height: AppSpacing.lg),
          TextButton(
            onPressed: () => context.push('/routines/new'),
            child: const Text('루틴 만들기'),
          ),
        ],
      ),
    );
  }
}

// ── 루틴 행 ───────────────────────────────────────────────────
class _RoutineRow extends StatelessWidget {
  final TodayRoutine routine;

  const _RoutineRow({required this.routine});

  Color get _tint => switch (routine.routineType) {
        RoutineType.FEEDING  => AppColors.petPeach,
        RoutineType.CLEANING => AppColors.petSky,
        RoutineType.WEIGHT   => AppColors.petClay,
        RoutineType.CUSTOM   => AppColors.petLilac,
      };

  /// 본문 탭 — 개체마다 내용을 적는 시트. 완료된 행도 같은 곳으로 간다.
  /// 시트가 저장된 로그를 복원하므로 그대로 고치면 된다 (`_loadSavedLogs`).
  void _openPerPet(BuildContext context) {
    showAppSheet<void>(
      context: context,
      enableDrag: false, // 내용은 한꺼번에 저장 — 시트가 확인을 받는다
      builder: (_) => PerPetConfirmSheet(routine: routine),
    );
  }

  void _openBulk(BuildContext context) {
    showAppSheet<void>(
      context: context,
      builder: (_) => BulkConfirmSheet(routine: routine),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allDone = routine.isAllCompleted;

    // 조작은 그대로 4개지만 **셋이 숨어 있었다** — 본문을 눌러야 개체별 완료가
    // 열리고, 미루기는 길게 눌러야 나왔다. 길게 누르기는 눌러 보기 전엔 있는지
    // 알 수 없는 조작이라, 쓰는 사람에겐 사실상 없는 기능이다.
    // 그래서 둘을 **보조 줄의 글자 버튼**으로 꺼냈다. 알약(모두 완료)은 그대로
    // 오른쪽에 두고, 본문 탭·길게 누르기도 아는 사람을 위해 남겼다.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => _openPerPet(context),
            onLongPress:
                allDone ? null : () => showRoutinePostponeSheet(context, routine),
            borderRadius: AppRadius.brMd,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _tint,
                      borderRadius: AppRadius.brMd,
                    ),
                    child: RecordTypeIcon(routine.routineType.name,
                        size: AppIconSize.md, color: AppColors.ink),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          routine.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodyBold.copyWith(
                            color: allDone ? AppColors.ink3 : AppColors.ink,
                            decoration: allDone
                                ? TextDecoration.lineThrough
                                : TextDecoration.none,
                            decorationColor: AppColors.ink3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${routine.completedPetCount} / ${routine.totalPetCount}마리',
                          style: AppTextStyles.caption,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),

                  // 알약 — 전원 완료. 끝난 행에서는 누를 게 없어 표시로만 남는다.
                  if (allDone)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                      decoration: const BoxDecoration(
                        color: AppColors.brandTint,
                        borderRadius: AppRadius.brPill,
                      ),
                      child: const Icon(Icons.check,
                          size: AppIconSize.sm, color: AppColors.brandTintInk),
                    )
                  else
                    Material(
                      color: AppColors.brandAction,
                      borderRadius: AppRadius.brPill,
                      child: InkWell(
                        onTap: () => _openBulk(context),
                        borderRadius: AppRadius.brPill,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                          child: Text('모두 완료',
                              style: AppTextStyles.caption.copyWith(
                                  color: AppColors.bg,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // 보조 줄 — 아이콘 타일 폭(36+12)만큼 들여써서 제목 줄에 맞춘다.
          Padding(
            padding: const EdgeInsets.only(left: 48),
            child: Row(
              children: [
                _RowAction(
                  icon: Icons.checklist_rtl,
                  // 완료된 행에서 같은 시트는 '적어둔 내용 고치기'로 열린다
                  // (`_loadSavedLogs` 가 저장된 로그를 되살린다).
                  label: allDone ? '기록 수정' : '개체별 완료',
                  onTap: () => _openPerPet(context),
                ),
                if (!allDone) ...[
                  const SizedBox(width: AppSpacing.md),
                  _RowAction(
                    icon: Icons.snooze,
                    label: '미루기',
                    onTap: () => showRoutinePostponeSheet(context, routine),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 루틴 행의 보조 동작 한 개. 아이콘 + 글자 — 아이콘만 두면 뜻이 읽히지 않는다.
class _RowAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _RowAction(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.brSm,
      child: Padding(
        // 글자만 보면 터치 영역이 12px 높이밖에 안 된다 — 세로 패딩으로
        // 손가락이 닿는 높이(약 32px)를 확보한다.
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs, vertical: AppSpacing.sm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: AppIconSize.sm, color: AppColors.brandAction),
            const SizedBox(width: AppSpacing.xs),
            Text(label,
                style: AppTextStyles.caption.copyWith(
                    color: AppColors.brandAction,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

// ── 홈 기록 캘린더 ──────────────────────────────────────────────
class _HomeCalendar extends ConsumerStatefulWidget {
  @override
  ConsumerState<_HomeCalendar> createState() => _HomeCalendarState();
}

class _HomeCalendarState extends ConsumerState<_HomeCalendar> {
  late DateTime _month;
  String? _selDate;

  static const _weekKo = ['일', '월', '화', '수', '목', '금', '토'];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    final todayStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    _selDate = todayStr;
  }

  String get _yearMonth =>
      '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  void _prev() => setState(() {
        _month = DateTime(_month.year, _month.month - 1);
        _selDate = null;
      });

  void _next() {
    final now = DateTime.now();
    final next = DateTime(_month.year, _month.month + 1);
    if (!next.isAfter(DateTime(now.year, now.month))) {
      setState(() {
        _month = next;
        _selDate = null;
      });
    }
  }

  Future<void> _pickYearMonth() async {
    final now = DateTime.now();
    final result = await showAppSheet<DateTime>(
      context: context,
      builder: (_) => _YearMonthPicker(
          current: _month, maxDate: DateTime(now.year, now.month)),
    );
    if (result != null) {
      setState(() {
        _month = result;
        _selDate = null;
      });
    }
  }

  void _selectDate(String date) {
    if (_selDate == date) {
      setState(() => _selDate = null);
      return;
    }
    setState(() => _selDate = date);
  }

  @override
  Widget build(BuildContext context) {
    final calAsync = ref.watch(homeCalendarProvider(_yearMonth));
    // ⚠️ 여기는 예전에 위젯 안의 Map 캐시였다. 기록·루틴을 저장해도 그 Map 에는
    // 아무도 손을 못 대서, 탭을 떠났다 돌아와(=State 가 새로 만들어져야) 값이 바뀌었다.
    // provider 를 watch 하면 invalidatePetRecords 의 무효화가 그대로 화면에 온다.
    final dayAsync =
        _selDate != null ? ref.watch(homeDayRecordsProvider(_selDate!)) : null;
    final now = DateTime.now();
    final isCurrentMonth =
        _month.year == now.year && _month.month == now.month;

    // 기념일은 서버 캘린더 집계에 없다(그 달에 쌓인 행을 세는 것이라 매년
    // 돌아오는 날을 담을 자리가 없다). 개체 목록에 해칭일·입양일이 이미
    // 실려 오므로 여기서 월/일만 맞춰 얹는다.
    final pets = ref.watch(petListProvider).valueOrNull ?? const <Pet>[];
    final anniversaries = anniversariesInMonth(pets, _month);

    // 산란/출산 라벨 판정용. 여기는 여러 개체의 기록이 한 날에 섞이는 자리라
    // 화면에서 용어를 하나로 정할 수 없다 — 묶음에 든 개체를 보고 고른다.
    final mammalPetIds = pets
        .where((p) => p.terms.isMammal)
        .map((p) => p.id)
        .toSet();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 바탕이 연회색([AppColors.canvas])이므로 캘린더는 **흰 카드 한 장**이다.
        // 위아래 선만 긋던 띠 모양은 바탕이 흰색이던 시절의 것으로, 지금은
        // 섹션 경계가 안 보인다.
        Container(
          decoration: AppDecor.cardRaised,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            children: [
              // 월 네비게이션
              Row(children: [
                IconButton(
                  tooltip: '지난 달',
                  onPressed: _prev,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.chevron_left,
                      size: AppIconSize.md, color: AppColors.ink2),
                ),
                Expanded(
                  child: InkWell(
                    onTap: _pickYearMonth,
                    borderRadius: AppRadius.brSm,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.xs),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('${_month.year}년 ${_month.month}월',
                              style: AppTextStyles.subheading),
                          const SizedBox(width: AppSpacing.xs),
                          const Icon(Icons.expand_more,
                              size: AppIconSize.sm, color: AppColors.ink3),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '다음 달',
                  // 다음 달은 아직 오지 않았다 — 빈 달을 열어 두면 기록이
                  // 사라진 것처럼 보인다.
                  onPressed: isCurrentMonth ? null : _next,
                  visualDensity: VisualDensity.compact,
                  icon: AppIcon(AppIcons.chevronRight,
                      size: AppIconSize.md,
                      color: isCurrentMonth ? AppColors.line : AppColors.ink2),
                ),
              ]),
              const SizedBox(height: 8),
              // 요일 헤더
              Row(
                children: _weekKo
                    .map((d) => Expanded(
                          child: Center(
                            child: Text(d,
                                style: AppTextStyles.label.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: d == '일'
                                      ? AppColors.error
                                      : AppColors.ink3,
                                )),
                          ),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 8),
              _CalendarGrid(
                month: _month,
                days: calAsync.valueOrNull ?? const [],
                anniversaries: anniversaries,
                today: now,
                selDate: _selDate,
                onSelect: _selectDate,
              ),
            ],
          ),
        ),

        // 선택일 기록
        if (_selDate != null) ...[
          const SizedBox(height: AppSpacing.md),
          _DayRecordSection(
            dateStr: _selDate!,
            weekKo: _weekKo,
            recordsAsync: dayAsync ?? const AsyncLoading(),
            anniversaries: anniversaries[_selDate!] ?? const [],
            mammalPetIds: mammalPetIds,
          ),
        ],
      ],
    );
  }
}

// ── 날짜별 기록 섹션 ────────────────────────────────────────────
class _DayRecordSection extends StatelessWidget {
  final String dateStr;
  final List<String> weekKo;
  final AsyncValue<List<RecentRecord>> recordsAsync;
  final List<Anniversary> anniversaries;

  /// 포유류 개체의 id. 산란/출산 라벨을 고르는 데만 쓴다.
  final Set<int> mammalPetIds;

  const _DayRecordSection({
    required this.dateStr,
    required this.weekKo,
    required this.recordsAsync,
    required this.anniversaries,
    required this.mammalPetIds,
  });

  static const _catOrder = ['FEEDING', 'WEIGHT', 'CLEANING', 'MEMO', 'MATING', 'LAYING'];
  static const _catLabel = {
    'FEEDING': '급여', 'WEIGHT': '몸무게', 'CLEANING': '청소',
    'MEMO': '메모', 'MATING': '메이팅', 'LAYING': '산란',
  };

  /// 카테고리 묶음의 이름. LAYING 만 종에 따라 갈리는데, 이 줄은 **여러 개체의
  /// 기록을 묶은 것**이라 섞여 있을 수 있다 — 그럴 때는 둘을 같이 적는다.
  /// 한쪽만 적으면 묶음에 든 나머지 기록이 다른 종류로 읽힌다.
  String _label(String type, List<RecentRecord> recs) {
    if (type != 'LAYING') return _catLabel[type] ?? type;
    final mammals = recs.where((r) => mammalPetIds.contains(r.petId)).length;
    if (mammals == recs.length) return BreedingTerms.viviparous.laying;
    if (mammals == 0) return BreedingTerms.oviparous.laying;
    return '산란 · 출산';
  }

  void _openDetail(BuildContext ctx, String type, List<RecentRecord> recs) {
    showAppSheet<void>(
      context: ctx,
      builder: (_) => _CategoryDetailSheet(
        dateStr: dateStr,
        type: type,
        label: _label(type, recs),
        records: recs,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dt = DateTime.parse(dateStr);
    final header = '${dt.month}.${dt.day} (${weekKo[dt.weekday % 7]})';
    final totalCount = recordsAsync.valueOrNull?.length ?? 0;

    // 캘린더와 같은 흰 카드 한 장 — 날짜 머리줄, 기념일, 기록이 한 상자 안에
    // 들어가야 "고른 날의 묶음"으로 읽힌다. 예전엔 셋이 각각 떠 있었다.
    return Container(
      decoration: AppDecor.cardRaised,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(header, style: AppTextStyles.subheading),
              if (recordsAsync.hasValue)
                Text('$totalCount건',
                    style: AppTextStyles.mono(12, FontWeight.w700,
                        color: AppColors.ink2)),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // 기념일 — 기록보다 위. 건수(N건)에는 세지 않는다, 기록이 아니니까.
          if (anniversaries.isNotEmpty) ...[
            for (final a in anniversaries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                // 캘린더에 뜬 기념일은 결국 '그 개체의 날'이라, 누르면 개체로
                // 간다. 여기서 끊기면 이름을 보고 다시 목록에서 찾아야 한다.
                child: AnniversaryRow(
                  anniversary: a,
                  onTap: () => context.push('/pets/${a.petId}'),
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
          ],

          recordsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Center(child: CircularProgressIndicator(strokeWidth: 1.5)),
            ),
            error: (_, __) => const SizedBox.shrink(),
            data: (records) {
              // 기념일 줄이 이미 있으면 '기록이 없어요'를 붙이지 않는다 — 모순으로 읽힌다
              if (records.isEmpty && anniversaries.isNotEmpty) {
                return const SizedBox.shrink();
              }
              if (records.isEmpty) {
                return Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  decoration: const BoxDecoration(
                    color: AppColors.canvas,
                    borderRadius: AppRadius.brMd,
                  ),
                  child: Center(
                      child: Text('이 날의 기록이 없어요',
                          style: AppTextStyles.caption)),
                );
              }

              final grouped = <String, List<RecentRecord>>{};
              for (final r in records) {
                grouped.putIfAbsent(r.recordType, () => []).add(r);
              }
              final categories =
                  _catOrder.where((c) => grouped.containsKey(c)).toList();

              return Column(
                children: categories.map((type) {
                  final recs = grouped[type]!;
                  return _CategoryRow(
                    type: type,
                    label: _label(type, recs),
                    records: recs,
                    onTap: () => _openDetail(context, type, recs),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ── 카테고리 행 ──────────────────────────────────────────────
class _CategoryRow extends StatelessWidget {
  final String type;
  final String label;
  final List<RecentRecord> records;
  final VoidCallback onTap;

  const _CategoryRow({
    required this.type,
    required this.label,
    required this.records,
    required this.onTap,
  });

  static Color _catBg(String t) => switch (t) {
    'FEEDING'  => AppColors.catFeed,
    'WEIGHT'   => AppColors.catWeight,
    'CLEANING' => AppColors.catClean,
    'MEMO'     => AppColors.catMemo,
    'MATING'   => AppColors.catMating,
    'LAYING'   => AppColors.catLaying,
    _ => AppColors.bgAlt,
  };

  static Color _catIconInk(String t) => switch (t) {
    'FEEDING'  => AppColors.catFeedInk,
    'WEIGHT'   => AppColors.catWeightInk,
    'CLEANING' => AppColors.catCleanInk,
    'MEMO'     => AppColors.catMemoInk,
    'MATING'   => AppColors.catMatingInk,
    'LAYING'   => AppColors.catLayingInk,
    _ => AppColors.ink2,
  };

  @override
  Widget build(BuildContext context) {
    // 칩은 **개체당 하나**. 기록 건수대로 칩을 만들던 때는 한 개체가 메모를 두 번
    // 적으면 같은 이름이 두 번 섰다(2026-11-03 사용자 지적). 상세 시트와 같은
    // 기준(petId, 없으면 이름)으로 묶고, 메모 분류는 그 개체 것을 합쳐 칩에 얹는다.
    final pets = <String, ({String name, Set<String> tags})>{};
    for (final r in records) {
      final key = r.petId?.toString() ?? r.petName;
      pets.putIfAbsent(key, () => (name: r.petName, tags: <String>{}))
          .tags
          .addAll(r.tags);
    }
    const showMax = 2;
    final overflow = pets.length > showMax ? pets.length - showMax : 0;
    final visible = pets.values.take(showMax).toList();
    final chipBg = _catBg(type);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(children: [
          // 직각 타일이었다 — 카드·시트·알약이 전부 둥근 화면에서 여기만
          // 각이 서 있어 옛 테마의 잔재로 보였다. 루틴 행의 타입 타일과 같은
          // 둥글기를 쓴다.
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: chipBg,
              borderRadius: AppRadius.brSm,
            ),
            child: RecordTypeIcon(type,
                size: AppIconSize.sm,
                color: _catIconInk(type),
                fallback: Icons.circle_outlined),
          ),
          const SizedBox(width: AppSpacing.md),
          // '몸무게'·'메이팅' 3글자가 줄바꿈되지 않을 만큼 확보.
          // 시스템 글자 크기를 키운 기기에서도 넘치지 않도록 배율을 반영한다.
          SizedBox(
            width: (48 * MediaQuery.textScalerOf(context).scale(1.0))
                .clamp(48.0, 76.0),
            child: Text(label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.w700, color: AppColors.ink)),
          ),
          const Spacer(),
          // 개체 칩들 — 직각
          // 개체 이름 칩 — 알약. 기록 종류색을 그대로 입어 어느 카테고리의
          // 개체인지 왼쪽 타일과 색으로 묶인다.
          ...visible.map((p) => Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm, vertical: 3),
              decoration: BoxDecoration(
                color: chipBg,
                borderRadius: AppRadius.brPill,
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                // Flexible 금지 — 바깥 Row 가 칩에 폭 제한을 안 줘서 flex 가 터진다
                Text(p.name,
                    style: AppTextStyles.label
                        .copyWith(color: _catIconInk(type)),
                    overflow: TextOverflow.ellipsis),
                // 메모 분류(병원·탈피·…) 그림 — 시트를 안 열어도 무슨 메모인지 보인다
                for (final t in p.tags.take(2)) ...[
                  const SizedBox(width: 3),
                  AppIcon(AppIcons.memoTag(t),
                      size: 13, color: _catIconInk(type)),
                ],
              ]),
            ),
          )),
          if (overflow > 0) Padding(
            padding: const EdgeInsets.only(left: AppSpacing.xs),
            child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm, vertical: 3),
              decoration: const BoxDecoration(
                color: AppColors.bgAlt,
                borderRadius: AppRadius.brPill,
              ),
              child: Text('+$overflow',
                  style: AppTextStyles.mono(11, FontWeight.w700,
                      color: AppColors.ink2)),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          const AppIcon(AppIcons.chevronRight,
              size: AppIconSize.sm, color: AppColors.ink3),
        ]),
      ),
    );
  }
}

// ── 카테고리 상세 바텀시트 ─────────────────────────────────────
// 바텀시트는 border-radius 유지
//
// 이 시트에서 바로 **날짜 변경 · 삭제 · 일괄 처리**를 한다 (2026-10-19 사용자 요청:
// "날짜를 잘못 입력했더니 수정을 한마리 한마리 하기가 너무 어렵네"). 여러 마리를
// 한꺼번에 적다 날짜를 잘못 고르면, 전에는 개체마다 기록 화면에 들어가 하나씩 고쳐야 했다.
//
// - 기록 줄의 ⋯ → 그 기록 하나의 날짜 변경 / 내용 수정(상세 화면) / 삭제
// - '선택' → 체크해서 여러 건을 한 번에 날짜 변경(주 버튼) · 삭제
//
// 일괄 처리는 서버 한 트랜잭션이다(`/records/bulk-*`) — 중간에 실패해도 반만 옮겨진
// 상태가 남지 않는다. 날짜만 바뀌고 기록한 시각은 그대로다.
//
// ⚠️ 목록은 넘겨받은 값이 아니라 [homeDayRecordsProvider] 를 **직접 본다**. 날짜를
// 옮기거나 지우면 이 날에서 빠져야 하는데, 넘겨받은 리스트는 시트가 열린 순간의 사본이다.
class _CategoryDetailSheet extends ConsumerStatefulWidget {
  final String dateStr;
  final String type;
  final String label;

  /// 시트를 연 순간의 기록. 새로 불러오는 동안만 쓴다.
  final List<RecentRecord> records;

  const _CategoryDetailSheet({
    required this.dateStr,
    required this.type,
    required this.label,
    required this.records,
  });

  static String _translateFeedingSummary(String raw) {
    if (raw.isEmpty) return raw;
    final parts = raw.split(' ');
    parts[0] = FoodType.labelForCode(parts[0]);
    return parts.join(' ');
  }

  @override
  ConsumerState<_CategoryDetailSheet> createState() =>
      _CategoryDetailSheetState();
}

class _CategoryDetailSheetState extends ConsumerState<_CategoryDetailSheet> {
  bool _selecting = false;
  final Set<int> _selected = {}; // 한 시트는 한 종류뿐이라 id 만으로 구분된다
  bool _busy = false;

  List<RecentRecord> get _records =>
      ref
          .watch(homeDayRecordsProvider(widget.dateStr))
          .valueOrNull
          ?.where((r) => r.recordType == widget.type)
          .toList() ??
      widget.records;

  // ── 동작 ───────────────────────────────────────────────────
  Future<DateTime?> _pickDate() {
    final today = DateTime.now();
    final current = DateTime.parse(widget.dateStr);
    return showDatePicker(
      context: context,
      initialDate: current.isAfter(today) ? today : current,
      firstDate: DateTime(today.year - 5),
      lastDate: today,
      helpText: '옮길 날짜 선택',
    );
  }

  Future<void> _move(List<RecentRecord> recs) async {
    if (recs.isEmpty || _busy) return;
    final date = await _pickDate();
    if (date == null || !mounted) return;
    final from = DateTime.parse(widget.dateStr);
    if (DateUtils.isSameDay(date, from)) return; // 같은 날로 옮기면 할 일이 없다
    await _run(
      () => ref.read(recordRepositoryProvider).bulkMoveRecords(recs, date),
      recs,
      '${recs.length}건을 ${date.month}.${date.day}로 옮겼어요',
    );
  }

  Future<void> _delete(List<RecentRecord> recs) async {
    if (recs.isEmpty || _busy) return;
    // 메이팅은 양쪽 개체에 같이 걸린 기록이고, 산란은 알 칸·해칭이 딸려 있다 —
    // 지우면 그쪽도 같이 사라진다는 걸 먼저 말한다.
    final extra = switch (widget.type) {
      'MATING' => '\n상대 개체 쪽 기록에서도 함께 사라집니다.',
      'LAYING' => '\n딸린 알·해칭 기록도 함께 지워집니다.',
      _ => '',
    };
    final ok = await ConfirmModal.show(
      context,
      title: '기록 삭제',
      message: recs.length == 1
          ? '이 기록을 삭제할까요?\n삭제하면 복구할 수 없습니다.$extra'
          : '기록 ${recs.length}건을 삭제할까요?\n삭제하면 복구할 수 없습니다.$extra',
      confirmLabel: '삭제',
      isDangerous: true,
    );
    if (!ok || !mounted) return;
    await _run(
      () => ref.read(recordRepositoryProvider).bulkDeleteRecords(recs),
      recs,
      '${recs.length}건을 삭제했어요',
    );
  }

  Future<void> _run(Future<void> Function() op, List<RecentRecord> recs,
      String doneMsg) async {
    setState(() => _busy = true);
    try {
      await op();
      for (final id in recs.map((r) => r.petId).whereType<int>().toSet()) {
        invalidatePetRecords(ref, id);
      }
      // 메이팅은 상대 개체 목록에도 걸려 있는데 여기엔 대표 개체 하나만 온다
      if (widget.type == 'MATING') ref.invalidate(matingListProvider);
      if (!mounted) return;
      showToast(context, doneMsg, type: ToastType.success);
      setState(() {
        _selected.clear();
        _selecting = false;
      });
      // 이 날의 이 종류가 다 빠졌으면 시트에 남을 게 없다
      final left = await ref.read(homeDayRecordsProvider(widget.dateStr).future);
      if (mounted && !left.any((r) => r.recordType == widget.type)) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) showToast(context, '처리하지 못했어요: $e', type: ToastType.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toggle(RecentRecord r) => setState(() {
        if (!_selected.remove(r.id)) _selected.add(r.id);
      });

  /// 개체 이름을 누르면 그 개체의 기록을 통째로 넣거나 뺀다.
  void _togglePet(List<RecentRecord> recs) => setState(() {
        final all = recs.every((r) => _selected.contains(r.id));
        for (final r in recs) {
          all ? _selected.remove(r.id) : _selected.add(r.id);
        }
      });

  @override
  Widget build(BuildContext context) {
    final records = _records;
    // 다른 경로로 사라진 기록이 선택에 남아 있지 않게
    _selected.retainAll(records.map((r) => r.id));
    // 메이팅은 한 기록이 암수 개체마다 한 줄씩 온다(같은 id) — 건수·삭제·날짜 변경은
    // 기록 단위라 id 로 한 번만 센다. 줄 하나를 고르면 상대 줄도 같이 골라진다(같은 기록)
    final seen = <int>{};
    final chosen = records
        .where((r) => _selected.contains(r.id) && seen.add(r.id))
        .toList();
    final recordCount = records.map((r) => r.id).toSet().length;

    final Map<String, List<RecentRecord>> petGroups = {};
    for (final r in records) {
      final key = r.petId?.toString() ?? r.petName;
      petGroups.putIfAbsent(key, () => []).add(r);
    }
    final petKeys = petGroups.keys.toList();
    final allSelected =
        records.isNotEmpty && chosen.length == recordCount;
    final tagLabels = {
      for (final t in ref.watch(memoTagsProvider).valueOrNull ??
          const <MemoTag>[])
        t.code: t.labelKo,
    };

    return AppSheet(
      title: widget.label,
      // 맥락 한 줄 — 몇 마리의 몇 건인지 **먼저** 말해준다. 목록이 시트 높이를
      // 넘길 때 "아래가 더 있나"를 스크롤 막대와 함께 이 숫자가 받쳐준다.
      subtitle: petKeys.length > 1
          ? '개체 ${petKeys.length}마리 · 기록 $recordCount건'
          : null,
      // 화면을 다 덮지 않게 시트 자체의 상한을 낮춘다 (2026-10-16 사용자 요청:
      // "화면 전체를 채우는건 별로"). 넘치는 기록은 시트 본문 스크롤 하나로 본다 —
      // 안쪽에 높이 제한 리스트를 다시 넣으면 아래 ⚠️ 의 이중 스크롤로 돌아간다.
      // 선택 중엔 주 버튼이 한 줄을 먹으므로 그만큼만 더 연다.
      maxHeightFactor: _selecting ? 0.65 : 0.55,
      // 주 버튼은 선택 중에만 — **날짜 변경**이 주 동작이다(이 기능이 생긴 이유).
      // 삭제는 위 도구줄의 경고색 글자 버튼이다: 시트 규칙상 주 버튼은 하나다.
      primaryLabel: _selecting
          ? (chosen.isEmpty ? '날짜 변경' : '${chosen.length}건 날짜 변경')
          : null,
      onPrimary: chosen.isEmpty ? null : () => _move(chosen),
      busy: _busy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SelectToolbar(
            selecting: _selecting,
            selectedCount: chosen.length,
            allSelected: allSelected,
            busy: _busy,
            onStart: () => setState(() => _selecting = true),
            onDone: () => setState(() {
              _selecting = false;
              _selected.clear();
            }),
            onToggleAll: () => setState(() {
              allSelected
                  ? _selected.clear()
                  : _selected.addAll(records.map((r) => r.id));
            }),
            onDelete: chosen.isEmpty ? null : () => _delete(chosen),
          ),
          const SizedBox(height: AppSpacing.sm),
          // 개체별 기록 줄이 제 면을 안 들고 있어 카드 한 겹을 씌운다.
          SheetCard(
            // ⚠️ 전에는 여기 `ConstrainedBox(화면 55%)` + `ListView(shrinkWrap)` 가
            // 들어 있었다. [AppSheet] 의 본문이 **이미 스크롤**이라 스크롤이 두 겹이
            // 됐고, 바깥은 90% 까지 커질 수 있는데 안쪽 리스트가 55% 에서 먼저
            // 잘려서 — 끌어도 시트는 안 커지고 안쪽만 조용히 밀리는 상태였다.
            // 그래서 "밑으로 내려야 하는데 스크롤이 비가시적"으로 읽혔다.
            // 스크롤은 시트 하나에 맡기고 여기선 길이만큼 쌓는다.
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < petKeys.length; i++) ...[
                  if (i > 0)
                    const Divider(
                        height: 1, thickness: 1, color: AppColors.line),
                  _SheetPetRow(
                    type: widget.type,
                    records: petGroups[petKeys[i]]!,
                    petId: int.tryParse(petKeys[i]),
                    translateFeeding:
                        _CategoryDetailSheet._translateFeedingSummary,
                    selecting: _selecting,
                    selected: _selected,
                    onToggle: _toggle,
                    onTogglePet: () => _togglePet(petGroups[petKeys[i]]!),
                    tagLabels: tagLabels,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 시트 본문 맨 위 한 줄 — 평소엔 '선택', 선택 중엔 전체 선택 · 삭제 · 완료.
class _SelectToolbar extends StatelessWidget {
  final bool selecting;
  final int selectedCount;
  final bool allSelected;
  final bool busy;
  final VoidCallback onStart;
  final VoidCallback onDone;
  final VoidCallback onToggleAll;
  final VoidCallback? onDelete;

  const _SelectToolbar({
    required this.selecting,
    required this.selectedCount,
    required this.allSelected,
    required this.busy,
    required this.onStart,
    required this.onDone,
    required this.onToggleAll,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    if (!selecting) {
      return Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: busy ? null : onStart,
          icon: const Icon(Icons.checklist, size: AppIconSize.sm),
          label: const Text('선택'),
        ),
      );
    }
    return Row(
      children: [
        TextButton.icon(
          onPressed: busy ? null : onToggleAll,
          icon: Icon(
              allSelected ? Icons.check_box : Icons.check_box_outline_blank,
              size: AppIconSize.sm),
          label: Text(selectedCount == 0 ? '전체 선택' : '$selectedCount건 선택'),
        ),
        const Spacer(),
        TextButton(
          onPressed: busy ? null : onDelete,
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          child: const Text('삭제'),
        ),
        TextButton(
          onPressed: busy ? null : onDone,
          child: const Text('완료'),
        ),
      ],
    );
  }
}

/// 카테고리 시트의 개체 한 줄.
///
/// **행 전체가 그 개체의 해당 기록 상세로 가는 버튼이다** — 개체 상세가 아니다
/// (2026-10-15 사용자 요청: "급여-핑핑 클릭하면 핑핑의 급여기록상세화면으로").
/// 이 시트에 들어온 사람은 이미 '어떤 날의 어떤 기록'을 보고 있어서, 개체
/// 홈으로 보내면 거기서 다시 기록 종류를 찾아 들어가야 한다.
///
/// 선택 중에는 이동하지 않는다 — 기록 줄은 체크, 개체 이름은 그 개체 전체 체크다.
class _SheetPetRow extends StatelessWidget {
  final String type;
  final List<RecentRecord> records;
  final int? petId;
  final String Function(String) translateFeeding;
  final bool selecting;
  final Set<int> selected;
  final ValueChanged<RecentRecord> onToggle;
  final VoidCallback onTogglePet;

  /// 메모 분류 코드 → 한글 이름(서버 `memo_tag_cd`). 못 받았으면 코드 그대로 쓴다.
  final Map<String, String> tagLabels;

  const _SheetPetRow({
    required this.type,
    required this.records,
    required this.petId,
    required this.translateFeeding,
    required this.selecting,
    required this.selected,
    required this.onToggle,
    required this.onTogglePet,
    this.tagLabels = const {},
  });

  @override
  Widget build(BuildContext context) {
    final path = petId == null ? null : recordDetailPath(petId!, type);
    final petAllSelected = records.every((r) => selected.contains(r.id));

    return GestureDetector(
      // 이름 글자만이 아니라 **줄 전체**가 탭 타겟이다. 전에는 개체 이름
      // 글자에만 제스처가 걸려 있어 기록 줄을 눌러도 아무 일이 없었다.
      behavior: HitTestBehavior.opaque,
      onTap: selecting
          ? onTogglePet
          : path == null
              ? null
              : () {
                  Navigator.of(context).pop();
                  // 개체 상세를 밑에 깔고 기록 상세를 올린다 — 뒤로가기가 홈이 아니라
                  // 그 개체 상세로 가야 한다 (2026-11-05 사용자 요청). 한 번 더 뒤로면 홈.
                  context.push('/pets/$petId');
                  context.push(path);
                },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selecting)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: Icon(
                  petAllSelected
                      ? Icons.check_box
                      : Icons.check_box_outline_blank,
                  size: AppIconSize.sm,
                  color: petAllSelected
                      ? AppColors.brandAction
                      : AppColors.ink3,
                ),
              )
            else
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(top: 5, right: AppSpacing.sm),
                decoration: BoxDecoration(
                    // 개체색이던 점. 이 시트는 한 카테고리의 기록만 모아
                    // 보여주므로, 점이 나를 수 있는 정보는 '무슨 기록이냐'다.
                    color: _CategoryRow._catIconInk(type),
                    shape: BoxShape.circle),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(records.first.petName,
                      style: AppTextStyles.caption
                          .copyWith(fontWeight: FontWeight.w700,
                              color: AppColors.ink)),
                  const SizedBox(height: 3),
                  ...records.map((r) => _recordLine(r)),
                ],
              ),
            ),
            if (path != null && !selecting)
              const Padding(
                padding: EdgeInsets.only(left: AppSpacing.sm, top: 2),
                child: AppIcon(AppIcons.chevronRight,
                    size: AppIconSize.sm, color: AppColors.ink3),
              ),
          ],
        ),
      ),
    );
  }

  Widget _recordLine(RecentRecord r) {
    final hasMemo = r.memo != null && r.memo!.isNotEmpty;
    final rawSummary =
        r.recordType == 'FEEDING' ? translateFeeding(r.summary) : r.summary;
    final display = [
      if (rawSummary.isNotEmpty) rawSummary,
      if (hasMemo) r.memo!,
    ].join('  ·  ');
    final isSel = selected.contains(r.id);

    final body = Text(
      display,
      style: AppTextStyles.label.copyWith(
          letterSpacing: 0,
          color: isSel ? AppColors.ink : AppColors.ink2),
      overflow: TextOverflow.ellipsis,
      maxLines: 2,
    );
    // 메모 분류는 글 앞에 알약으로 — 분류를 고른 보람이 목록에서 보여야 한다
    // (2026-11-03 사용자 요청). 분류 없는 메모는 전과 같다.
    final Widget text = r.tags.isEmpty
        ? body
        : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final t in r.tags) ...[
              MemoTagPill(code: t, label: tagLabels[t] ?? t),
              const SizedBox(width: AppSpacing.xs),
            ],
            Expanded(child: body),
          ]);

    if (selecting) {
      // 한 개체에 같은 종류가 여러 건이면 그중 일부만 고를 수 있어야 한다
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onToggle(r),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Icon(isSel ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 16,
                color: isSel ? AppColors.brandAction : AppColors.ink3),
            const SizedBox(width: AppSpacing.xs),
            Expanded(child: text),
          ]),
        ),
      );
    }
    // 기록 한 건의 날짜 변경·삭제는 '선택' 모드에서 한다 — 줄마다 ⋯ 메뉴를 두면
    // 시트가 지저분해진다(2026-10-28 사용자 요청으로 제거).
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: text,
    );
  }
}

class _CalendarGrid extends StatelessWidget {
  final DateTime month;
  final List<CalendarDay> days;

  /// 'YYYY-MM-DD' → 그 날의 기념일. 기록이 아니라 파생값이라 [days] 와 따로 온다.
  final Map<String, List<Anniversary>> anniversaries;
  final DateTime today;
  final String? selDate;
  final ValueChanged<String> onSelect;

  const _CalendarGrid({
    required this.month,
    required this.days,
    required this.anniversaries,
    required this.today,
    required this.selDate,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final recordMap = {for (final d in days) d.date: d.categories};

    final firstDay = DateTime(month.year, month.month, 1);
    final startOffset = firstDay.weekday % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final ym = '${month.year}-${month.month.toString().padLeft(2, '0')}';

    final cells = <Widget>[
      for (int i = 0; i < startOffset; i++) const SizedBox(),
      for (int d = 1; d <= daysInMonth; d++)
        _DayCell(
          day: d,
          dateStr: '$ym-${d.toString().padLeft(2, '0')}',
          categories: recordMap[
                  '$ym-${d.toString().padLeft(2, '0')}'] ??
              const [],
          anniversaries:
              anniversaries['$ym-${d.toString().padLeft(2, '0')}'] ??
                  const [],
          isToday: d == today.day &&
              month.year == today.year &&
              month.month == today.month,
          isSelected: selDate ==
              '$ym-${d.toString().padLeft(2, '0')}',
          onTap: onSelect,
        ),
    ];

    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 0.88,
      mainAxisSpacing: 2,
      children: cells,
    );
  }
}

class _DayCell extends StatelessWidget {
  final int day;
  final String dateStr;
  final List<String> categories;
  final List<Anniversary> anniversaries;
  final bool isToday;
  final bool isSelected;
  final ValueChanged<String> onTap;

  const _DayCell({
    required this.day,
    required this.dateStr,
    required this.categories,
    required this.anniversaries,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
  });

  static Color _catColor(String cat) => switch (cat) {
        'FEEDING'  => AppColors.catFeedInk,
        'WEIGHT'   => AppColors.catWeightInk,
        'CLEANING' => AppColors.catCleanInk,
        'MEMO'     => AppColors.catMemoInk,
        'MATING'   => AppColors.catMatingInk,
        'LAYING'   => AppColors.catLayingInk,
        _ => AppColors.ink3,
      };

  /// 이 날 찍을 기념일 종류 (해칭 먼저, 중복 제거)
  List<AnniversaryKind> get _annivKinds {
    final kinds = anniversaries.map((a) => a.kind).toSet().toList();
    kinds.sort((a, b) => a.index.compareTo(b.index));
    return kinds;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onTap(dateStr),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // 선택일은 `AppColors.primary`(먹색 #121A15) 정사각형이었다. 검은 블록은
          // 눌린 것보다 **꺼진 것**처럼 보이고, 테마의 유일한 강조색이 에메랄드인데
          // 그 강조가 달력에만 없었다. 선택 = 브랜드 **원**, 오늘 = 연녹 원으로
          // 두 단계를 만든다(둘 다 해당하면 선택이 이긴다 — 더 최근의 내 동작).
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isSelected
                  ? AppColors.brandAction
                  : isToday
                      ? AppColors.brandTint
                      : Colors.transparent,
            ),
            child: Text(
              '$day',
              style: AppTextStyles.label.copyWith(
                color: isSelected
                    ? AppColors.bg
                    : isToday
                        ? AppColors.brandTintInk
                        : AppColors.ink,
              ),
            ),
          ),
          const SizedBox(height: 4),
          if (categories.isNotEmpty || anniversaries.isNotEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // 기념일 먼저 — 같은 날 여러 마리여도 종류당 하나만 찍는다.
                // 셀이 한 줄뿐이라 마릿수까지 세면 점이 밀려 안 보인다.
                for (final kind in _annivKinds)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: AnniversaryMark(kind: kind, size: 9),
                  ),
                ...categories
                    .take(3 - _annivKinds.length)
                    .map((c) => Container(
                          width: 4,
                          height: 4,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: _catColor(c),
                            shape: BoxShape.circle,
                          ),
                        )),
              ],
            )
          else
            const SizedBox(height: 8),
        ],
      ),
    );
  }
}

// ── 년/월 피커 바텀시트 (바텀시트 — border-radius 유지) ──────────
class _YearMonthPicker extends StatefulWidget {
  final DateTime current;
  final DateTime maxDate;

  const _YearMonthPicker({required this.current, required this.maxDate});

  @override
  State<_YearMonthPicker> createState() => _YearMonthPickerState();
}

class _YearMonthPickerState extends State<_YearMonthPicker> {
  late int _year;
  late int _month;

  static const _monthNames = [
    '1월','2월','3월','4월','5월','6월',
    '7월','8월','9월','10월','11월','12월',
  ];

  @override
  void initState() {
    super.initState();
    _year = widget.current.year;
    _month = widget.current.month;
  }

  bool _isDisabled(int m) =>
      _year > widget.maxDate.year ||
      (_year == widget.maxDate.year && m > widget.maxDate.month);

  @override
  Widget build(BuildContext context) {
    return AppSheet(
      title: '연·월 선택',
      // 연도 줄과 월 그리드를 흰 카드 위에. 월 칩이 연회색(bg2)이라 바탕이
      // 같은 연회색이면 안 고른 칩들이 통째로 사라져 보인다.
      child: SheetCard(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 연도 선택
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GestureDetector(
                onTap: () => setState(() => _year--),
                child: const Icon(Icons.chevron_left, size: 24, color: AppColors.textSecondary),
              ),
              const SizedBox(width: 32),
              Text('$_year년',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              const SizedBox(width: 32),
              GestureDetector(
                onTap: _year < widget.maxDate.year ? () => setState(() => _year++) : null,
                child: AppIcon(AppIcons.chevronRight,
                    size: 24,
                    color: _year < widget.maxDate.year ? AppColors.textSecondary : AppColors.divider),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // 월 그리드 (4x3) — 직각 버튼
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.0,
            children: List.generate(12, (i) {
              final m = i + 1;
              final disabled = _isDisabled(m);
              final selected = m == _month && _year == widget.current.year;
              return GestureDetector(
                onTap: disabled ? null : () => Navigator.of(context).pop(DateTime(_year, m)),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: AppRadius.brMd,
                    color: selected ? AppColors.primary : AppColors.bg2,
                    border: Border.all(
                      color: selected ? AppColors.primary : AppColors.border,
                    ),
                  ),
                  child: Text(
                    _monthNames[i],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: disabled
                          ? AppColors.textDisabled
                          : selected
                              ? Colors.white
                              : AppColors.textPrimary,
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
        ),
      ),
    );
  }
}
