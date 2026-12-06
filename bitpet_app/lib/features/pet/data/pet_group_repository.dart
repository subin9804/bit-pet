import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/api_response.dart';

/// 개체 그룹 — 사용자가 이름만 붙이는 묶음 (랙·용도·라인 등, 쓰는 사람 마음).
/// 사람마다 따로라 공유받은 개체도 내 그룹에 넣을 수 있다. 1개체 1그룹.
class PetGroup {
  final int id;
  final String name;

  /// 내가 이 그룹에 넣은 개체 수
  final int petCount;

  const PetGroup({required this.id, required this.name, this.petCount = 0});

  factory PetGroup.fromJson(Map<String, dynamic> json) => PetGroup(
        id: (json['id'] as num).toInt(),
        name: json['name'] as String? ?? '',
        petCount: (json['petCount'] as num?)?.toInt() ?? 0,
      );
}

/// 그룹 이름 최대 길이 — 서버 `pet_group_mst.name varchar(20)` 과 같다
const int kPetGroupNameMax = 20;

final petGroupRepositoryProvider = Provider<PetGroupRepository>((ref) {
  return PetGroupRepository(ref.watch(dioProvider));
});

class PetGroupRepository {
  final Dio _dio;
  PetGroupRepository(this._dio);

  Future<List<PetGroup>> list() async {
    final res = await _dio.get('/pet-groups');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => (d as List)
          .map((e) => PetGroup.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '그룹을 불러오지 못했어요');
    }
    return apiRes.data!;
  }

  Future<PetGroup> create(String name) async {
    final res = await _dio.post('/pet-groups', data: {'name': name});
    return _one(res, '그룹을 만들지 못했어요');
  }

  Future<PetGroup> rename(int id, String name) async {
    final res = await _dio.patch('/pet-groups/$id', data: {'name': name});
    return _one(res, '이름을 바꾸지 못했어요');
  }

  /// 그룹만 지운다 — 든 개체는 '그룹 없음'으로 돌아간다
  Future<void> delete(int id) async {
    final res = await _dio.delete('/pet-groups/$id');
    _ok(res, '그룹을 지우지 못했어요');
  }

  /// 개체를 그룹에 넣는다. [groupId] null = 그룹에서 빼기
  Future<void> assign(int petId, int? groupId) async {
    final res = await _dio.put('/pets/$petId/group', data: {'groupId': groupId});
    _ok(res, '그룹을 바꾸지 못했어요');
  }

  PetGroup _one(Response res, String fallback) {
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => PetGroup.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0, message: apiRes.message ?? fallback);
    }
    return apiRes.data!;
  }

  void _ok(Response res, String fallback) {
    final apiRes =
        ApiResponse.fromJson(res.data as Map<String, dynamic>, (_) => null);
    if (!apiRes.success) {
      throw ApiException(
          statusCode: res.statusCode ?? 0, message: apiRes.message ?? fallback);
    }
  }
}

/// 내 그룹 목록. 그룹을 만들거나 지운 뒤에는 invalidate 한다.
final petGroupListProvider = FutureProvider<List<PetGroup>>((ref) {
  return ref.watch(petGroupRepositoryProvider).list();
});
