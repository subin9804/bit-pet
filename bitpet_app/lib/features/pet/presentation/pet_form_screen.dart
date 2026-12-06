import 'dart:async';
import '../../../core/widgets/app_memo_field.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/feature_flags.dart';
import 'package:go_router/go_router.dart';
import '../../../core/api/api_response.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/upload/image_crop_screen.dart';
import '../../../core/upload/image_source_sheet.dart';
import '../../../core/upload/image_upload.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/app_toggle.dart';
import '../../../core/widgets/pet_avatar.dart';
import '../../../core/widgets/step_shell.dart';
import '../../../core/widgets/toast_message.dart';
import '../data/models/pet_models.dart';
import '../data/pet_repository.dart';
import '../data/photo_repository.dart';
import '../providers/pet_provider.dart';
import '../providers/photo_provider.dart';
import 'widgets/species_bottom_sheet.dart';
import 'widgets/parent_pet_bottom_sheet.dart';
import 'widgets/morph_picker_sheet.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_dimens.dart';
import '../../../core/widgets/app_network_image.dart';
import '../../../core/widgets/sex_icon.dart';
import '../../../core/species/breeding_terms.dart';
import '../../../core/widgets/app_chip.dart';
import '../data/pet_group_repository.dart';
import 'group/pet_group_screen.dart';

// ════════════════════════════════════════════════════════════════
// 03s · 개체 등록 — 6단계 스텝 위저드
// 1) 사진+이름  2) 종+모프  3) 성별+날짜  4) 몸무게+부모  5) 메모  6) 확인
// ════════════════════════════════════════════════════════════════

class PetFormScreen extends ConsumerStatefulWidget {
  final int? petId;
  const PetFormScreen({super.key, this.petId});

  @override
  ConsumerState<PetFormScreen> createState() => _PetFormScreenState();
}

class _PetFormScreenState extends ConsumerState<PetFormScreen> {
  // ── 상태 ────────────────────────────────────────────────────────────────────
  //
  // ℹ️ 여기엔 원래 '식별색' 팔레트(6색)와 고른 색을 서버로 보내는 필드가 있었다.
  //    고른 색이 화면 어디에도 안 나가게 됐으므로 피커째로 걷어냈다 —
  //    고를 수는 있는데 아무 데도 안 보이는 설정이 제일 나쁘다.
  //    이유는 core/theme/pale_palette.dart 주석 참고.
  //    ℹ️ `pet_mst.color_code` 컬럼과 모델의 `colorCode` 는 **남겨뒀다.**
  //    보내지 않을 뿐이라, 되살리기로 하면 마이그레이션 없이 돌아올 수 있다.
  bool _initialized = false; // 수정 모드에서 기존 데이터 로딩 완료 여부

  final _nameCtrl   = TextEditingController();
  final _weightCtrl = TextEditingController();
  final _memoCtrl   = TextEditingController();

  Species? _species;

  /// 종에 따라 달라지는 번식 용어 — 포유류는 '해칭일'이 아니라 '출생일'이다.
  /// 종을 아직 안 골랐으면 기본값(산란/해칭)으로 둔다.
  BreedingTerms get _terms => BreedingTerms.of(_species?.category);
  final List<int>   _selectedMorphIds  = [];
  final List<Morph> _selectedMorphs    = [];
  String _gender = '수컷';
  String _hatchPrecision = 'DAY'; // 'DAY'=정확한 날짜, 'MONTH'=연·월만
  DateTime? _hatchDate;           // DAY precision: full date
  int? _hatchYear;                // MONTH precision: year
  int? _hatchMonth;               // MONTH precision: month
  bool _hatchApproximate = false; // 날짜가 정확하지 않음 표시
  DateTime? _adoptDate;
  bool _adoptUnknown = false;
  String _weightUnit = 'g';
  PetCard? _fatherPet;
  PetCard? _motherPet;

  /// 수정 모드에서 기존 부모를 **실제로 읽어왔는지**. 가계도 조회가 실패했는데
  /// 부모를 같이 보내면 서버가 "둘 다 비워달라"로 읽어 가계도가 조용히 지워진다.
  /// 등록 모드에는 지울 부모가 없으므로 처음부터 true.
  bool _parentsLoaded = false;
  bool _isPublic = false; // 검색 허용 여부 (기본 비공개)

  // 내 그룹 (사용자 지정, 선택). 수정 모드는 처음 값과 다를 때만 저장한다
  int? _groupId;
  int? _initialGroupId;

  // ── 야생생물법 신고 ────────────────────────────────────────────────────────
  // '했다/안 했다'만 받는다. 신고 접수 창구가 WIMS 웹 신청뿐이라 앱이 번호·날짜·
  // 서류를 들고 있어도 쓸 데가 없다 — 사육자가 "이 개체 신고했나?"를 다시
  // 떠올리지 않게 하는 것이 전부다.
  // ⛔ 여기에 확인증 번호·관할청 입력칸을 붙이지 말 것.
  bool _keepingReported = false; // 지정관리 야생동물 보관신고 (관할 지자체)
  bool _citesReported = false;   // CITES 양도·양수 신고 (관할 유역환경청)

  // ── 이름 중복 실시간 확인 ──────────────────────────────────────────────────
  // 저장할 때만 막으면 "저장이 안 되는데 이유를 모르는" 화면이 된다.
  // 입력이 멎으면 물어보고, 겹치면 다음 단계로 넘어가지 못하게 한다.
  Timer? _nameCheckTimer;

  /// 이름 판정. **null = 아직 모른다**(입력 중 · 확인 실패). 세 값을 한 변수로 드는 건
  /// '확인 중'을 따로 띄우지 않기 때문이다 — 중간 상태를 글자로 보여주면 한 글자마다
  /// 문구가 바뀌어 깜빡이고, 그 자체가 느려 보인다. 답이 났을 때만 한 줄 뜬다.
  bool? _nameAvailable;
  PickedImage? _pickedProfile; // 새로 고른 프로필 사진 (저장 시 업로드)

  /// 수정 모드에서 이미 올라가 있는 대표 사진. 이게 없으면 화면이 "사진 없음"처럼
  /// 보여서, 사진이 멀쩡히 있는데도 내릴 방법이 없었다.
  String? _existingProfileUrl;
  int? _existingProfilePhotoId;

  /// '내리기'를 눌렀지만 아직 저장 전인 상태. 실제 삭제는 저장 시점에 한 번만 한다 —
  /// 여기서 바로 지우면 수정을 취소하고 나가도 사진이 이미 사라져 있다.
  bool _removeProfile = false;

  bool get _hasProfilePhoto =>
      _pickedProfile != null || (!_removeProfile && _existingProfileUrl != null);

  @override
  void initState() {
    super.initState();
    if (widget.petId == null) {
      _initialized = true;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadForEdit(widget.petId!));
    }
    // 종 목록을 **폼이 열리는 순간** 미리 받아둔다. 어차피 2번째 스텝에서 반드시 쓰는
    // 목록인데, 시트를 연 뒤에 요청하면 그 왕복이 통째로 대기 시간으로 보인다.
    // 프로바이더가 autoDispose 가 아니라서 한 번 받으면 앱이 살아 있는 동안 캐시된다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(speciesListProvider.future).ignore();
    });
  }

  @override
  void dispose() {
    _nameCheckTimer?.cancel();
    _nameCtrl.dispose();
    _weightCtrl.dispose();
    _memoCtrl.dispose();
    super.dispose();
  }

  /// 이름 입력이 바뀔 때마다 — 입력이 멎으면 바로 서버에 물어본다.
  ///
  /// 한 글자마다 때리지 않는 건 요청 수가 아니라 **답이 뒤집히는 것** 때문이다.
  /// 입력 중에 '중복' / '사용 가능'이 번갈아 깜빡이면 읽을 수가 없다.
  /// 다만 간격은 **사람이 멈췄다고 느끼기 전**이어야 한다 — 400ms 는 눈에 보이는
  /// 공백이 생겨서 앱이 느린 것처럼 읽혔다.
  void _onNameChanged(String value) {
    final name = value.trim();
    _nameCheckTimer?.cancel();

    setState(() {
      // 글자가 바뀐 순간 이전 판정은 무효다 — 남겨두면 지운 이름에 붙은 경고가 계속 보인다
      _nameAvailable = null;
    });
    if (name.isEmpty) return;

    _nameCheckTimer = Timer(const Duration(milliseconds: 180), () async {
      final available = await ref
          .read(petRepositoryProvider)
          .isNameAvailable(name, excludePetId: widget.petId);
      if (!mounted) return;
      if (_nameCtrl.text.trim() != name) return;   // 그 사이 더 입력했다 — 이 답은 버린다
      // available 이 null 이면 못 물어본 것이다. 그대로 null 로 둬서 아무 말도 하지 않는다
      setState(() => _nameAvailable = available);
    });
  }

  Future<void> _loadForEdit(int petId) async {
    try {
      final pet = await ref.read(petDetailProvider(petId).future);

      // 부모는 가계도로 받는다. Pet 안의 fatherName/motherName 은 이름뿐이라
      // 소유자(@닉네임 / 정보 없음)를 그릴 수 없고, 남의 개체인지도 알 수 없다.
      // 실패해도 폼은 열어야 하므로 삼켜두고 부모만 비워 둔다 — 그러면 저장할 때
      // 기존 부모가 날아가므로, 못 읽었을 때는 부모를 아예 보내지 않는다(_parentsLoaded).
      Genealogy? genealogy;
      try {
        genealogy = await ref.read(genealogyProvider(petId).future);
      } catch (_) {
        genealogy = null;
      }

      // 이미 pet.morphs에 N:N 목록이 들어있으므로 직접 사용
      final matchedMorphs = List<Morph>.from(pet.morphs);

      if (!mounted) return;

      setState(() {
        // 이름
        _nameCtrl.text = pet.name;
        // 종 (스텁)
        _species = Species(id: pet.speciesId, code: '', category: pet.speciesCategory ?? '', nameKo: pet.speciesName);
        // 모프 (N:N)
        _selectedMorphIds
          ..clear()
          ..addAll(matchedMorphs.map((m) => m.id));
        _selectedMorphs
          ..clear()
          ..addAll(matchedMorphs);
        // 성별
        _gender = pet.gender == 'MALE' ? '수컷' : pet.gender == 'FEMALE' ? '암컷' : '미구분';
        // 해칭일
        if (pet.hatchingDate != null) {
          _hatchPrecision = pet.hatchingDatePrecision;
          if (pet.hatchingDatePrecision == 'MONTH') {
            _hatchYear = pet.hatchingDate!.year;
            _hatchMonth = pet.hatchingDate!.month;
          } else {
            _hatchDate = pet.hatchingDate;
          }
        }
        _hatchApproximate = pet.hatchingDateApproximate;
        // 입양일
        _adoptDate = pet.adoptionDate;
        // 메모/설명
        _memoCtrl.text = pet.description ?? '';
        // 검색 허용
        _isPublic = pet.privateYn == 'N';
        // 그룹
        _groupId = pet.groupId;
        _initialGroupId = pet.groupId;
        // 신고 여부
        _keepingReported = pet.keepingReportYn == 'Y';
        _citesReported = pet.citesReportYn == 'Y';
        // 대표 사진
        _existingProfileUrl = pet.profileImageUrl;
        _existingProfilePhotoId = pet.profilePhotoId;
        // 부모
        if (genealogy != null) {
          _fatherPet = genealogy.father;
          _motherPet = genealogy.mother;
          _parentsLoaded = true;
        }

        _initialized = true;
      });
    } catch (_) {
      if (mounted) {
        ToastMessage.show(context, '개체 정보를 불러올 수 없어요', type: ToastType.warning);
        context.pop();
      }
    }
  }

  // ── 액션 ──────────────────────────────────────────────────────────────────
  Future<void> _openSpeciesSheet() async {
    final result = await showAppSheet<Species>(
      context: context,
      builder: (_) => SpeciesBottomSheet(initialSelection: _species),
    );
    if (result != null) {
      setState(() {
        _species = result;
        _selectedMorphIds.clear();
        _selectedMorphs.clear();
      });
      // 종을 고른 순간 모프도 받기 시작한다. 종을 고른 다음 하는 일은 사실상
      // 모프를 고르는 것뿐이라, 그 사이(칩을 보고 손가락을 옮기는 시간)에
      // 요청을 미리 태우면 시트가 열릴 땐 대개 캐시에 들어와 있다.
      ref.read(morphsBySpeciesProvider(result.id).future).ignore();
    }
  }

  Future<void> _openMorphSheet() async {
    final species = _species;
    if (species == null) return;

    final result = await showAppSheet<List<Morph>>(
      context: context,
      builder: (_) => MorphPickerSheet(
        species: species,
        initialSelection: _selectedMorphs,
      ),
    );
    if (result == null) return; // 취소

    setState(() {
      _selectedMorphs
        ..clear()
        ..addAll(result);
      _selectedMorphIds
        ..clear()
        ..addAll(result.map((m) => m.id));
    });
  }

  /// 스텝 안에서는 선택 결과만 보여주고, 실제 고르기는 [MorphPickerSheet] 가 맡는다.
  /// 칩에는 한글명만 넣는다 — 영문명까지 붙이면 칩이 길어져 줄바꿈이 지저분해진다.
  Widget _buildMorphField() {
    final disabled = _species == null;

    return GestureDetector(
      onTap: disabled ? null : _openMorphSheet,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: AppRadius.brLg,
          color: AppColors.surface,
          border: Border.all(color: AppColors.paleLine),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selectedMorphs.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _selectedMorphs
                    .map((m) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 8),
                          decoration: BoxDecoration(
                            borderRadius: AppRadius.brMd,
                            color: AppColors.primary,
                            border: Border.all(color: AppColors.primary),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                m.nameKo,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.paleBg,
                                ),
                              ),
                              if (m.hasHealthConcern) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.warning_amber_rounded,
                                  size: 16,
                                  color:
                                      AppColors.paleBg.withValues(alpha: 0.85),
                                ),
                              ],
                            ],
                          ),
                        ))
                    .toList(),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Icon(
                  _selectedMorphs.isEmpty ? Icons.add : Icons.edit,
                  size: 16,
                  color: disabled ? AppColors.paleInk3 : AppColors.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  disabled
                      ? '종을 먼저 선택하세요'
                      : (_selectedMorphs.isEmpty ? '모프 추가' : '모프 변경'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: disabled ? AppColors.paleInk3 : AppColors.primary,
                  ),
                ),
              ],
            ),
            if (_selectedMorphs.any((m) => m.hasHealthConcern)) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Icon(Icons.warning_amber_rounded,
                      size: 16, color: AppColors.warning),
                  SizedBox(width: 4),
                  Text(
                    '건강 우려 모프가 포함되어 있어요',
                    style: TextStyle(
                        fontSize: 12,
                        color: AppColors.warning,
                        fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openParentSheet({required bool isFather}) async {
    final result = await showAppSheet<PetCard>(
      context: context,
      builder: (_) => ParentPetBottomSheet(
        isFather: isFather,
        initialSelection: isFather ? _fatherPet : _motherPet,
        excludePetId: widget.petId,
        filterSpeciesId: _species?.id,
      ),
    );
    if (result != null) {
      setState(() {
        if (isFather) _fatherPet = result;
        else _motherPet = result;
      });
    }
  }

  Future<void> _pickDate({required bool isHatching}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: isHatching ? (_hatchDate ?? now) : (_adoptDate ?? now),
      firstDate: DateTime(2000),
      lastDate: now,
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: Theme.of(ctx).colorScheme.copyWith(
            primary: AppColors.primary,
            onPrimary: Colors.white,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null) {
      setState(() {
        if (isHatching) _hatchDate = picked;
        else { _adoptDate = picked; _adoptUnknown = false; }
      });
    }
  }

  Future<void> _pickYearMonth() async {
    final now = DateTime.now();
    final result = await showAppSheet<(int, int)>(
      context: context,
      builder: (_) => _YearMonthPickerSheet(
        initialYear: _hatchYear ?? now.year,
        initialMonth: _hatchMonth ?? now.month,
      ),
    );
    if (result != null) {
      setState(() {
        _hatchYear = result.$1;
        _hatchMonth = result.$2;
      });
    }
  }

  Future<void> _pickProfileImage() async {
    final raw = await pickImageWithSource(context, ref);
    if (raw == null || !mounted) return;
    // 프로필 자리에 맞게 정사각형으로 자른다. 자르기에서 취소하면 고른 것도 없던 일이다.
    final picked = await cropProfileImage(context, raw);
    if (picked != null && mounted) {
      // 새로 골랐으면 '내리기'는 없던 일이 된다
      setState(() {
        _pickedProfile = picked;
        _removeProfile = false;
      });
    }
  }

  /// '내리기'로 표시된 대표 사진을 실제로 지운다.
  ///
  /// 서버의 `DELETE /photos/{id}` 가 PET 사진이면 `profile_photo_id` 까지 같이
  /// 비우므로, 대표 지정을 따로 해제할 필요가 없다.
  Future<void> _removeProfilePhoto(int petId) async {
    final photoId = _existingProfilePhotoId;
    if (!_removeProfile || photoId == null) return;
    try {
      await ref.read(photoRepositoryProvider).deletePhoto(photoId);
      ref.invalidate(petPhotosProvider(petId));
      await ref.read(petListProvider.notifier).refresh();
    } catch (e) {
      if (mounted) {
        ToastMessage.show(context, '사진을 내리지 못했어요: $e', type: ToastType.error);
      }
    }
  }

  /// 선택한 프로필 사진을 갤러리에 업로드하고 대표 사진으로 지정
  Future<void> _uploadProfile(int petId) async {
    final img = _pickedProfile;
    if (img == null) return;
    try {
      final photo = await ref.read(photoRepositoryProvider).upload(
            entityType: 'PET',
            entityId: petId,
            image: img,
          );
      await ref.read(petRepositoryProvider).setProfilePhoto(petId, photo.id);
      // 대표 사진도 갤러리(photo_dtl)에 올라가므로 갤러리 탭 캐시를 비워야 바로 보인다.
      // 안 비우면 다음에 갤러리에서 직접 올릴 때에서야 같이 나타난다.
      ref.invalidate(petPhotosProvider(petId));
      // 목록에 끼워 둔 개체는 사진을 붙이기 전의 응답이다 — 다시 받아야 목록 카드에 사진이 뜬다.
      // 안 하면 등록 직후 돌아간 내 개체 목록에서 새로고침 전까지 사진이 비어 보였다.
      await ref.read(petListProvider.notifier).refresh();
    } catch (e) {
      if (mounted) {
        ToastMessage.show(context, '사진 업로드 실패: $e', type: ToastType.error);
      }
    }
  }

  /// 저장 — 실패하면 **서버 문장을 그대로 띄운다**.
  ///
  /// 예전엔 예외가 StepShell 밖으로 그냥 빠져나가서, 이름이 겹치거나 상한에 걸려도
  /// 버튼만 되살아나고 아무 말이 없었다 — "저장이 안 되는데 왜 안 되는지 모르는" 화면.
  Future<void> _submit() async {
    try {
      await _save();
    } catch (e) {
      if (!mounted) return;
      ToastMessage.show(
        context,
        serverMessageOf(e) ?? '저장에 실패했어요',
        type: ToastType.error,
      );
    }
  }

  Future<void> _save() async {
    if (_species == null) {
      ToastMessage.show(context, '종을 선택해주세요', type: ToastType.warning);
      return;
    }
    final rawWeight = double.tryParse(_weightCtrl.text);
    final weightG = rawWeight != null && rawWeight > 0
        ? (_weightUnit == 'kg' ? rawWeight * 1000 : rawWeight)
        : null;

    String? fmt(DateTime? dt) {
      if (dt == null) return null;
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }

    final genderCode = _gender == '수컷' ? 'MALE' : _gender == '암컷' ? 'FEMALE' : 'UNKNOWN';

    String? hatchingDate;
    String? hatchingDatePrecision;
    if (_hatchPrecision == 'DAY' && _hatchDate != null) {
      hatchingDate = fmt(_hatchDate);
      hatchingDatePrecision = 'DAY';
    } else if (_hatchPrecision == 'MONTH' && _hatchYear != null && _hatchMonth != null) {
      hatchingDate = '$_hatchYear-${_hatchMonth.toString().padLeft(2, '0')}-01';
      hatchingDatePrecision = 'MONTH';
    }

    if (widget.petId != null) {
      final data = <String, dynamic>{
        'name': _nameCtrl.text.trim(),
        'speciesId': _species!.id,
        'gender': genderCode,
        if (_selectedMorphIds.isNotEmpty) 'morphIds': _selectedMorphIds,
        'privateYn': _isPublic ? 'N' : 'Y',
        'keepingReportYn': _keepingReported ? 'Y' : 'N',
        'citesReportYn': _citesReported ? 'Y' : 'N',
        if (hatchingDate != null) 'hatchingDate': hatchingDate,
        if (hatchingDatePrecision != null) 'hatchingDatePrecision': hatchingDatePrecision,
        'hatchingDateApproximate': _hatchApproximate,
        'adoptionDate': _adoptUnknown ? null : fmt(_adoptDate),
        if (weightG != null) 'currentWeightG': weightG,
        'description': _memoCtrl.text.trim().isEmpty ? null : _memoCtrl.text.trim(),
        // editParents 가 켜져 있을 때만 서버가 부모를 건드린다. null = 해제이므로
        // 기존 부모를 못 읽어온 상태에서는 보내지 않는다.
        if (_parentsLoaded) ...{
          'editParents': true,
          'fatherPetId': _fatherPet?.petId,
          'motherPetId': _motherPet?.petId,
        },
      };
      await ref.read(petListProvider.notifier).update(widget.petId!, data);
      // 그룹은 개체 본문이 아니라 내 연결 행 값이라 따로 보낸다
      if (_groupId != _initialGroupId) {
        await ref.read(petGroupRepositoryProvider).assign(widget.petId!, _groupId);
        ref.invalidate(petGroupListProvider);
        await ref.read(petListProvider.notifier).load();
      }
      // 내리기가 먼저다 — 둘 다 걸린 경우 새로 올린 대표 지정을 지우면 안 된다
      await _removeProfilePhoto(widget.petId!);
      await _uploadProfile(widget.petId!);
      ref.invalidate(petDetailProvider(widget.petId!));
      ref.invalidate(genealogyProvider(widget.petId!));   // 부모를 고쳤으면 정보 카드도 다시 읽어야 한다
      if (mounted) {
        ToastMessage.show(context, '수정되었습니다!', type: ToastType.success);
        context.pop();
      }
    } else {
      final pet = await ref.read(petListProvider.notifier).add(
        CreatePetRequest(
          speciesId: _species!.id,
          name: _nameCtrl.text.trim(),
          gender: genderCode,
          morphIds: List.from(_selectedMorphIds),
          hatchingDate: hatchingDate,
          hatchingDatePrecision: hatchingDatePrecision,
          hatchingDateApproximate: _hatchApproximate,
          adoptionDate: _adoptUnknown ? null : fmt(_adoptDate),
          currentWeightG: weightG,
          fatherPetId: _fatherPet?.petId,
          motherPetId: _motherPet?.petId,
          description: _memoCtrl.text.trim().isEmpty ? null : _memoCtrl.text.trim(),
          privateYn: _isPublic ? 'N' : 'Y',
          keepingReportYn: _keepingReported ? 'Y' : 'N',
          citesReportYn: _citesReported ? 'Y' : 'N',
          groupId: _groupId,
        ),
      );
      if (_groupId != null) ref.invalidate(petGroupListProvider);
      await _uploadProfile(pet.id);
      if (mounted) {
        ToastMessage.show(context, '개체가 등록되었습니다!', type: ToastType.success);
        context.pop();
      }
    }
  }

  // ── 날짜 포맷 ──────────────────────────────────────────────────────────────
  String _fmtDate(DateTime dt) =>
      '${dt.year}.${dt.month.toString().padLeft(2, '0')}.${dt.day.toString().padLeft(2, '0')}';

  // ── 스텝 빌드 ─────────────────────────────────────────────────────────────
  List<StepConfig> get _steps {
    final isEdit = widget.petId != null;
    // 수정 모드도 단계 구성이 같다. Step 4 는 몸무게를 숨기고 부모만 남긴다 —
    // 몸무게는 기록 탭에 누적되는 값이라 수정 폼에서 다시 받으면 기록이 하나 더 생기지만,
    // 부모는 폼에서 고치는 게 자연스럽다 (예전엔 상세 화면 '수정' 아이콘에만 있었다).
    return _buildAllSteps(isEdit);
  }

  List<StepConfig> _buildAllSteps(bool isEdit) => [
    // ── Step 1: 사진+이름 ────────────────────────────────────────────────────
    StepConfig(
      title: '사진과 이름',
      desc: '사진을 올리고 이름을 지어주세요.',
      // 겹치는 이름이면 다음으로 넘어가지 못한다. 다만 **모를 때는 막지 않는다** —
      // 확인에 실패했다고 버튼이 죽으면 왜 죽었는지 알 길이 없고,
      // 최종 판정은 어차피 저장할 때 서버가 한다 (실패하면 서버 문장을 띄운다).
      valid: () => _nameCtrl.text.trim().isNotEmpty && _nameAvailable != false,
      render: (_) => ListenableBuilder(
        listenable: _nameCtrl,
        builder: (_, __) => Column(
          children: [
            // 사진 자리는 **가운데**다. 왼쪽에 붙여 두면 이름 칸이 시선을 다 가져가
            // 사진을 안 올린 채 다음으로 넘어가기 쉬웠다 (오른쪽에 있던 개체색
            // 팔레트를 걷어내면서 그 줄이 반쪽만 찬 상태가 된 탓도 있다).
            // 아바타 전체가 버튼이고, 아래 한 줄이 무엇을 하는 자리인지 말해준다.
            const SizedBox(height: 4),
            Center(
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      GestureDetector(
                        onTap: _pickProfileImage,
                        child: Container(
                          width: 108,
                          height: 108,
                          clipBehavior: Clip.hardEdge,
                          decoration: BoxDecoration(
                            borderRadius: AppRadius.brLg,
                            color: AppColors.bgAlt,
                            // 비어 있을 때만 테두리를 준다 — '아직 채우지 않은 칸'
                            // 이라는 표시라서, 사진이 들어차면 할 일이 없다.
                            border: _hasProfilePhoto
                                ? null
                                : Border.all(
                                    color: AppColors.paleLine, width: 1.5),
                          ),
                          child: _pickedProfile != null
                              ? Image.memory(_pickedProfile!.bytes,
                                  fit: BoxFit.cover)
                              : (!_removeProfile && _existingProfileUrl != null)
                                  ? AppNetworkImage(_existingProfileUrl,
                                      fit: BoxFit.cover,
                                      memWidth: 400,
                                      placeholder: const Center(
                                          child: AppIcon(AppIcons.petLine,
                                              size: 44,
                                              color: AppColors.paleInk3)))
                                  : const Center(
                                      child: AppIcon(AppIcons.petLine,
                                          size: 44, color: AppColors.paleInk3),
                                    ),
                        ),
                      ),
                      // 사진이 있을 때만 뜨는 내리기. 카메라 버튼 반대쪽에 둬서
                      // '바꾸기'와 '내리기'를 손가락으로도 헷갈리지 않게 갈랐다.
                      if (_hasProfilePhoto)
                        Positioned(
                          bottom: -4,
                          left: -4,
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _pickedProfile = null;
                              _removeProfile = true;
                            }),
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                shape: BoxShape.circle,
                                border: Border.all(color: AppColors.paleLine),
                              ),
                              child: const Icon(Icons.close,
                                  size: 16, color: AppColors.paleInk2),
                            ),
                          ),
                        ),
                      Positioned(
                        bottom: -4,
                        right: -4,
                        child: GestureDetector(
                          onTap: _pickProfileImage,
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: _hasProfilePhoto
                                  ? AppColors.surface
                                  : AppColors.brandAction,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _hasProfilePhoto
                                    ? AppColors.paleLine
                                    : AppColors.brandAction,
                              ),
                            ),
                            child: Icon(
                              _hasProfilePhoto
                                  ? Icons.camera_alt_outlined
                                  : Icons.add,
                              size: 17,
                              color: _hasProfilePhoto
                                  ? AppColors.paleInk2
                                  : AppColors.paleBg,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  GestureDetector(
                    onTap: _pickProfileImage,
                    child: Text(
                      _hasProfilePhoto ? '사진 바꾸기' : '사진 추가하기',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _hasProfilePhoto
                            ? AppColors.paleInk2
                            : AppColors.brandAction,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    '나중에 바꿀 수 있어요',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.paleInk3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            SField(
              label: '이름',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PaleTextField(
                    controller: _nameCtrl,
                    placeholder: '개체 이름',
                    onChanged: _onNameChanged,
                  ),
                  _NameCheckLine(available: _nameAvailable),
                ],
              ),
            ),
          ],
        ),
      ),
    ),

    // ── Step 2: 종+모프 ──────────────────────────────────────────────────────
    StepConfig(
      title: '종과 모프',
      desc: '종을 고르면 모프 후보가 나타나요.',
      valid: () => _species != null,
      render: (_) => Column(
        children: [
          SField(
            label: '종',
            child: GestureDetector(
              onTap: _openSpeciesSheet,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  borderRadius: AppRadius.brLg,
                  color: AppColors.surface,
                  border: Border.all(color: AppColors.paleLine),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _species?.nameKo ?? '종을 선택하세요',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: _species == null ? AppColors.paleInk3 : AppColors.primary,
                        ),
                      ),
                    ),
                    const AppIcon(AppIcons.chevronRight, color: AppColors.paleInk3, size: 20),
                  ],
                ),
              ),
            ),
          ),
          // 모프 — 종당 최대 60개(볼파이썬)라 스텝 안에 다 깔면 화면이 감당이 안 된다.
          // 검색·직접입력이 있는 전용 시트로 분리하고 여기엔 선택 결과만 보여준다.
          SField(
            label: '모프',
            hint: _species == null ? '종 먼저' : null,
            child: _buildMorphField(),
          ),
        ],
      ),
    ),

    // ── Step 3: 성별+날짜 ────────────────────────────────────────────────────
    StepConfig(
      title: '성별과 날짜',
      desc: '연·월만 알고 있거나 날짜가 정확하지 않으면 체크해주세요.',
      render: (_) => Column(
        children: [
          SField(
            label: '성별',
            child: PaleSegment(
              options: const ['수컷', '암컷', '미구분'],
              value: _gender,
              onChange: (v) => setState(() => _gender = v),
            ),
          ),
          SField(
            label: _terms.hatchDate,
            child: _HatchDateField(
              precision: _hatchPrecision,
              date: _hatchDate,
              year: _hatchYear,
              month: _hatchMonth,
              approximate: _hatchApproximate,
              onPrecisionChanged: (p) => setState(() {
                _hatchPrecision = p;
                _hatchDate = null;
                _hatchYear = null;
                _hatchMonth = null;
              }),
              onPickDay: () => _pickDate(isHatching: true),
              onPickYearMonth: _pickYearMonth,
              onApproximateChanged: (v) => setState(() => _hatchApproximate = v),
              fmtDate: _fmtDate,
            ),
          ),
          SField(
            label: '입양일',
            child: _DateField(
              date: _adoptDate,
              unknown: _adoptUnknown,
              onTap: () => _pickDate(isHatching: false),
              onUnknownChanged: (v) => setState(() {
                _adoptUnknown = v;
                if (v) _adoptDate = null;
              }),
              fmtDate: _fmtDate,
            ),
          ),
        ],
      ),
    ),

    // ── Step 4: 몸무게+부모 ──────────────────────────────────────────────────
    StepConfig(
      title: isEdit ? '부모 개체' : '몸무게와 부모',
      desc: isEdit
          ? '부모를 다시 고르거나 비울 수 있어요.'
          : '나중에 기록 탭에서 이어서 관리해요.',
      render: (_) => Column(
        children: [
          // 몸무게는 등록 때만 받는다. 수정에서 또 받으면 저장할 때마다 체중 기록이
          // 하나씩 쌓여 그래프가 거짓이 된다 — 수정은 기록 탭에서 한다.
          if (!isEdit) SField(
            label: '현재 몸무게',
            hint: '기록 탭에 누적',
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: AppRadius.brLg,
                      color: AppColors.surface,
                      border: Border.all(color: AppColors.paleLine),
                    ),
                    child: TextField(
                      controller: _weightCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.primary),
                      cursorColor: AppColors.primary,
                      decoration: InputDecoration(
                        hintText: '0',
                        hintStyle: const TextStyle(color: AppColors.paleInk3),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        border: InputBorder.none,
                        suffixText: _weightUnit,
                        suffixStyle: const TextStyle(fontSize: 13, color: AppColors.paleInk2, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _WeightUnitToggle(
                  selected: _weightUnit,
                  onChanged: (u) => setState(() => _weightUnit = u),
                ),
              ],
            ),
          ),
          SField(
            label: '부모 개체',
            hint: '일련번호 검색',
            child: Column(
              children: [
                _ParentTile(
                  isFather: true,
                  pet: _fatherPet,
                  onTap: () => _openParentSheet(isFather: true),
                  onClear: () => setState(() => _fatherPet = null),
                ),
                const SizedBox(height: 8),
                _ParentTile(
                  isFather: false,
                  pet: _motherPet,
                  onTap: () => _openParentSheet(isFather: false),
                  onClear: () => setState(() => _motherPet = null),
                ),
              ],
            ),
          ),
        ],
      ),
    ),

    // ── Step 5: 메모 ─────────────────────────────────────────────────────────
    StepConfig(
      title: '그룹과 메모',
      desc: '필요할 때만 적어요 (선택).',
      render: (_) => Column(
        children: [
          // 그룹 — 사용자가 마음대로 쓰는 묶음 (랙·브리딩·분양 예정 등). 1개체 1그룹
          SField(
            label: '그룹',
            hint: '목록에서 그룹으로 모아 보기',
            child: _GroupPicker(
              selectedId: _groupId,
              onChanged: (id) => setState(() => _groupId = id),
            ),
          ),
          SField(
            label: '메모',
            // 사육환경·병원 이력처럼 길게 쓰는 칸이라 다른 메모칸보다 크게 둔다
            child: AppMemoField(
              controller: _memoCtrl,
              minLines: 6,
              maxLines: 10,
              hintText: '예: 온도 26°C · 습도 70%\n2024.11.18 — 첫 동물병원 검진 (이상 없음)',
            ),
          ),
          const SizedBox(height: 16),
          // 검색 허용 토글
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: AppRadius.brLg,
              color: AppColors.surface,
              border: Border.all(color: AppColors.paleLine),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('검색 허용',
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary)),
                      const SizedBox(height: 4),
                      Text('공개 시 다른 사용자가 일련번호로 이 개체를 검색할 수 있어요.',
                          style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.paleInk2)),
                    ],
                  ),
                ),
                AppToggle(
                  value: _isPublic,
                  onToggle: () => setState(() => _isPublic = !_isPublic),
                ),
              ],
            ),
          ),
          // 야생생물법 신고 — **지금은 폼에서 가려 둔다**
          // (`kShowLegalReportFields`). 앱이 신고 접수를 거들 수 없는데 토글만
          // 남아 있으면 등록할 때마다 숙제처럼 걸린다 (2026-10-14 사용자 결정).
          //
          // 되살릴 때의 자리는 **메모 스텝**이다 — '선택' 묶음이라서. 전용
          // 스텝으로 떼면 모든 개체 등록이 한 단계 길어지는데, 신고 대상이
          // 아닌 종이 훨씬 많다.
          if (kShowLegalReportFields) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: AppRadius.brLg,
                color: AppColors.surface,
                border: Border.all(color: AppColors.paleLine),
              ),
              child: Column(
                children: [
                  _ReportToggleRow(
                    title: '보관신고 완료',
                    desc: '지정관리 야생동물 — 관할 지자체에 신고',
                    value: _keepingReported,
                    onToggle: () =>
                        setState(() => _keepingReported = !_keepingReported),
                  ),
                  const Divider(height: 1, color: AppColors.paleLine),
                  _ReportToggleRow(
                    title: 'CITES 양도·양수 신고 완료',
                    desc: '국제적 멸종위기종 — 관할 유역환경청에 신고',
                    value: _citesReported,
                    onToggle: () =>
                        setState(() => _citesReported = !_citesReported),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '신고는 WIMS(야생동물종합관리시스템)에서 직접 해야 해요. '
                '여기 켜 두면 개체마다 신고했는지 기억해 둘 수 있어요.',
                style: const TextStyle(
                    fontSize: 11, color: AppColors.paleInk3, height: 1.5),
              ),
            ),
          ],
        ],
      ),
    ),

    // ── Step 6: 확인 ─────────────────────────────────────────────────────────
    StepConfig(
      title: isEdit ? '수정 내용을 확인하세요' : '등록 내용을 확인하세요',
      desc: '"수정"으로 각 단계를 다시 고칠 수 있어요.',
      render: (ctx) => StepSummary(
        goEdit: ctx.goEdit,
        groups: [
          StepSummaryGroup(label: '기본', step: 0, rows: [
            StepSummaryRow(k: '이름', v: _nameCtrl.text),
          ]),
          StepSummaryGroup(label: '종·모프', step: 1, rows: [
            StepSummaryRow(k: '종', v: _species?.nameKo ?? ''),
            StepSummaryRow(
              k: '모프',
              v: _selectedMorphs.isEmpty
                  ? ''
                  : _selectedMorphs.map((m) => m.nameKo).join(', '),
              muted: _selectedMorphs.isEmpty,
            ),
          ]),
          StepSummaryGroup(label: '성별·날짜', step: 2, rows: [
            StepSummaryRow(k: '성별', v: _gender),
            StepSummaryRow(
              k: _terms.hatchDate,
              v: () {
                final base = _hatchPrecision == 'MONTH' && _hatchYear != null && _hatchMonth != null
                    ? '$_hatchYear년 ${_hatchMonth}월 (연·월)'
                    : (_hatchDate != null ? _fmtDate(_hatchDate!) : '');
                return base.isEmpty ? '' : (_hatchApproximate ? '약 $base' : base);
              }(),
              muted: _hatchDate == null && (_hatchYear == null || _hatchMonth == null),
            ),
            StepSummaryRow(
              k: '입양일',
              v: _adoptUnknown ? '모름' : (_adoptDate != null ? _fmtDate(_adoptDate!) : ''),
              muted: _adoptUnknown || _adoptDate == null,
            ),
          ]),
          StepSummaryGroup(label: isEdit ? '부모' : '몸무게·부모', step: 3, rows: [
            if (!isEdit)
              StepSummaryRow(
                k: '몸무게',
                v: _weightCtrl.text.isNotEmpty ? '${_weightCtrl.text} $_weightUnit' : '',
                muted: _weightCtrl.text.isEmpty,
              ),
            StepSummaryRow(
              k: '부 / 모',
              v: '${_fatherPet?.name ?? '—'} / ${_motherPet?.name ?? '—'}',
              muted: _fatherPet == null && _motherPet == null,
            ),
          ]),
          StepSummaryGroup(label: '그룹·메모', step: 4, rows: [
            StepSummaryRow(
              k: '그룹',
              v: ref.watch(petGroupListProvider).valueOrNull
                      ?.where((g) => g.id == _groupId)
                      .firstOrNull
                      ?.name ??
                  '',
              muted: _groupId == null,
            ),
            StepSummaryRow(k: '메모', v: _memoCtrl.text, muted: _memoCtrl.text.isEmpty),
            StepSummaryRow(k: '검색', v: _isPublic ? '공개' : '비공개'),
            if (kShowLegalReportFields)
              StepSummaryRow(
                k: '신고',
                v: [
                  if (_keepingReported) '보관신고',
                  if (_citesReported) 'CITES',
                ].join(' · '),
                muted: !_keepingReported && !_citesReported,
              ),
          ]),
        ],
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    if (!_initialized) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        body: const SafeArea(
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: StepShell(
          headerTitle: widget.petId == null ? '개체 등록' : '개체 수정',
          // 단계 진행 강조는 개체색이 아니라 브랜드색이다 — 이건 '누구냐'가
          // 아니라 '어디까지 왔냐'라서.
          accentInk: AppColors.brandAction,
          steps: _steps,
          doneLabel: widget.petId == null ? '개체 저장' : '수정 완료',
          onDone: _submit,
          onCancel: () => context.pop(),
          confirmOnCancel: true,
          // 수정은 **요약 화면에서 시작**한다 — 고칠 한 곳만 찾아 들어가는 게 보통이고,
          // 1단계부터 다시 훑게 하면 등록을 또 하는 기분이 된다.
          // ⚠️ 상수를 박지 말 것: 단계가 하나 늘자 4 번이 요약이 아니게 되어 밀렸다.
          initialStep: widget.petId != null ? _steps.length - 1 : 0,
        ),
      ),
    );
  }
}

// ── 팔레트 피커 ────────────────────────────────────────────────────────────────

// ── 날짜 필드 ──────────────────────────────────────────────────────────────────

class _DateField extends StatelessWidget {
  final DateTime? date;
  final bool unknown;
  final VoidCallback onTap;
  final void Function(bool) onUnknownChanged;
  final String Function(DateTime) fmtDate;

  const _DateField({
    required this.date,
    required this.unknown,
    required this.onTap,
    required this.onUnknownChanged,
    required this.fmtDate,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        GestureDetector(
          onTap: unknown ? null : onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: AppRadius.brLg,
              color: unknown ? AppColors.paleBgAlt : AppColors.surface,
              border: Border.all(color: AppColors.paleLine),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 16,
                  color: unknown ? AppColors.paleInk3 : AppColors.paleInk2,
                ),
                const SizedBox(width: 8),
                Text(
                  date != null ? fmtDate(date!) : '날짜 선택',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: date == null || unknown ? AppColors.paleInk3 : AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () => onUnknownChanged(!unknown),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  borderRadius: AppRadius.brLg,
                  color: unknown ? AppColors.primary : AppColors.surface,
                  border: Border.all(
                    color: unknown ? AppColors.primary : AppColors.paleLine,
                    width: 1.5,
                  ),
                ),
                child: unknown
                    ? const Icon(Icons.check, size: 16, color: AppColors.paleBg)
                    : null,
              ),
              const SizedBox(width: 8),
              const Text(
                '모르겠어요',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.paleInk2),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ── 몸무게 단위 토글 ────────────────────────────────────────────────────────────

class _WeightUnitToggle extends StatelessWidget {
  final String selected;
  final void Function(String) onChanged;

  const _WeightUnitToggle({required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: AppRadius.brMd,
        color: AppColors.paleBgAlt,
        border: Border.all(color: AppColors.paleLine),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: ['g', 'kg'].map((u) {
          final sel = selected == u;
          return GestureDetector(
            onTap: () => onChanged(u),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: AppRadius.brSm,
                color: sel ? AppColors.surface : Colors.transparent,
              ),
              child: Text(
                u,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w400,
                  color: sel ? AppColors.primary : AppColors.paleInk2,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ── 부모 개체 타일 ─────────────────────────────────────────────────────────────

class _ParentTile extends StatelessWidget {
  final bool isFather;
  final PetCard? pet;
  final VoidCallback onTap;
  final VoidCallback onClear;

  const _ParentTile({
    required this.isFather,
    required this.pet,
    required this.onTap,
    required this.onClear,
  });

  Color _bgOf(PetCard p) {
    // 개체 지정색은 걷어냈다 — 저장된 hex 를 그대로 칠하던 자리다.
    // 자세한 이유는 core/theme/pale_palette.dart 주석 참고.
    return AppColors.paleBgAlt;
  }

  @override
  Widget build(BuildContext context) {
    if (pet == null) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: AppRadius.brLg,
            color: AppColors.surface,
            border: Border.all(color: AppColors.paleLine),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  borderRadius: AppRadius.brMd,
                  color: AppColors.paleBgAlt,
                ),
                child: Center(
                  child: SexIcon(
                    isFather ? PetSex.male : PetSex.female,
                    size: 18,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isFather ? '부 (수컷)' : '모 (암컷)',
                      style: const TextStyle(fontSize: 12, color: AppColors.paleInk3, fontWeight: FontWeight.w600),
                    ),
                    const Text(
                      '일련번호로 검색해 추가',
                      style: TextStyle(fontSize: 13, color: AppColors.paleInk2, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.search, color: AppColors.paleInk3, size: 20),
            ],
          ),
        ),
      );
    }

    // 이미 고른 상태에서도 **카드 전체가 탭 타겟**이다 — 다시 누르면 시트가 열려
    // 다른 개체로 갈아끼운다. 예전엔 X 로 비운 뒤 빈 칸을 다시 눌러야만 바꿀 수 있었다.
    // (X 는 IconButton 이라 제스처 경쟁에서 항상 이긴다 — 비우기가 먹히는 쪽이 여기다.)
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: AppRadius.brLg,
          color: AppColors.surface,
          border: Border.all(color: AppColors.primary.withValues(alpha: 0.35), width: 1.2),
        ),
        child: Row(
          children: [
            PetAvatar(
              imageUrl: pet!.profileImageUrl,
              size: 42,
              background: _bgOf(pet!),
              iconColor: AppColors.primary,
              subcategory: pet!.speciesSubcategory,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(pet!.name,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: AppColors.primary),
                      overflow: TextOverflow.ellipsis),
                  Text(
                    '${pet!.serialNo} · ${pet!.speciesName}',
                    style: const TextStyle(fontSize: 12, color: AppColors.paleInk3),
                    overflow: TextOverflow.ellipsis,
                  ),
                  // 남의 개체를 부모로 걸 수 있으므로, 내 개체가 아니면 소유자를 드러낸다
                  if (!pet!.owner.isMe)
                    Text(
                      pet!.owner.isOrphaned
                          ? '정보 없음'
                          : pet!.owner.userId == null
                              ? (pet!.owner.nickname ?? '비공개')
                              : '@${pet!.owner.nickname}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: '선택 지우기',
              onPressed: onClear,
              icon: const Icon(Icons.close, size: 20),
              color: AppColors.paleInk3,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }
}

/// 이름 칸 아래 한 줄. 쓸 수 있음 · 이미 있음, 그리고 **모를 때는 빈 줄**.
///
/// 상태가 두 개뿐인 건 의도적이다 — '확인 중'을 글자로 띄우면 타이핑하는 동안
/// 문구가 계속 바뀌어 깜빡이고, 확인이 오래 걸리는 것처럼 읽힌다. 못 물어봤을 때도
/// 조용하다: 확인에 실패한 걸 '사용 가능'으로 둘러대면 화면이 거짓말을 한다.
///
/// **자리를 항상 차지한다**(빈 상태도 같은 높이). 안내가 나타날 때마다 아래 내용이
/// 밀려 내려가면 입력하는 중에 화면이 출렁인다.
class _NameCheckLine extends StatelessWidget {
  /// null = 아직 모른다 (입력 중 · 확인 실패)
  final bool? available;

  const _NameCheckLine({required this.available});

  @override
  Widget build(BuildContext context) {
    final text = switch (available) {
      true => '사용할 수 있는 이름이에요',
      false => '이미 같은 이름의 개체가 있어요',
      null => '',
    };
    // 높이는 글자(12 * 1.4 ≒ 17) + 위 여백 6 보다 넉넉해야 한다.
    // 20 으로 잡았을 때 받침이 잘려 나갔다.
    return SizedBox(
      height: 26,
      child: Padding(
        padding: const EdgeInsets.only(top: 6, left: 2),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: available == false ? AppColors.error : AppColors.brandAction,
          ),
        ),
      ),
    );
  }
}

// ── 해칭일 입력 필드 (정밀도 선택 포함) ─────────────────────────────────────────

class _HatchDateField extends StatelessWidget {
  final String precision;          // 'DAY' or 'MONTH'
  final DateTime? date;            // DAY precision
  final int? year;                 // MONTH precision
  final int? month;                // MONTH precision
  final bool approximate;
  final void Function(String) onPrecisionChanged;
  final VoidCallback onPickDay;
  final VoidCallback onPickYearMonth;
  final void Function(bool) onApproximateChanged;
  final String Function(DateTime) fmtDate;

  const _HatchDateField({
    required this.precision,
    required this.date,
    required this.year,
    required this.month,
    required this.approximate,
    required this.onPrecisionChanged,
    required this.onPickDay,
    required this.onPickYearMonth,
    required this.onApproximateChanged,
    required this.fmtDate,
  });

  String get _displayText {
    if (precision == 'MONTH') {
      if (year != null && month != null) return '$year년 ${month}월';
      return '연·월 선택';
    } else {
      return date != null ? fmtDate(date!) : '날짜 선택';
    }
  }

  bool get _hasValue => precision == 'MONTH'
      ? (year != null && month != null)
      : date != null;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // 정밀도 토글
        Container(
          decoration: BoxDecoration(
            borderRadius: AppRadius.brMd,
            color: AppColors.paleBgAlt,
            border: Border.all(color: AppColors.paleLine),
          ),
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PrecisionTab(
                label: '연·월만',
                active: precision == 'MONTH',
                onTap: () => onPrecisionChanged('MONTH'),
              ),
              _PrecisionTab(
                label: '정확한 날짜',
                active: precision == 'DAY',
                onTap: () => onPrecisionChanged('DAY'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // 날짜 선택 버튼
        GestureDetector(
          onTap: precision == 'MONTH' ? onPickYearMonth : onPickDay,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: AppRadius.brLg,
              color: AppColors.surface,
              border: Border.all(color: AppColors.paleLine),
            ),
            child: Row(
              children: [
                const Icon(Icons.calendar_today_outlined, size: 16, color: AppColors.paleInk2),
                const SizedBox(width: 8),
                Text(
                  _displayText,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: _hasValue ? AppColors.primary : AppColors.paleInk3,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () => onApproximateChanged(!approximate),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  borderRadius: AppRadius.brLg,
                  color: approximate ? AppColors.primary : AppColors.surface,
                  border: Border.all(
                    color: approximate ? AppColors.primary : AppColors.paleLine,
                    width: 1.5,
                  ),
                ),
                child: approximate
                    ? const Icon(Icons.check, size: 16, color: AppColors.paleBg)
                    : null,
              ),
              const SizedBox(width: 8),
              const Text(
                '정확하지 않아요',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.paleInk2),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PrecisionTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _PrecisionTab({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: AppRadius.brSm,
          color: active ? AppColors.surface : Colors.transparent,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? AppColors.primary : AppColors.paleInk2,
          ),
        ),
      ),
    );
  }
}

// ── 연·월 선택 바텀시트 ──────────────────────────────────────────────────────────

class _YearMonthPickerSheet extends StatefulWidget {
  final int initialYear;
  final int initialMonth;

  const _YearMonthPickerSheet({
    required this.initialYear,
    required this.initialMonth,
  });

  @override
  State<_YearMonthPickerSheet> createState() => _YearMonthPickerSheetState();
}

class _YearMonthPickerSheetState extends State<_YearMonthPickerSheet> {
  late int _year;
  late int _month;
  late final TextEditingController _yearCtrl;

  static const _monthLabels = ['1월','2월','3월','4월','5월','6월','7월','8월','9월','10월','11월','12월'];

  @override
  void initState() {
    super.initState();
    _year = widget.initialYear;
    _month = widget.initialMonth;
    _yearCtrl = TextEditingController(text: '$_year');
  }

  @override
  void dispose() {
    _yearCtrl.dispose();
    super.dispose();
  }

  void _commitYear() {
    final v = int.tryParse(_yearCtrl.text);
    final now = DateTime.now().year;
    if (v != null && v >= 1990 && v <= now) {
      setState(() => _year = v);
    } else {
      _yearCtrl.text = '$_year';
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    // 홈 대시보드의 연·월 선택 시트와 같은 골격이다 (AppSheet 슬롯).
    // 키보드 회피(viewInsets)도 AppSheet 가 직접 처리한다.
    return AppSheet(
      title: '태어난 시기를 선택하세요',
      primaryLabel: '$_year년 $_month월 선택',
      onPrimary: () => Navigator.pop(context, (_year, _month)),
      // 연·월 선택 — 입력 칸과 월 칩이 올라앉을 흰 면이 필요하다.
      child: SheetCard(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 연도 선택
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Row(
              children: [
                GestureDetector(
                  onTap: _year > 1990 ? () => setState(() { _year--; _yearCtrl.text = '$_year'; }) : null,
                  child: Icon(Icons.chevron_left, size: 28,
                      color: _year > 1990 ? AppColors.primary : AppColors.paleLine),
                ),
                Expanded(
                  child: Center(
                    child: SizedBox(
                      width: 90,
                      child: TextField(
                        controller: _yearCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        textAlign: TextAlign.center,
                        onSubmitted: (_) => _commitYear(),
                        onEditingComplete: _commitYear,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                          fontFamily: 'monospace',
                        ),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                          suffixText: '년',
                          suffixStyle: TextStyle(fontSize: 16, color: AppColors.paleInk2, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: _year < now.year ? () => setState(() { _year++; _yearCtrl.text = '$_year'; }) : null,
                  child: AppIcon(AppIcons.chevronRight, size: 28,
                      color: _year < now.year ? AppColors.primary : AppColors.paleLine),
                ),
              ],
            ),
          ),
          // 월 그리드
          Padding(
            padding: EdgeInsets.zero,
            child: GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 2.0,
              children: List.generate(12, (i) {
                final m = i + 1;
                final isFuture = _year == now.year && m > now.month;
                final selected = _month == m;
                return GestureDetector(
                  onTap: isFuture ? null : () => setState(() => _month = m),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    decoration: BoxDecoration(
                      borderRadius: AppRadius.brLg,
                      color: selected
                          ? AppColors.primary
                          : isFuture
                              ? AppColors.paleBgAlt
                              : AppColors.card,
                      border: Border.all(
                        color: selected ? AppColors.primary : AppColors.paleLine,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        _monthLabels[i],
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? AppColors.paleBg
                              : isFuture
                                  ? AppColors.paleInk3
                                  : AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
        ),
      ),
    );
  }
}

/// 신고 여부 한 줄 — 제목 + 설명 + 토글.
///
/// 메모 스텝의 '검색 허용' 줄과 같은 꼴이지만, 두 줄이 한 박스 안에
/// 들어가 구분선을 공유하므로 박스 장식은 부모가 들고 이 위젯은 내용만 그린다.
class _ReportToggleRow extends StatelessWidget {
  final String title;
  final String desc;
  final bool value;
  final VoidCallback onToggle;

  const _ReportToggleRow({
    required this.title,
    required this.desc,
    required this.value,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary)),
                const SizedBox(height: 4),
                Text(desc,
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.paleInk2)),
              ],
            ),
          ),
          AppToggle(value: value, onToggle: onToggle),
        ],
      ),
    );
  }
}

/// 개체 폼의 그룹 고르기 — 칩 한 줄로 바로 고른다. 맨 끝 '+ 새 그룹'은 이름을 받아
/// 만들고 곧장 골라 둔다 (마이 > 개체 그룹까지 갔다 올 필요 없게).
class _GroupPicker extends ConsumerWidget {
  final int? selectedId;
  final ValueChanged<int?> onChanged;
  const _GroupPicker({required this.selectedId, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(petGroupListProvider).valueOrNull ?? const [];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        AppChip(
          label: '없음',
          selected: selectedId == null,
          onTap: () => onChanged(null),
        ),
        for (final g in groups)
          AppChip(
            label: g.name,
            selected: selectedId == g.id,
            onTap: () => onChanged(g.id),
          ),
        AppChip(
          label: '+ 새 그룹',
          selected: false,
          onTap: () async {
            final created = await showPetGroupNameSheet(context);
            if (created != null) onChanged(created.id);
          },
        ),
      ],
    );
  }
}
