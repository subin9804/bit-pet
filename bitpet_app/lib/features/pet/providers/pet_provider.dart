import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/models/pet_models.dart';
import '../data/pet_repository.dart';
import '../../nfc/data/models/tag_models.dart';

final petListProvider =
    StateNotifierProvider<PetListNotifier, AsyncValue<List<Pet>>>((ref) {
  return PetListNotifier(ref.watch(petRepositoryProvider));
});

class PetListNotifier extends StateNotifier<AsyncValue<List<Pet>>> {
  final PetRepository _repo;
  PetListNotifier(this._repo) : super(const AsyncValue.loading()) {
    load();
  }

  /// 폐사(이별) 개체는 항상 목록 마지막으로 (stable sort)
  static List<Pet> _sorted(List<Pet> list) {
    final alive    = list.where((p) => !p.isDeceased);
    final deceased = list.where((p) => p.isDeceased);
    return [...alive, ...deceased];
  }

  Future<void> load() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async => _sorted(await _repo.getMyPets()));
  }

  /// 탭 전환·앱 복귀 때의 조용한 갱신 — 보던 목록을 스켈레톤으로 비우지 않고 그 자리에서
  /// 바꿔 끼운다. 실패하면 보던 목록을 그대로 둔다.
  Future<void> refresh() async {
    final next =
        await AsyncValue.guard(() async => _sorted(await _repo.getMyPets()));
    if (!mounted) return;
    if (next.hasValue || !state.hasValue) state = next;
  }

  /// 새 개체는 맨 위 — 서버도 그 사람 목록의 최솟값 - 1 로 넣는다(pet_keeper_rls.sort_order).
  Future<Pet> add(CreatePetRequest request) async {
    final pet = await _repo.createPet(request);
    state.whenData((list) {
      state = AsyncValue.data(_sorted([pet, ...list]));
    });
    return pet;
  }

  /// 순서 바꾸기 — 화면이 먼저 바뀌고(드래그를 놓는 순간) 저장은 뒤따른다.
  /// 이별 개체는 어디에 놓아도 맨 뒤로 돌아간다. 저장이 실패하면 원래 순서로 되돌리고 예외를 올린다.
  Future<void> reorder(List<Pet> ordered) async {
    final before = state.valueOrNull;
    final next = _sorted(ordered);
    state = AsyncValue.data(next);
    try {
      await _repo.reorderPets(next.map((p) => p.id).toList());
    } catch (_) {
      if (before != null) state = AsyncValue.data(before);
      rethrow;
    }
  }

  Future<void> update(int id, Map<String, dynamic> data) async {
    final pet = await _repo.updatePet(id, data);
    state.whenData((list) {
      state = AsyncValue.data(list.map((p) => p.id == id ? pet : p).toList());
    });
  }

  /// 이별하기 — 폐사 처리 후 목록 재정렬
  Future<void> markDeceased(int id, {DateTime? date}) async {
    final pet = await _repo.markDeceased(id, date: date);
    state.whenData((list) {
      state = AsyncValue.data(
          _sorted(list.map((p) => p.id == id ? pet : p).toList()));
    });
  }

  /// 이별 취소
  Future<void> revertDeceased(int id) async {
    final pet = await _repo.revertDeceased(id);
    state.whenData((list) {
      state = AsyncValue.data(
          _sorted(list.map((p) => p.id == id ? pet : p).toList()));
    });
  }

  Future<void> remove(int id) async {
    await _repo.deletePet(id);
    state.whenData((list) {
      state = AsyncValue.data(list.where((p) => p.id != id).toList());
    });
  }

  /// 일괄 삭제 — 서버가 전부 성공 아니면 전부 실패로 처리하므로,
  /// 실패 시 예외가 올라오고 목록은 손대지 않는다.
  Future<void> removeAll(List<int> ids) async {
    final deleted = (await _repo.deletePets(ids)).toSet();
    state.whenData((list) {
      state = AsyncValue.data(
          list.where((p) => !deleted.contains(p.id)).toList());
    });
  }
}

final petDetailProvider =
    FutureProvider.family<Pet, int>((ref, id) {
  return ref.watch(petRepositoryProvider).getPet(id);
});

/// 가계도 (부모·자식 + 각 노드의 소유자 정보)
final genealogyProvider =
    FutureProvider.family<Genealogy, int>((ref, petId) {
  return ref.watch(petRepositoryProvider).getGenealogy(petId);
});

/// 남의 공개 개체 프로필(이름표와 같은 응답) — 가계도 카드에서 공개 개체를 눌렀을 때
final publicPetProfileProvider =
    FutureProvider.family<NfcPetProfile, int>((ref, petId) {
  return ref.watch(petRepositoryProvider).getPublicProfile(petId);
});

/// 공개 프로필 — 가계도 카드의 '@닉네임' 탭
final userProfileProvider =
    FutureProvider.family<PublicUserProfile, int>((ref, userId) {
  return ref.watch(petRepositoryProvider).getUserProfile(userId);
});

// 전체 종 목록 (SpeciesBottomSheet 초기 로드 및 검색용)
final speciesListProvider = FutureProvider<List<Species>>((ref) {
  return ref.watch(petRepositoryProvider).getSpecies();
});

// subcategory 코드(G/L/C/S/T/F/N)별 종 목록
final speciesBySubcategoryProvider =
    FutureProvider.family<List<Species>, String>((ref, subcategory) {
  return ref.watch(petRepositoryProvider).getSpecies(subcategory: subcategory);
});

// 종별 모프 목록 (개체 등록/수정 시 모프 선택용)
final morphsBySpeciesProvider =
    FutureProvider.family<List<Morph>, int>((ref, speciesId) {
  return ref.watch(petRepositoryProvider).getMorphs(speciesId);
});

// 현재 선택된 개체 ID (홈 화면에서 필터용)
final selectedPetIdProvider = StateProvider<int?>((ref) => null);
