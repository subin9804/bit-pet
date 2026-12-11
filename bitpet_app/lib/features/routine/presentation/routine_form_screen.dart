import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/app_search_field.dart';
import '../../../core/widgets/app_toggle.dart';
import '../../../core/widgets/pet_avatar.dart';
import '../../../core/widgets/species_filter_chips.dart';
import '../../../core/widgets/step_shell.dart';
import '../../../core/widgets/toast_message.dart';
import '../../pet/data/models/pet_models.dart';
import '../../pet/providers/pet_provider.dart';
import '../data/models/routine_models.dart';
import '../data/routine_repository.dart';
import '../providers/routine_provider.dart';
import '../../../core/theme/app_dimens.dart';

// ════════════════════════════════════════════════════════════════
// 02ds · 루틴 등록 — 5단계 스텝 위저드
// 1) 타입+이름  2) 대상 개체  3) 반복 주기+시작일  4) 알림  5) 확인
// ════════════════════════════════════════════════════════════════

// ── 루틴 타입 색·라벨 ────────────────────────────────────────────────────────

const _rtypeBg = {
  RoutineType.FEEDING:  AppColors.petPeach,
  RoutineType.CLEANING: AppColors.petSky,
  RoutineType.WEIGHT:   AppColors.petClay,
  RoutineType.CUSTOM:   AppColors.petLilac,
};

const _rtypeInk = {
  RoutineType.FEEDING:  AppColors.petPeachInk,
  RoutineType.CLEANING: AppColors.petSkyInk,
  RoutineType.WEIGHT:   AppColors.petClayInk,
  RoutineType.CUSTOM:   AppColors.petLilacInk,
};

const _rtypeLabel = {
  RoutineType.FEEDING:  '급여',
  RoutineType.CLEANING: '청소',
  RoutineType.WEIGHT:   '체중',
  RoutineType.CUSTOM:   '사용자 정의',
};

const _rtypeDefaultTitle = {
  RoutineType.FEEDING:  '급여',
  RoutineType.CLEANING: '사육장 청소',
  RoutineType.WEIGHT:   '체중 측정',
  RoutineType.CUSTOM:   '',
};

// ── 반복 주기 모드 ────────────────────────────────────────────────────────────

enum _CycleMode { interval, weekday, monthday }

const _weekKo = ['일', '월', '화', '수', '목', '금', '토'];

const _intervalPresets = [
  (1, '매일'), (2, '2일'), (3, '3일'), (7, '주 1회'), (14, '2주'), (30, '월 1회'),
];

// ════════════════════════════════════════════════════════════════

class RoutineFormScreen extends ConsumerStatefulWidget {
  final Routine? initialRoutine;
  const RoutineFormScreen({super.key, this.initialRoutine});

  @override
  ConsumerState<RoutineFormScreen> createState() => _RoutineFormScreenState();
}

class _RoutineFormScreenState extends ConsumerState<RoutineFormScreen> {
  // ── 상태 ────────────────────────────────────────────────────────────────────
  RoutineType _type = RoutineType.FEEDING;
  late final TextEditingController _titleCtrl;
  bool _titleEdited = false;

  Set<int> _petIds = {};
  String _petQuery = '';

  /// 선택된 종 필터의 speciesId. null = 전체.
  ///
  /// ⚠️ 전에는 'gecko'/'snake'/'lizard' 세 개를 **하드코딩**하고 종 이름에
  /// '게코'·'도마뱀' 이 들어 있는지로 걸렀다. 내 개체가 햄스터와 크레스티드
  /// 게코뿐이어도 칩 넷이 그대로 떠 있고 그중 둘은 눌러도 빈 목록이었다.
  /// 종은 서버 코드표에서 오는 값이라 앱이 이름 조각으로 알아맞힐 일이 아니다 —
  /// '내 개체' 탭처럼 **실제로 가진 종만** 칩으로 띄운다.
  int? _petSpeciesId;
  int? _petGroupId;

  _CycleMode _cycleMode = _CycleMode.interval;
  int _interval = 3;
  Set<int> _weekdays = {1, 3, 5}; // 0=일~6=토
  Set<int> _monthDays = {1}; // 1~31, 32=말일

  String _startDate = _todayIso();

  int _alarmHour   = 9;
  int _alarmMinute = 0;
  bool _alarmOn    = true;

  /// 사용자가 알림 단계를 실제로 만졌는가.
  ///
  /// 수정 폼은 마지막 '확인' 단계로 바로 열려서 **이름만 고치고 저장하는 게 흔하다**.
  /// 그때 폼 기본값 09:00 이 그대로 서버로 나가면 원래 시간이 소리 없이 사라진다.
  /// 안 만졌으면 서버가 준 값을 그대로 돌려보낸다.
  bool _alarmTouched = false;

  /// 완료할 때 기록을 남길지. 끄면 오늘 할 일에서 체크만 한다 (2026-12-04).
  /// 체중 루틴은 값을 남기는 게 목적이라 스위치를 숨기고 늘 켠다.
  bool _recordOn = true;
  bool get _recordForSave => _type == RoutineType.WEIGHT || _recordOn;

  void _toggleRecord() {
    setState(() => _recordOn = !_recordOn);
    ToastMessage.show(
      context,
      _recordOn ? '완료하면 캘린더와 개체 기록에 남아요' : '완료해도 체크만 하고 기록은 남기지 않아요',
      type: ToastType.info,
    );
  }

  // ── 헬퍼 ─────────────────────────────────────────────────────────────────
  static String _todayIso() {
    final d = DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  }

  Color get _typeBg  => _rtypeBg[_type]!;
  Color get _typeInk => _rtypeInk[_type]!;

  String get _alarmTime =>
      '${_alarmHour.toString().padLeft(2,'0')}:${_alarmMinute.toString().padLeft(2,'0')}';

  /// 저장할 알림 시간. 알림을 껐으면 null.
  ///
  /// 알림 단계를 안 만졌고 서버에 원래 값이 있으면 **그 값을 그대로** 보낸다.
  /// 화면에 뜬 숫자(= 못 읽었을 때는 기본값 9시)를 무조건 믿고 쓰지 않는다는 뜻이다.
  String? get _alarmTimeForSave {
    if (!_alarmOn) return null;
    if (!_alarmTouched) {
      final original = widget.initialRoutine?.alarmTime;
      if (original != null) return original;
    }
    return _alarmTime;
  }

  String get _cycleSummaryFull {
    switch (_cycleMode) {
      case _CycleMode.interval:
        final preset = _intervalPresets.where((p) => p.$1 == _interval);
        return preset.isNotEmpty ? preset.first.$2 : '${_interval}일마다';
      case _CycleMode.weekday:
        if (_weekdays.isEmpty) return '요일 미선택';
        if (_weekdays.length == 7) return '매일';
        final sorted = _weekdays.toList()..sort();
        return sorted.map((d) => _weekKo[d]).join('·');
      case _CycleMode.monthday:
        if (_monthDays.isEmpty) return '날짜 미선택';
        final sorted = _monthDays.toList()..sort();
        return '매월 ${sorted.map((d) => d == 32 ? '말일' : '${d}일').join('·')}';
    }
  }

  /// ⚠️ 예전엔 이 값 하나만 서버로 나가서 월·수·금이 1(=매일), 매월 N일이 30(=월 1회)으로
  /// 뭉개졌다. 요일·날짜 모드의 cycleDays 는 이제 미루기 프리셋의 '한 주기' 길이일 뿐이고
  /// (서버도 7/30 으로 다시 맞춘다), 실제 일정은 [_cycle] 의 요일·날짜가 정한다.
  int get _cycleDays {
    switch (_cycleMode) {
      case _CycleMode.interval: return _interval;
      case _CycleMode.weekday:  return 7;
      case _CycleMode.monthday: return 30;
    }
  }

  RoutineCycle get _cycle => RoutineCycle(
        mode: switch (_cycleMode) {
          _CycleMode.interval => RoutineCycleMode.INTERVAL,
          _CycleMode.weekday  => RoutineCycleMode.WEEKDAY,
          _CycleMode.monthday => RoutineCycleMode.MONTHDAY,
        },
        cycleDays: _cycleDays,
        daysOfWeek: (_weekdays.map(RoutineCycle.isoFromAppWeekday).toList()..sort()),
        daysOfMonth: (_monthDays.toList()..sort()),
      );

  String _fmtDate(String iso) {
    if (iso.isEmpty) return '—';
    final parts = iso.split('-');
    if (parts.length != 3) return iso;
    final y = parts[0], m = parts[1], d = parts[2];
    final wd = _weekKo[DateTime(int.parse(y), int.parse(m), int.parse(d)).weekday % 7];
    return '$y.$m.$d ($wd)';
  }

  void _pickType(RoutineType ty) {
    setState(() {
      _type = ty;
      if (!_titleEdited) _titleCtrl.text = _rtypeDefaultTitle[ty]!;
    });
  }

  bool get _isEditing => widget.initialRoutine != null;

  @override
  void initState() {
    super.initState();
    final r = widget.initialRoutine;
    if (r != null) {
      _type        = r.routineType;
      _titleCtrl   = TextEditingController(text: r.title);
      _titleEdited = true;
      _petIds      = Set<int>.from(r.petIds);
      // 반복 방식까지 되살린다. 간격 값만 넣으면 요일 루틴이 '7일마다'로 열려
      // 그대로 저장하는 순간 요일 선택이 사라진다.
      switch (r.cycle.mode) {
        case RoutineCycleMode.INTERVAL:
          _cycleMode = _CycleMode.interval;
          _interval  = r.cycleDays;
        case RoutineCycleMode.WEEKDAY:
          _cycleMode = _CycleMode.weekday;
          if (r.cycle.daysOfWeek.isNotEmpty) {
            _weekdays = r.cycle.daysOfWeek.map(RoutineCycle.appWeekdayFromIso).toSet();
          }
        case RoutineCycleMode.MONTHDAY:
          _cycleMode = _CycleMode.monthday;
          if (r.cycle.daysOfMonth.isNotEmpty) {
            _monthDays = r.cycle.daysOfMonth.toSet();
          }
      }
      // `alarmTime` 은 모델에서 이미 "HH:mm" 으로 정규화돼 들어온다.
      // 그래도 파싱이 실패하면 시각을 건드리지 않고 넘어간다 — 여기서 9시를
      // 채워 넣으면 그게 그대로 저장돼 원래 시간을 지운다(`_alarmTimeForSave` 참고).
      final parts = r.alarmTime?.split(':') ?? const [];
      if (parts.length >= 2) {
        final h = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        if (h != null && m != null) {
          _alarmHour   = h;
          _alarmMinute = m;
        }
      }
      _alarmOn = r.isAlarmEnabled;
      _recordOn = r.recordEnabled;
      // 수정 폼은 서버의 시작일을 그대로 띄운다. 기본값(오늘)을 남겨두면 '시작일'
      // 요약줄이 거짓을 말하고, 저장 시 그 오늘이 그대로 나가 일정이 되감긴다.
      final sd = r.startDate?.toLocal();
      if (sd != null) {
        _startDate = '${sd.year}-${sd.month.toString().padLeft(2, '0')}'
            '-${sd.day.toString().padLeft(2, '0')}';
      }
    } else {
      _titleCtrl = TextEditingController(text: '급여');
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  // ── 제출 ──────────────────────────────────────────────────────────────────
  Future<void> _submit() async {
    if (_isEditing) {
      await ref.read(routineRepositoryProvider).updateRoutine(
        widget.initialRoutine!.id,
        {
          'routineType': _type.name,
          'title': _titleCtrl.text.trim(),
          ..._cycle.toJson(),   // cycleDays + cycleMode + daysOfWeek/daysOfMonth
          'alarmTime': _alarmTimeForSave,
          'alarmEnabled': _alarmOn,
          'recordEnabled': _recordForSave,
          'petIds': _petIds.toList(),
          // 시작일을 바꿨으면 다음 예정일도 같이 옮겨야 한다. 이 필드가 없던 동안은
          // 수정으로 알림 일정을 바꿀 방법이 아예 없었다.
          // 서버는 기존 시작일과 같으면 무시하므로 매번 보내도 안전하다.
          if (DateTime.tryParse(_startDate) != null)
            'startAt': DateTime.parse(_startDate).toUtc().toIso8601String(),
        },
      );
    } else {
      await ref.read(routineRepositoryProvider).createRoutine(
        CreateRoutineRequest(
          routineType: _type,
          title: _titleCtrl.text.trim(),
          cycleDays: _cycleDays,
          cycle: _cycle,
          alarmTime: _alarmTimeForSave,
          alarmEnabled: _alarmOn,
          petIds: _petIds.toList(),
          startAt: DateTime.tryParse(_startDate),
          recordEnabled: _recordForSave,
        ),
      );
    }
    if (mounted) {
      ref.read(routineListProvider.notifier).load();
      ToastMessage.show(
        context,
        _isEditing ? '루틴이 수정되었습니다!' : '루틴이 등록되었습니다!',
        type: ToastType.success,
      );
      context.pop();
    }
  }

  // ── 스텝 ──────────────────────────────────────────────────────────────────
  List<StepConfig> get _steps => [
    // Step 1 · 타입+이름
    StepConfig(
      title: '어떤 루틴인가요?',
      desc: '종류를 고르고 이름을 정해요.',
      valid: () => _titleCtrl.text.trim().isNotEmpty,
      render: (_) => ListenableBuilder(
        listenable: _titleCtrl,
        builder: (_, __) => Column(
          children: [
            SField(
              label: '루틴 타입',
              child: GridView.count(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 3.0,
                children: RoutineType.values.map((ty) {
                  final on = _type == ty;
                  return GestureDetector(
                    onTap: () => _pickType(ty),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      // **고른 것은 브랜드색이 말한다** — [AppDecor.cardSelected] 와 같은 짝.
                      //
                      // ⚠️ 전에는 선택 시 바탕·테두리가 **루틴 타입색**(급여=복숭아,
                      // 청소=하늘…)이었다. 타일 네 개가 각자 다른 색으로 선택을
                      // 표시하니 "골랐다"는 상태가 색마다 달라 보였고, 같은 타입색이
                      // 아래 미리보기 카드에서는 '종류 표시'로 쓰여 한 화면에서
                      // 같은 색이 두 가지 뜻을 가졌다.
                      decoration: BoxDecoration(
                        color: on ? AppColors.brandTintSoft : AppColors.surface,
                        borderRadius: AppRadius.brMd,
                        border: Border.all(
                          color: on ? AppColors.brandAction : AppColors.line,
                          width: on ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            // 아이콘 바탕은 **항상** 타입색이다 — 이건 상태가 아니라
                            // 종류다. 선택 시 흰색으로 뒤집으면 고른 순간 종류색이
                            // 사라져 네 타일 중 무엇을 골랐는지 아이콘 모양으로만 남는다.
                            decoration: BoxDecoration(
                              color: _rtypeBg[ty]!,
                              borderRadius: AppRadius.brMd,
                            ),
                            child: RecordTypeIcon(ty.name, size: 16, color: AppColors.primary),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _rtypeLabel[ty]!,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            SField(
              label: '루틴 이름',
              child: PaleTextField(
                controller: _titleCtrl,
                placeholder: _type == RoutineType.CUSTOM ? '예: 탈피 체크' : _rtypeDefaultTitle[_type]!,
                onChanged: (v) => setState(() => _titleEdited = v.isNotEmpty),
              ),
            ),
            if (_type != RoutineType.WEIGHT)
              _RecordToggleRow(recordOn: _recordOn, onToggle: _toggleRecord),
          ],
        ),
      ),
    ),

    // Step 2 · 대상 개체
    StepConfig(
      title: '어떤 개체에 적용할까요?',
      desc: '여러 개체를 한 번에 선택할 수 있어요.',
      valid: () => _petIds.isNotEmpty,
      render: (_) => _PetSelectorStep(
        petIds: _petIds,
        petQuery: _petQuery,
        petSpeciesId: _petSpeciesId,
        petGroupId: _petGroupId,
        onGroupChanged: (id) => setState(() => _petGroupId = id),
        onIdsChanged: (ids) => setState(() => _petIds = ids),
        onQueryChanged: (q) => setState(() => _petQuery = q),
        onFilterChanged: (id) => setState(() => _petSpeciesId = id),
      ),
    ),

    // Step 3 · 반복 주기
    StepConfig(
      title: '얼마나 자주 반복할까요?',
      valid: () {
        if (!(_startDate.isNotEmpty)) return false;
        switch (_cycleMode) {
          case _CycleMode.interval:  return _interval >= 1;
          case _CycleMode.weekday:   return _weekdays.isNotEmpty;
          case _CycleMode.monthday:  return _monthDays.isNotEmpty;
        }
      },
      render: (_) => _CycleStep(
        cycleMode: _cycleMode,
        interval: _interval,
        weekdays: _weekdays,
        monthDays: _monthDays,
        startDate: _startDate,
        typeBg: _typeBg,
        onCycleModeChanged: (m) => setState(() => _cycleMode = m),
        onIntervalChanged: (v) => setState(() => _interval = v),
        onWeekdayToggled: (d) => setState(() {
          if (_weekdays.contains(d)) _weekdays.remove(d);
          else _weekdays.add(d);
        }),
        onMonthDayToggled: (d) => setState(() {
          if (_monthDays.contains(d)) _monthDays.remove(d);
          else _monthDays.add(d);
        }),
        onStartDateChanged: (iso) => setState(() => _startDate = iso),
        fmtDate: _fmtDate,
      ),
    ),

    // Step 4 · 알림
    StepConfig(
      title: '알림을 받을까요?',
      desc: '지정한 시간에 푸시로 알려드려요.',
      render: (_) => _AlarmStep(
        alarmHour: _alarmHour,
        alarmMinute: _alarmMinute,
        alarmOn: _alarmOn,
        cycleSummary: _cycleSummaryFull,
        onTimeChanged: (h, m) => setState(() {
          _alarmHour = h; _alarmMinute = m; _alarmTouched = true;
        }),
        onAlarmToggled: () => setState(() {
          _alarmOn = !_alarmOn; _alarmTouched = true;
        }),
      ),
    ),

    // Step 5 · 확인
    StepConfig(
      title: '루틴을 확인하세요',
      desc: '"수정"으로 각 단계를 다시 고칠 수 있어요.',
      render: (ctx) => Column(
        children: [
          // 미리보기 카드
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadius.brLg,
              border: Border.all(color: AppColors.paleLine),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: _typeBg,
                    borderRadius: AppRadius.brLg,
                  ),
                  child: RecordTypeIcon(_type.name, color: AppColors.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _titleCtrl.text.trim().isEmpty ? _rtypeLabel[_type]! : _titleCtrl.text.trim(),
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.primary),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: _typeBg,
                              borderRadius: AppRadius.brPill,
                            ),
                            child: Text(
                              '${_petIds.length}마리',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$_cycleSummaryFull · $_alarmTime',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _typeInk),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          StepSummary(
            goEdit: ctx.goEdit,
            groups: [
              StepSummaryGroup(label: '종류·이름', step: 0, rows: [
                StepSummaryRow(k: '타입', v: _rtypeLabel[_type]!),
                StepSummaryRow(k: '이름', v: _titleCtrl.text),
                if (_type != RoutineType.WEIGHT)
                  StepSummaryRow(
                      k: '기록', v: _recordOn ? '남겨요' : '체크만', muted: !_recordOn),
              ]),
              StepSummaryGroup(label: '대상 개체', step: 1, rows: [
                StepSummaryRow(k: '수', v: '${_petIds.length}마리'),
              ]),
              StepSummaryGroup(label: '반복 주기', step: 2, rows: [
                StepSummaryRow(k: '주기', v: _cycleSummaryFull),
                StepSummaryRow(k: '시작일', v: _fmtDate(_startDate)),
              ]),
              StepSummaryGroup(label: '알림', step: 3, rows: [
                StepSummaryRow(k: '시간', v: _alarmTime),
                StepSummaryRow(k: '알림', v: _alarmOn ? '켜짐' : '꺼짐', muted: !_alarmOn),
              ]),
            ],
          ),
        ],
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: StepShell(
          headerTitle: _isEditing ? '루틴 수정' : '루틴 등록',
          accentInk: _typeInk,
          steps: _steps,
          doneLabel: _isEditing ? '수정 완료' : '루틴 저장',
          initialStep: _isEditing ? _steps.length - 1 : 0,
          onDone: _submit,
          onCancel: () => context.pop(),
          confirmOnCancel: true,
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════
// Step 2 · 개체 선택 위젯
// ════════════════════════════════════════════════════════════════

class _PetSelectorStep extends ConsumerWidget {
  final Set<int> petIds;
  final String petQuery;
  final int? petSpeciesId;
  final int? petGroupId;
  final void Function(int?) onGroupChanged;
  final void Function(Set<int>) onIdsChanged;
  final void Function(String) onQueryChanged;
  final void Function(int?) onFilterChanged;

  const _PetSelectorStep({
    required this.petIds,
    required this.petQuery,
    required this.petSpeciesId,
    required this.petGroupId,
    required this.onGroupChanged,
    required this.onIdsChanged,
    required this.onQueryChanged,
    required this.onFilterChanged,
  });

  List<Pet> _filtered(List<Pet> pets) {
    final q = petQuery.toLowerCase();
    return pets.where((p) {
      final matchQ = q.isEmpty ||
          p.name.toLowerCase().contains(q) ||
          p.speciesName.toLowerCase().contains(q);
      final matchF = petSpeciesId == null || p.speciesId == petSpeciesId;
      final matchG = petGroupId == null || p.groupId == petGroupId;
      return matchQ && matchF && matchG;
    }).toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final petsAsync = ref.watch(petListProvider);

    return petsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (all) {
        final visible = _filtered(all);
        final allOn = visible.isNotEmpty && visible.every((p) => petIds.contains(p.id));

        void togglePet(int id) {
          final next = Set<int>.from(petIds);
          if (next.contains(id)) next.remove(id);
          else next.add(id);
          onIdsChanged(next);
        }

        void toggleAll() {
          final next = Set<int>.from(petIds);
          if (allOn) {
            next.removeAll(visible.map((p) => p.id));
          } else {
            next.addAll(visible.map((p) => p.id));
          }
          onIdsChanged(next);
        }

        return SField(
          label: '대상 개체',
          hint: '${petIds.length} / ${all.length}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 검색창
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: AppSearchField(
                  value: petQuery,
                  onChanged: onQueryChanged,
                ),
              ),
              // 종 필터 칩 — 칩은 앱 전체가 AppChip 하나만 쓴다.
              // ⚠️ 전에는 여기서 직접 그렸고 **선택된 칩이 먹색(primary)** 이었다.
              // 앱의 다른 선택 표시는 모두 브랜드 틴트라, 검게 찍힌 칩은 오히려
              // "비활성" 으로 읽혔다.
              SpeciesFilterChips(
                pets: all,
                selectedSpeciesId: petSpeciesId,
                onChanged: onFilterChanged,
                selectedGroupId: petGroupId,
                onGroupChanged: onGroupChanged,
              ),
              // 전체 선택
              GestureDetector(
                onTap: visible.isEmpty ? null : toggleAll,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 18,
                        height: 18,
                        // 체크/토글 on 은 브랜드 액션색이다 (먹색 아님).
                        decoration: BoxDecoration(
                          color: allOn ? AppColors.brandAction : AppColors.surface,
                          borderRadius: AppRadius.brSm,
                          border: Border.all(
                            color: allOn ? AppColors.brandAction : AppColors.line,
                            width: 1.5,
                          ),
                        ),
                        child: allOn
                            ? const Icon(Icons.check, size: 16, color: AppColors.bg)
                            : null,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        petSpeciesId == null && petGroupId == null && petQuery.isEmpty
                            ? '전체 선택'
                            : '보이는 개체 모두 선택',
                        style: AppTextStyles.caption
                            .copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
              // 개체 그리드
              if (visible.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(
                    child: Text('검색 결과가 없어요',
                        style: TextStyle(
                            fontSize: 13,
                            color: AppColors.ink3,
                            fontWeight: FontWeight.w600)),
                  ),
                )
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 0.85,
                  ),
                  itemCount: visible.length,
                  itemBuilder: (_, i) {
                    final p = visible[i];
                    final on = petIds.contains(p.id);
                    // 선택 표시는 [AppDecor.cardSelected] 와 같은 짝 —
                    // **연한 브랜드 바탕 + 진초록 1.5 테두리**.
                    //
                    // ⚠️ 전에는 바탕이 `paleBgAlt`(#F4F7F5) 였고 테두리는 그 색의
                    // 50% 알파였다. 흰 카드 위에 연회색을 깔고 테두리를 **더
                    // 연하게** 만든 꼴이라, 고른 칸이 안 고른 칸보다 오히려
                    // 흐려 보였다 — 체크 배지 하나로만 구분되는 상태였다.
                    return GestureDetector(
                      onTap: () => togglePet(p.id),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        decoration: BoxDecoration(
                          color: on
                              ? AppColors.brandTintSoft
                              : AppColors.surface,
                          borderRadius: AppRadius.brMd,
                          border: Border.all(
                            color: on
                                ? AppColors.brandAction
                                : AppColors.line,
                            width: on ? 1.5 : 1,
                          ),
                        ),
                        padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                PetAvatar(
                                  imageUrl: p.profileImageUrl,
                                  size: 46,
                                  background:
                                      on ? AppColors.bg : AppColors.bgAlt,
                                  iconColor: AppColors.ink2,
                                  subcategory: p.speciesSubcategory,
                                ),
                                if (on)
                                  Positioned(
                                    top: -4,
                                    right: -4,
                                    child: Container(
                                      width: 18,
                                      height: 18,
                                      decoration: const BoxDecoration(
                                        color: AppColors.brandAction,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.check,
                                          size: 12, color: AppColors.bg),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              p.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: AppColors.ink,
                                  letterSpacing: -0.2),
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 1),
                            Text(
                              p.speciesName,
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.ink2,
                                  fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

// ════════════════════════════════════════════════════════════════
// Step 3 · 반복 주기 위젯
// ════════════════════════════════════════════════════════════════

class _CycleStep extends StatelessWidget {
  final _CycleMode cycleMode;
  final int interval;
  final Set<int> weekdays;
  final Set<int> monthDays;
  final String startDate;
  final Color typeBg;
  final void Function(_CycleMode) onCycleModeChanged;
  final void Function(int) onIntervalChanged;
  final void Function(int) onWeekdayToggled;
  final void Function(int) onMonthDayToggled;
  final void Function(String) onStartDateChanged;
  final String Function(String) fmtDate;

  const _CycleStep({
    required this.cycleMode,
    required this.interval,
    required this.weekdays,
    required this.monthDays,
    required this.startDate,
    required this.typeBg,
    required this.onCycleModeChanged,
    required this.onIntervalChanged,
    required this.onWeekdayToggled,
    required this.onMonthDayToggled,
    required this.onStartDateChanged,
    required this.fmtDate,
  });

  String _todayOffset(int offset) {
    final d = DateTime.now().add(Duration(days: offset));
    return '${d.year}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 시작일
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('시작일', style: TextStyle(
            fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.primary, letterSpacing: -0.2,
          )),
        ),
        GestureDetector(
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: DateTime.tryParse(startDate) ?? DateTime.now(),
              firstDate: DateTime.now().subtract(const Duration(days: 1)),
              lastDate: DateTime.now().add(const Duration(days: 365)),
              builder: (ctx, child) => Theme(
                data: Theme.of(ctx).copyWith(
                  // 날짜 피커의 선택 원·확인 버튼 색. `AppColors.primary` 는
                  // 먹색이라 고른 날짜가 검은 동그라미로 찍혔다.
                  colorScheme: Theme.of(ctx)
                      .colorScheme
                      .copyWith(primary: AppColors.brandAction),
                ),
                child: child!,
              ),
            );
            if (picked != null) {
              onStartDateChanged('${picked.year}-${picked.month.toString().padLeft(2,'0')}-${picked.day.toString().padLeft(2,'0')}');
            }
          },
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadius.brLg,
              border: Border.all(color: AppColors.paleLine),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(color: typeBg, borderRadius: AppRadius.brMd),
                  child: const Icon(Icons.calendar_today_outlined, size: 16, color: AppColors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(fmtDate(startDate), style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15, color: AppColors.primary,
                      )),
                      const Text('이 날짜부터 반복이 시작돼요', style: TextStyle(
                        fontSize: 12, color: AppColors.paleInk3, fontWeight: FontWeight.w600,
                      )),
                    ],
                  ),
                ),
                const AppIcon(AppIcons.chevronRight, color: AppColors.paleInk3, size: 20),
              ],
            ),
          ),
        ),
        // 빠른 선택 칩
        Row(
          children: [
            for (final entry in {0: '오늘', 1: '내일', 7: '다음 주'}.entries) ...[
              Builder(builder: (_) {
                final iso = _todayOffset(entry.key);
                // 손으로 그린 알약이었다 — 선택 시 **타입색** 채움에 테두리가
                // 사라져서, 같은 화면의 다른 칩들과 선택 표시가 달랐다.
                // [AppChip] 이 앱 전체 칩의 단일 소스다.
                return AppChip(
                  label: entry.value,
                  selected: startDate == iso,
                  margin: const EdgeInsets.only(right: AppSpacing.sm),
                  onTap: () => onStartDateChanged(iso),
                );
              }),
            ],
          ],
        ),
        const SizedBox(height: 20),
        // 반복 주기 세그먼트
        const Text('반복 주기', style: TextStyle(
          fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.primary, letterSpacing: -0.2,
        )),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: AppColors.paleBgAlt,
            borderRadius: AppRadius.brPill,
          ),
          child: Row(
            children: [
              for (final entry in {
                _CycleMode.interval: '일 단위',
                _CycleMode.weekday: '요일',
                _CycleMode.monthday: '월 단위',
              }.entries)
                Expanded(
                  child: GestureDetector(
                    onTap: () => onCycleModeChanged(entry.key),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      // 세그먼트는 **회색 트랙 안의 흰 알약**이 모양이라 칩으로
                      // 바꾸지 않는다. 다만 고른 칸의 테두리·글씨를 브랜드색으로
                      // 올린다 — 전에는 연한 회색 테두리 + 먹색 글씨여서
                      // 세 칸 중 어디가 켜져 있는지 바탕색 차이로만 읽혔다.
                      decoration: BoxDecoration(
                        color: cycleMode == entry.key
                            ? AppColors.surface
                            : Colors.transparent,
                        borderRadius: AppRadius.brMd,
                        border: cycleMode == entry.key
                            ? Border.all(color: AppColors.brandAction)
                            : null,
                      ),
                      child: Text(
                        entry.value,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: cycleMode == entry.key
                              ? AppColors.brandTintInk
                              : AppColors.ink2,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // 주기 컨텐츠
        if (cycleMode == _CycleMode.interval)
          _IntervalPicker(interval: interval, onChanged: onIntervalChanged)
        else if (cycleMode == _CycleMode.weekday)
          _WeekdayPicker(weekdays: weekdays, onToggle: onWeekdayToggled)
        else
          _MonthdayPicker(monthDays: monthDays, onToggle: onMonthDayToggled),
      ],
    );
  }
}

class _IntervalPicker extends StatelessWidget {
  final int interval;
  final void Function(int) onChanged;

  const _IntervalPicker({required this.interval, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // 스텝퍼
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: AppRadius.brMd,
            border: Border.all(color: AppColors.paleLine),
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => onChanged((interval - 1).clamp(1, 365)),
                child: Container(
                  width: 46,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    border: Border(right: BorderSide(color: AppColors.paleLine)),
                  ),
                  child: const Text('−', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.primary)),
                ),
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('$interval', style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.primary,
                    )),
                    const SizedBox(width: 8),
                    const Text('일마다', style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.paleInk2,
                    )),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () => onChanged((interval + 1).clamp(1, 365)),
                child: Container(
                  width: 46,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    border: Border(left: BorderSide(color: AppColors.paleLine)),
                  ),
                  child: const Text('＋', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.primary)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // 프리셋 칩
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _intervalPresets
              .map((p) => AppChip(
                    label: p.$2,
                    selected: interval == p.$1,
                    onTap: () => onChanged(p.$1),
                  ))
              .toList(),
        ),
      ],
    );
  }
}

class _WeekdayPicker extends StatelessWidget {
  final Set<int> weekdays;
  final void Function(int) onToggle;

  const _WeekdayPicker({required this.weekdays, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(7, (d) {
        final on = weekdays.contains(d);
        final color = d == 0
            ? AppColors.petCoralInk
            : d == 6
                ? AppColors.petSkyInk
                : AppColors.paleInk2;
        return Expanded(
          child: GestureDetector(
            onTap: () => onToggle(d),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              margin: EdgeInsets.only(right: d < 8 ? 8 : 0),
              padding: const EdgeInsets.symmetric(vertical: 16),
              // 🔴 **고른 요일이 검정으로 꽉 찼다.** `AppColors.primary` 는
              // 브랜드색이 아니라 먹색(#121A15) 별칭이다 — 글자를 진하게 쓰는
              // 용도인데 면을 채우는 데 쓰여서, 고른 요일이 '비활성'처럼도
              // 읽히고 앱의 다른 선택 표시(칩·토글·체크)와 색이 아예 달랐다.
              // 칩과 같은 짝으로: 틴트 바탕 + 진초록 테두리 + 진초록 글씨.
              decoration: BoxDecoration(
                color: on ? AppColors.brandTint : AppColors.surface,
                borderRadius: AppRadius.brLg,
                border: Border.all(
                    color: on ? AppColors.brandAction : AppColors.line,
                    width: on ? 1.5 : 1),
              ),
              child: Text(
                _weekKo[d],
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  // 주말색(일=코랄, 토=하늘)은 **안 고른 상태에서만** 쓴다.
                  // 고른 칸은 상태가 먼저 읽혀야 한다.
                  color: on ? AppColors.brandTintInk : color,
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _MonthdayPicker extends StatelessWidget {
  final Set<int> monthDays;
  final void Function(int) onToggle;

  const _MonthdayPicker({required this.monthDays, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '반복할 날짜를 모두 탭하세요 · 여러 날 선택 가능',
          style: TextStyle(fontSize: 12, color: AppColors.paleInk3, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 5,
            crossAxisSpacing: 5,
            childAspectRatio: 1,
          ),
          itemCount: 31,
          itemBuilder: (_, i) {
            final d = i + 1;
            final on = monthDays.contains(d);
            return GestureDetector(
              onTap: () => onToggle(d),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                // 요일 칩과 같은 이유로 검정 채움이었다 (31칸이 전부).
                decoration: BoxDecoration(
                  color: on ? AppColors.brandTint : AppColors.surface,
                  borderRadius: AppRadius.brMd,
                  border: Border.all(
                      color: on ? AppColors.brandAction : AppColors.line,
                      width: on ? 1.5 : 1),
                ),
                child: Center(
                  child: Text('$d', style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: on ? AppColors.brandTintInk : AppColors.ink2,
                  )),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        // 말일 버튼
        GestureDetector(
          onTap: () => onToggle(32),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: monthDays.contains(32)
                  ? AppColors.brandTintSoft
                  : AppColors.surface,
              borderRadius: AppRadius.brMd,
              border: Border.all(
                color: monthDays.contains(32)
                    ? AppColors.brandAction
                    : AppColors.line,
                width: monthDays.contains(32) ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 22,
                  height: 22,
                  // 체크박스 채움도 먹색이었다. 체크·토글 on 은 brandAction.
                  decoration: BoxDecoration(
                    color: monthDays.contains(32)
                        ? AppColors.brandAction
                        : AppColors.bgAlt,
                    borderRadius: AppRadius.brSm,
                  ),
                  child: monthDays.contains(32)
                      ? const Icon(Icons.check, size: 16, color: AppColors.bg)
                      : null,
                ),
                const SizedBox(width: 8),
                const Text('말일', style: TextStyle(
                  fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.primary,
                )),
                const Spacer(),
                const Text('매월 마지막 날', style: TextStyle(
                  fontSize: 12, color: AppColors.paleInk3, fontWeight: FontWeight.w600,
                )),
              ],
            ),
          ),
        ),
        // 선택 요약 칩
        if (monthDays.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('매월', style: TextStyle(
                fontSize: 12, color: AppColors.paleInk3, fontWeight: FontWeight.w700,
              )),
              // 고른 날짜 목록이라 '선택된 것'의 색을 쓴다 (타입색이었다).
              ...( monthDays.toList()..sort()).map((d) => Container(
                padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
                decoration: BoxDecoration(
                  color: AppColors.brandTint,
                  borderRadius: AppRadius.brPill,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(d == 32 ? '말일' : '$d일', style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700,
                      color: AppColors.brandTintInk,
                    )),
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: () => onToggle(d),
                      child: const Icon(Icons.close, size: 16,
                          color: AppColors.brandTintInk),
                    ),
                  ],
                ),
              )),
            ],
          ),
        ],
      ],
    );
  }
}

// ════════════════════════════════════════════════════════════════
// Step 4 · 알림 위젯
// ════════════════════════════════════════════════════════════════

/// '기록 남기기' 스위치. 켜진 게 기본이라 설명은 **꺼져 있을 때만** 붙인다 —
/// 꺼진 루틴을 나중에 다시 열어도 왜 기록이 없는지 보이게.
class _RecordToggleRow extends StatelessWidget {
  final bool recordOn;
  final VoidCallback onToggle;
  const _RecordToggleRow({required this.recordOn, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onToggle,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppRadius.brLg,
          border: Border.all(color: AppColors.paleLine),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('기록 남기기', style: TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.primary,
                  )),
                  if (!recordOn)
                    const Text(
                      '체크만 하고 기록은 안 남겨요',
                      style: TextStyle(fontSize: 12, color: AppColors.paleInk3, fontWeight: FontWeight.w600),
                    ),
                ],
              ),
            ),
            AppToggle(value: recordOn, onToggle: onToggle),
          ],
        ),
      ),
    );
  }
}

class _AlarmStep extends StatelessWidget {
  final int alarmHour, alarmMinute;
  final bool alarmOn;
  final String cycleSummary;
  final void Function(int, int) onTimeChanged;
  final VoidCallback onAlarmToggled;

  const _AlarmStep({
    required this.alarmHour,
    required this.alarmMinute,
    required this.alarmOn,
    required this.cycleSummary,
    required this.onTimeChanged,
    required this.onAlarmToggled,
  });

  static const _presets = ['09:00', '12:00', '19:00', '21:00'];

  String get _timeStr =>
      '${alarmHour.toString().padLeft(2, '0')}:${alarmMinute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SField(
          label: '알림 시간',
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadius.brLg,
              border: Border.all(color: AppColors.paleLine),
            ),
            child: Column(
              children: [
                // ── 인라인 시간 스피너 ──
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _TimeSpinner(
                      value: alarmHour,
                      min: 0, max: 23,
                      wrap: false,
                      onDelta: (d) => onTimeChanged((alarmHour + d).clamp(0, 23), alarmMinute),
                      onSubmit: (t) {
                        final v = int.tryParse(t);
                        if (v != null) onTimeChanged(v.clamp(0, 23), alarmMinute);
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(':', style: TextStyle(
                        fontSize: 40, fontWeight: FontWeight.w700,
                        color: AppColors.primary, height: 0.9,
                      )),
                    ),
                    _TimeSpinner(
                      value: alarmMinute,
                      min: 0, max: 59,
                      wrap: true,
                      onDelta: (d) {
                        final m = ((alarmMinute + d) % 60 + 60) % 60;
                        onTimeChanged(alarmHour, m);
                      },
                      onSubmit: (t) {
                        final v = int.tryParse(t);
                        if (v != null) onTimeChanged(alarmHour, v.clamp(0, 59));
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // ── 프리셋 칩 ──
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: _presets
                      .map((tp) => AppChip(
                            label: tp,
                            selected: tp == _timeStr,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            onTap: () {
                              final parts =
                                  tp.split(':').map(int.parse).toList();
                              onTimeChanged(parts[0], parts[1]);
                            },
                          ))
                      .toList(),
                ),
              ],
            ),
          ),
        ),
        // ── 알림 토글 행 ──
        GestureDetector(
          onTap: onAlarmToggled,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadius.brLg,
              border: Border.all(color: AppColors.paleLine),
            ),
            child: Row(
              children: [
                // 켜짐/꺼짐은 **상태**라 브랜드색으로 말한다 (타입색이었다).
                Container(
                  width: 34, height: 34,
                  decoration: BoxDecoration(
                    color: alarmOn ? AppColors.brandTint : AppColors.bgAlt,
                    borderRadius: AppRadius.brLg,
                  ),
                  child: Icon(Icons.notifications_outlined, size: 20,
                      color: alarmOn
                          ? AppColors.brandTintInk
                          : AppColors.ink3),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('알림 받기', style: TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.primary,
                      )),
                      Text(
                        alarmOn ? '$cycleSummary · $_timeStr에 알려드려요' : '알림 없이 루틴만 기록해요',
                        style: const TextStyle(fontSize: 12, color: AppColors.paleInk3, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                AppToggle(value: alarmOn, onToggle: onAlarmToggled),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ════════════════════════════════════════════════════════════════
// 시간 스피너 — 위아래 화살표 + 직접 입력
// ════════════════════════════════════════════════════════════════

class _TimeSpinner extends StatefulWidget {
  final int value;
  final int min, max;
  final bool wrap;
  final void Function(int) onDelta;
  final void Function(String) onSubmit;

  const _TimeSpinner({
    required this.value,
    required this.min,
    required this.max,
    required this.wrap,
    required this.onDelta,
    required this.onSubmit,
  });

  @override
  State<_TimeSpinner> createState() => _TimeSpinnerState();
}

class _TimeSpinnerState extends State<_TimeSpinner> {
  bool _editing = false;
  late final TextEditingController _ctrl;
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController();
    _focus = FocusNode();
    _focus.addListener(() {
      if (!_focus.hasFocus && _editing) _commit();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _startEdit() {
    _ctrl.text = widget.value.toString().padLeft(2, '0');
    _ctrl.selection = TextSelection(baseOffset: 0, extentOffset: 2);
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _commit() {
    final text = _ctrl.text.trim();
    if (text.isNotEmpty) widget.onSubmit(text);
    if (mounted) setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.value.toString().padLeft(2, '0');
    final canUp   = widget.wrap || widget.value < widget.max;
    final canDown = widget.wrap || widget.value > widget.min;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // ▲ 위
        GestureDetector(
          onTap: canUp ? () => widget.onDelta(1) : null,
          child: SizedBox(
            width: 64, height: 36,
            child: Icon(Icons.keyboard_arrow_up, size: 24,
                color: canUp ? AppColors.paleInk2 : AppColors.paleLine),
          ),
        ),
        const SizedBox(height: 4),
        // 숫자 (탭 → 직접입력)
        GestureDetector(
          onTap: _editing ? null : _startEdit,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 80, height: 60,
            alignment: Alignment.center,
            // 입력 중 하이라이트는 **상태**라 브랜드색이다. 타입색을 25% 알파로
            // 깔고 테두리에 원색을 쓰고 있었는데, 저채도 파스텔을 더 흐리게 만든
            // 꼴이라 어느 칸을 편집 중인지 거의 보이지 않았다.
            decoration: BoxDecoration(
              color: _editing ? AppColors.brandTintSoft : AppColors.bgAlt,
              borderRadius: AppRadius.brPill,
              border: Border.all(
                color: _editing ? AppColors.brandAction : Colors.transparent,
                width: 2,
              ),
            ),
            child: _editing
                ? TextField(
                    controller: _ctrl,
                    focusNode: _focus,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 2,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 30, fontWeight: FontWeight.w700, color: AppColors.primary,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onChanged: (t) {
                      final v = int.tryParse(t);
                      if (v != null) widget.onSubmit(t);
                    },
                    onSubmitted: (_) => _commit(),
                    // 다른 곳을 누르면 입력을 끝낸다 — 안 하면 포커스·키보드가 계속 남는다.
                    // 포커스가 빠지면 위 리스너가 _commit 한다
                    onTapOutside: (_) => _focus.unfocus(),
                  )
                : Text(label, style: const TextStyle(
                    fontSize: 30, fontWeight: FontWeight.w700, color: AppColors.primary,
                  )),
          ),
        ),
        const SizedBox(height: 4),
        // ▼ 아래
        GestureDetector(
          onTap: canDown ? () => widget.onDelta(-1) : null,
          child: SizedBox(
            width: 64, height: 36,
            child: Icon(Icons.keyboard_arrow_down, size: 24,
                color: canDown ? AppColors.paleInk2 : AppColors.paleLine),
          ),
        ),
      ],
    );
  }
}
