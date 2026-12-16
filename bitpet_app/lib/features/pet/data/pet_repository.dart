import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/api_response.dart';
import '../../nfc/data/models/tag_models.dart';
import 'models/pet_models.dart';

final petRepositoryProvider = Provider<PetRepository>((ref) {
  return PetRepository(ref.watch(dioProvider));
});

class PetRepository {
  final Dio _dio;
  PetRepository(this._dio);

  Future<List<Pet>> getMyPets() async {
    final res = await _dio.get('/pets');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => (d as List).map((e) => Pet.fromJson(e as Map<String, dynamic>)).toList(),
    );
    if (!apiRes.success) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '개체 목록을 불러오지 못했습니다.');
    }
    return apiRes.data ?? [];
  }

  Future<Pet?> findBySerial(String serialNo) async {
    try {
      final res = await _dio.get('/pets/by-serial',
          queryParameters: {'serialNo': serialNo.toUpperCase()});
      final apiRes = ApiResponse.fromJson(
        res.data as Map<String, dynamic>,
        (d) => Pet.fromJson(d as Map<String, dynamic>),
      );
      return apiRes.success ? apiRes.data : null;
    } catch (_) {
      return null;
    }
  }

  Future<Pet> getPet(int id) async {
    final res = await _dio.get('/pets/$id');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Pet.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '개체 정보를 불러오지 못했습니다.');
    }
    return apiRes.data!;
  }

  Future<Pet> createPet(CreatePetRequest request) async {
    final res = await _dio.post('/pets', data: request.toJson());
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Pet.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '개체 등록에 실패했습니다.');
    }
    return apiRes.data!;
  }

  Future<Pet> updatePet(int id, Map<String, dynamic> data) async {
    final res = await _dio.patch('/pets/$id', data: data);
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Pet.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '개체 수정에 실패했습니다.');
    }
    return apiRes.data!;
  }

  /// 이별하기 — 폐사 처리 (기록은 그대로 보존)
  /// [date] 이별한 날 — 없으면 서버가 오늘로 둔다.
  Future<Pet> markDeceased(int id, {DateTime? date}) async {
    final res = await _dio.post('/pets/$id/deceased',
        data: date == null ? null : {'deceasedAt': date.toIso8601String().substring(0, 10)});
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Pet.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '이별 처리에 실패했습니다.');
    }
    return apiRes.data!;
  }

  /// 이별 취소 — 폐사 표시 해제
  Future<Pet> revertDeceased(int id) async {
    final res = await _dio.delete('/pets/$id/deceased');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Pet.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '이별 취소에 실패했습니다.');
    }
    return apiRes.data!;
  }

  Future<void> deletePet(int id) async {
    final res = await _dio.delete('/pets/$id');
    final apiRes = ApiResponse<void>.fromJson(
        res.data as Map<String, dynamic>, null);
    if (!apiRes.success) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '개체 삭제에 실패했습니다.');
    }
  }

  /// 개체 일괄 삭제. 서버에서 **전부 성공 아니면 전부 실패**로 처리한다
  /// (소유자가 아닌 개체가 하나라도 섞이면 아무것도 지워지지 않고 403).
  /// 실제로 지워진 id 목록을 돌려준다 — 요청에 중복이 있었다면 더 짧을 수 있다.
  Future<List<int>> deletePets(List<int> ids) async {
    final res = await _dio.delete('/pets', data: {'petIds': ids});
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => ((d as Map<String, dynamic>)['deletedIds'] as List)
          .cast<int>(),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '개체 삭제에 실패했습니다.');
    }
    return apiRes.data!;
  }

  /// 내 목록 순서 저장 — 보이는 순서 그대로의 id. 순서는 사람마다 따로라
  /// 공유받은 개체를 옮겨도 소유자 목록은 그대로다.
  Future<void> reorderPets(List<int> ids) async {
    final res = await _dio.put('/pets/order', data: {'petIds': ids});
    final apiRes = ApiResponse.fromJson(
        res.data as Map<String, dynamic>, (_) => null);
    if (!apiRes.success) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '순서 저장에 실패했습니다.');
    }
  }

  /// 갤러리 사진 하나를 대표(프로필) 사진으로 지정
  Future<Pet> setProfilePhoto(int petId, int photoId) async {
    final res = await _dio.put('/pets/$petId/profile-photo/$photoId');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Pet.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '대표 사진 설정 실패');
    }
    return apiRes.data!;
  }

  // subcategory(G/L/C/S/T/F/N) 또는 category(R/A) 필터 가능, 둘 다 null이면 전체
  Future<List<Species>> getSpecies({String? subcategory, String? category}) async {
    final params = <String, String>{};
    if (subcategory != null) params['subcategory'] = subcategory;
    if (category != null && subcategory == null) params['category'] = category;
    final res = await _dio.get('/species', queryParameters: params.isEmpty ? null : params);
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => (d as List)
          .map((e) => Species.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return apiRes.data ?? [];
  }

  /// 가계도 — 부모·자식 카드에는 남의 개체가 섞일 수 있고, 각 카드에 소유자 정보가 붙는다
  Future<Genealogy> getGenealogy(int petId) async {
    final res = await _dio.get('/pets/$petId/genealogy');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Genealogy.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '가계도를 불러오지 못했습니다.');
    }
    return apiRes.data!;
  }

  /// 남의 공개 개체 프로필 — 이름표와 같은 응답 (2026-12-16). 비공개면 서버가 404로 뭉갠다
  Future<NfcPetProfile> getPublicProfile(int petId) async {
    final res = await _dio.get('/pets/$petId/public-profile');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => NfcPetProfile.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '개체 정보를 불러오지 못했습니다.');
    }
    return apiRes.data!;
  }

  /// 이 이름을 지금 쓸 수 있는지 (폼 입력 중 안내용).
  ///
  /// 못 물어봤으면 **null** 이다. 실패를 true 로 둘러대지 않는 이유는, 그러면 화면이
  /// "사용할 수 있는 이름이에요"라고 **거짓말을 하게** 되기 때문이다. 어차피 통신이
  /// 끊긴 상태에선 저장도 안 되므로, 모를 때는 아무 말도 하지 않는 쪽이 맞다.
  /// (모른다고 입력을 막지도 않는다 — 최종 판정은 저장 시 서버가 한다.)
  Future<bool?> isNameAvailable(String name, {int? excludePetId}) async {
    try {
      final res = await _dio.get('/pets/name-available', queryParameters: {
        'name': name,
        if (excludePetId != null) 'excludePetId': excludePetId,
      });
      final data = (res.data as Map<String, dynamic>)['data'] as Map<String, dynamic>?;
      return data?['available'] as bool?;
    } catch (_) {
      return null;
    }
  }

  /// 앞으로 몇 마리 더 등록할 수 있는지 (일괄 등록 입력 제한 안내용).
  ///
  /// 못 받아오면 **null** — 이때는 제한을 걸지 않는다. 모르는 값으로 입력을 막으면
  /// 여유가 넉넉한 사람이 한 마리도 못 넣는 쪽이 된다. 상한 판정은 저장 시 서버가 한다.
  Future<int?> fetchRemainingPetSlots() async {
    try {
      final res = await _dio.get('/pets/quota');
      final data = (res.data as Map<String, dynamic>)['data'] as Map<String, dynamic>?;
      return (data?['remaining'] as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }

  /// 일련번호로 개체 카드 찾기 — 부모 선택에서 **남의 개체**를 거는 유일한 경로.
  /// 정확히 일치해야 하고, 비공개거나 없는 번호면 서버가 404 → null 로 돌려준다.
  Future<PetCard?> findCardBySerial(String serialNo) async {
    try {
      final res = await _dio.get('/pets/by-serial/card',
          queryParameters: {'serialNo': serialNo.toUpperCase()});
      final apiRes = ApiResponse.fromJson(
        res.data as Map<String, dynamic>,
        (d) => PetCard.fromJson(d as Map<String, dynamic>),
      );
      return apiRes.success ? apiRes.data : null;
    } catch (_) {
      return null;
    }
  }

  /// 공개 프로필 (닉네임 + 공개 개체 목록)
  Future<PublicUserProfile> getUserProfile(int userId) async {
    final res = await _dio.get('/users/$userId/profile');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => PublicUserProfile.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '프로필을 불러오지 못했습니다.');
    }
    return apiRes.data!;
  }

  Future<void> addRelation(int childPetId, int parentPetId, String relationType) async {
    await _dio.post('/pets/relations', data: {
      'parentPetId': parentPetId,
      'childPetId': childPetId,
      'relationType': relationType,
    });
  }

  Future<void> deleteRelation(int relationId) async {
    await _dio.delete('/pets/relations/$relationId');
  }

  // 종별 모프 목록 — GET /species/{speciesId}/morphs
  Future<List<Morph>> getMorphs(int speciesId) async {
    final res = await _dio.get('/species/$speciesId/morphs');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => (d as List)
          .map((e) => Morph.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return apiRes.data ?? [];
  }

  /// 카탈로그에 없는 조합 모프 직접 등록 — POST /species/{speciesId}/morphs/custom
  ///
  /// 같은 종에 같은 이름이 이미 있으면 서버가 새로 만들지 않고 기존 모프를 돌려준다.
  /// 등록된 모프는 본인에게만 보인다.
  Future<Morph> createCustomMorph(int speciesId, String nameKo) async {
    final res = await _dio.post(
      '/species/$speciesId/morphs/custom',
      data: {'nameKo': nameKo},
    );
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Morph.fromJson(d as Map<String, dynamic>),
    );
    return apiRes.data!;
  }
}
