enum NotificationType {
  ROUTINE_ALARM,      // 루틴 스케줄 알람
  COMMUNITY_COMMENT,  // 내 게시글에 댓글 (referenceId = commentId)
  COMMUNITY_LIKE,     // 내 게시글에 좋아요 (referenceId = postId)
  AI_CONSULTING,      // AI 개체 컨설팅 완료 (referenceId = petId)
  SYSTEM,             // 공지·점검 등 시스템 알림
}

/// SKIPPED = 수신 설정으로 푸시를 보내지 않음. 알림함에는 그대로 보인다
/// (끈 것은 폰이 울리는 것이지 무슨 일이 있었는지가 아니다).
enum NotificationStatus { PENDING, SENT, FAILED, READ, SKIPPED }

/// 알림 수신 설정.
///
/// 화면에는 한 목록이지만 저장 위치가 셋으로 갈린다 — 종류별 토글은 알림 설정 테이블,
/// [system]은 끌 수 없는 상수, [marketing]은 약관 동의 이력이다.
/// 루틴 알림 울림 방식 (2026-12-03). 서버 RoutineAlertMode 와 같은 값.
/// 2026-12-08: '무음'이 헷갈린다는 제보로 SILENT 를 '푸시 알림'(폰 알림 설정대로 한 번 울림)으로 바꿨다.
/// 서버 코드값(SILENT)은 그대로 둔다 — 이미 저장된 설정이 있다.
enum RoutineAlertMode {
  silent('SILENT', '푸시 알림'),
  sound('SOUND', '알람');

  final String code;
  final String label;
  const RoutineAlertMode(this.code, this.label);

  /// 모르는 값·구버전 서버는 기본값(푸시 알림)
  /// 예전 'VIBRATE'(알람 진동)는 '알람'으로 합쳤다 (2026-12-08) — 진동 여부는 폰 모드가 정한다
  static RoutineAlertMode fromCode(String? code) => code == 'VIBRATE'
      ? sound
      : values.firstWhere((m) => m.code == code, orElse: () => silent);
}

class NotificationPref {
  final bool routine;
  final bool comment;
  final bool postLike;
  final bool system; // 항상 true. 끌 수 없다
  final bool marketing;
  final RoutineAlertMode routineAlertMode;

  const NotificationPref({
    required this.routine,
    required this.comment,
    required this.postLike,
    required this.system,
    required this.marketing,
    this.routineAlertMode = RoutineAlertMode.silent,
  });

  factory NotificationPref.fromJson(Map<String, dynamic> json) => NotificationPref(
        routine: json['routine'] as bool? ?? true,
        comment: json['comment'] as bool? ?? true,
        postLike: json['postLike'] as bool? ?? true,
        system: json['system'] as bool? ?? true,
        marketing: json['marketing'] as bool? ?? false,
        routineAlertMode: RoutineAlertMode.fromCode(json['routineAlertMode'] as String?),
      );
}

class NotificationLog {
  final int id;
  final NotificationType notificationType;
  final int? petId;
  final int? routineId;
  final int? referenceId;

  /// 알림함 '바로가기'가 열 게시글. 댓글 알림은 referenceId 가 댓글 id 라 서버가 글 id 로 풀어 준다.
  /// 커뮤니티 알림이 아니거나 글·댓글이 지워졌으면 null.
  final int? postId;
  final String title;
  final String body;
  final DateTime sentAt;
  final NotificationStatus status;

  const NotificationLog({
    required this.id,
    required this.notificationType,
    this.petId,
    this.routineId,
    this.referenceId,
    this.postId,
    required this.title,
    required this.body,
    required this.sentAt,
    required this.status,
  });

  bool get isRead => status == NotificationStatus.READ;

  NotificationLog copyAsRead() => NotificationLog(
        id: id,
        notificationType: notificationType,
        petId: petId,
        routineId: routineId,
        referenceId: referenceId,
        postId: postId,
        title: title,
        body: body,
        sentAt: sentAt,
        status: NotificationStatus.READ,
      );

  factory NotificationLog.fromJson(Map<String, dynamic> json) => NotificationLog(
        id: json['id'] as int,
        notificationType: NotificationType.values.firstWhere(
          (e) => e.name == json['notificationType'],
          orElse: () => NotificationType.SYSTEM,
        ),
        petId: json['petId'] as int?,
        routineId: json['routineId'] as int?,
        referenceId: json['referenceId'] as int?,
        postId: json['postId'] as int?,
        title: json['title'] as String,
        body: json['body'] as String? ?? '',
        sentAt: DateTime.parse(json['sentAt'] as String),
        status: NotificationStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => NotificationStatus.SENT,
        ),
      );
}
