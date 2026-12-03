import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api/api_client.dart';
import '../../../core/api/api_response.dart';
import '../../../core/upload/image_upload.dart';
import 'models/post_models.dart';
import 'models/report_models.dart';

final postRepositoryProvider = Provider<PostRepository>((ref) {
  return PostRepository(
    ref.watch(dioProvider),
    ref.watch(imageUploadServiceProvider),
  );
});

class PostRepository {
  final Dio _dio;
  final ImageUploadService _uploader;
  PostRepository(this._dio, this._uploader);

  /// 게시글 사진 업로드 (presign → S3 PUT → register)
  Future<void> uploadPostPhoto(int postId, PickedImage image, int displayOrder) async {
    final presignRes = await _dio.post('/posts/$postId/photos/presign',
        queryParameters: {'filename': image.filename});
    final presign = ApiResponse.fromJson(
      presignRes.data as Map<String, dynamic>,
      (d) => d as Map<String, dynamic>,
    ).data!;
    await _uploader.putToPresignedUrl(
        presign['uploadUrl'] as String, image.bytes, image.contentType);
    await _dio.post('/posts/$postId/photos', data: {
      's3Key': presign['s3Key'],
      'displayOrder': displayOrder,
    });
  }

  /// 이미 올라간 사진 1장 삭제 (수정 화면에서 X 를 누른 경우)
  Future<void> deletePostPhoto(int postId, int photoId) async {
    await _dio.delete('/posts/$postId/photos/$photoId');
  }

  // ── 카테고리 ────────────────────────────────────────────────────────
  Future<List<PostCategory>> getCategories() async {
    final res = await _dio.get('/post-categories');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => (d as List)
          .map((e) => PostCategory.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return apiRes.data ?? [];
  }

  // ── 피드 (페이지네이션 / 공지 상단 고정) ─────────────────────────────
  /// [q] 가 있으면 제목·본문 검색 (2026-12-03). 고정 글도 일반 글처럼 id 순으로 섞인다.
  Future<FeedPage> getFeed(
      {int? categoryId, int? cursor, int size = 20, String? q}) async {
    final res = await _dio.get('/posts', queryParameters: {
      'categoryId': ?categoryId,
      'cursor': ?cursor,
      'q': ?q,
      'size': size,
    });
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => d as Map<String, dynamic>,
    );
    final data = apiRes.data ?? const <String, dynamic>{};
    final content = (data['content'] as List<dynamic>? ?? [])
        .map((e) => Post.fromJson(e as Map<String, dynamic>))
        .toList();
    return FeedPage(
      items: content,
      nextCursor: (data['nextCursor'] as num?)?.toInt(),
    );
  }

  // ── 마이페이지 > 내 게시글 ─────────────────────────────────
  /// [userId] 가 있으면 그 사람이 쓴 글(프로필 화면), 없으면 내 글.
  Future<PostPage> getMyPosts({int page = 0, int size = 20, int? userId}) async {
    final res = await _dio.get(
        userId == null ? '/posts/mine' : '/users/$userId/posts',
        queryParameters: {'page': page, 'size': size});
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => d as Map<String, dynamic>,
    );
    final data = apiRes.data ?? const <String, dynamic>{};
    return PostPage(
      items: (data['content'] as List<dynamic>? ?? [])
          .map((e) => Post.fromJson(e as Map<String, dynamic>))
          .toList(),
      last: data['last'] as bool? ?? true,
      page: data['number'] as int? ?? page,
    );
  }

  /// [userId] 가 있으면 그 사람이 쓴 댓글(보는 사람이 열 수 있는 글에 달린 것만).
  Future<MyCommentPage> getMyComments(
      {int page = 0, int size = 20, int? userId}) async {
    final res = await _dio.get(
        userId == null
            ? '/posts/comments/mine'
            : '/users/$userId/comments',
        queryParameters: {'page': page, 'size': size});
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => d as Map<String, dynamic>,
    );
    final data = apiRes.data ?? const <String, dynamic>{};
    return MyCommentPage(
      items: (data['content'] as List<dynamic>? ?? [])
          .map((e) => MyComment.fromJson(e as Map<String, dynamic>))
          .toList(),
      last: data['last'] as bool? ?? true,
      page: data['number'] as int? ?? page,
    );
  }

  Future<Post> getPost(int id) async {
    final res = await _dio.get('/posts/$id');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Post.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '게시글을 불러오지 못했습니다.');
    }
    return apiRes.data!;
  }

  Future<Post> createPost(CreatePostRequest request) async {
    final res = await _dio.post('/posts', data: request.toJson());
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Post.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '게시글 작성 실패');
    }
    return apiRes.data!;
  }

  Future<Post> updatePost(int id, UpdatePostRequest request) async {
    final res = await _dio.patch('/posts/$id', data: request.toJson());
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => Post.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '게시글 수정 실패');
    }
    return apiRes.data!;
  }

  Future<void> deletePost(int id) async {
    await _dio.delete('/posts/$id');
  }

  // ── 좋아요 (단일 토글) ───────────────────────────────────────────────
  Future<LikeResult> toggleLike(int id) async {
    final res = await _dio.post('/posts/$id/like');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => d as Map<String, dynamic>,
    );
    final data = apiRes.data ?? const <String, dynamic>{};
    return LikeResult(
      liked: data['liked'] as bool? ?? false,
      likeCount: data['likeCount'] as int? ?? 0,
    );
  }

  // ── 댓글 ────────────────────────────────────────────────────────────
  Future<List<PostComment>> getComments(int postId) async {
    final res = await _dio.get('/posts/$postId/comments');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => (d as List)
          .map((e) => PostComment.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return apiRes.data ?? [];
  }

  Future<PostComment> addComment(int postId, String content,
      {int? parentCommentId}) async {
    final res = await _dio.post('/posts/$postId/comments', data: {
      'content': content,
      if (parentCommentId != null) 'parentCommentId': parentCommentId,
    });
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => PostComment.fromJson(d as Map<String, dynamic>),
    );
    if (!apiRes.success || apiRes.data == null) {
      throw ApiException(
          statusCode: res.statusCode ?? 0,
          message: apiRes.message ?? '댓글 작성 실패');
    }
    return apiRes.data!;
  }

  // ── 신고 ────────────────────────────────────────────────────────────
  // 신고는 취소 API 가 없다(이력 보존). 마음이 바뀐 사용자는 차단만 해제한다.

  Future<List<ReportReason>> getReportReasons() async {
    final res = await _dio.get('/reports/reasons');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => (d as List)
          .map((e) => ReportReason.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return apiRes.data ?? [];
  }

  /// 신고 접수. 서버가 **작성자 차단까지 함께** 만든다.
  Future<void> report({
    required ReportTargetType targetType,
    required int targetId,
    required String reasonCd,
    String? detail,
  }) async {
    await _dio.post('/reports', data: {
      'targetType': targetType.code,
      'targetId': targetId,
      'reasonCd': reasonCd,
      if (detail != null && detail.trim().isNotEmpty) 'detail': detail.trim(),
    });
  }

  // ── 차단 ────────────────────────────────────────────────────────────
  Future<List<BlockedUser>> getBlockedUsers() async {
    final res = await _dio.get('/blocks');
    final apiRes = ApiResponse.fromJson(
      res.data as Map<String, dynamic>,
      (d) => (d as List)
          .map((e) => BlockedUser.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
    return apiRes.data ?? [];
  }

  Future<void> blockUser(int userId) async {
    await _dio.post('/blocks/$userId');
  }

  Future<void> unblockUser(int userId) async {
    await _dio.delete('/blocks/$userId');
  }
}
