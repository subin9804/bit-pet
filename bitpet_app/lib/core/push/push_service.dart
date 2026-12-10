import 'dart:convert';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../firebase_options.dart';
import '../../features/notification/providers/notification_provider.dart';
import '../router/app_router.dart';
import 'device_token_repository.dart';

/// AndroidManifest 의 default_notification_channel_id, 서버 FcmProperties.androidChannelId 와 동일해야 함
const String kDefaultChannelId = 'bitpet_default_channel';
const String _kChannelName = '테일로그 알림';
const String _kChannelDescription = '루틴 알람, 댓글·좋아요 등 테일로그 알림';

final _localNotifications = FlutterLocalNotificationsPlugin();

// ─── 루틴 알림 울림 방식 (2026-12-03) ──────────────────────────────────────────
//
// 서버는 울림 방식을 지원하는 기기(토큰 등록 때 alertCapable=true)에 루틴 알림을
// **data-only** 로 보낸다. OS 가 대신 띄우는 일반 푸시로는 '끌 때까지 반복'을 만들 수 없어서
// 앱이 직접 그린다. 방식은 마이페이지 > 알림 설정에서 고르고 기본은 '푸시 알림'(SILENT)이다.
//
// 소리·진동은 Android 8+ 에서 **채널에 묶여** 알림마다 바꿀 수 없다 → 방식마다 채널 하나.
// ⛔ 채널을 한 번 만들면 소리·진동 설정을 앱이 바꿀 수 없다(사용자 설정이 우선). 바꿔야 하면 새 id 로.

const _kActionAlertSettings = 'routine_alert_settings';

/// 알림의 '끄기' 버튼 — 앱을 열지 않고 알림만 지운다(지우면 반복 울림도 멈춘다).
/// 지우는 건 플러그인의 ActionBroadcastReceiver 가 한다 (cancelNotification 기본 true)
const _kActionDismiss = 'routine_alert_dismiss';

/// Notification.FLAG_INSISTENT — 사용자가 알림을 누르거나 밀거나 알림창을 열 때까지 소리·진동 반복
const _kFlagInsistent = 4;

final _kAlarmVibration = Int64List.fromList([0, 800, 600, 800]);

/// '알람' 방식 — 끌 때까지 반복 + 잠금화면 알람 화면 (2026-12-08).
///
/// **폰 소리 모드를 따른다**: 알림 음량(usage=notification)으로 울려서 벨소리 모드면 소리+진동,
/// 진동 모드면 진동만, 무음이면 소리·진동 없이 화면만 켜진다. 사용자 요청 — 폰을 무음으로 두면 안 울려야 한다.
/// 예전 'routine_alert_sound'(알람 음량 → 무음이어도 울림)·'routine_alert_vibrate' 두 채널은 이 하나로 합쳤다.
/// 채널 소리 설정은 만든 뒤 못 바꿔서 새 id 로 만들고 옛 채널은 지운다.
final _routineAlarmChannel = AndroidNotificationChannel(
  'routine_alert_alarm',
  '루틴 알림 · 알람',
  description: '끌 때까지 반복해서 울려요. 폰 소리 모드를 따라요',
  importance: Importance.max,
  sound: const UriAndroidNotificationSound('content://settings/system/alarm_alert'),
  audioAttributesUsage: AudioAttributesUsage.notification,
  enableVibration: true,
  vibrationPattern: _kAlarmVibration,
);

/// '푸시 알림' 방식 — 다른 앱 알림처럼 폰 기본 알림음·진동으로 한 번 울린다 (2026-12-08).
/// 예전 'routine_alert_silent'(소리·진동 끔)은 '무음'이 헷갈린다는 제보로 없앴다.
/// 채널 소리 설정은 만든 뒤 못 바꿔서 새 id 로 만들고 옛 채널은 지운다.
const _routineSilentChannel = AndroidNotificationChannel(
  'routine_alert_push',
  '루틴 알림 · 푸시',
  description: '다른 앱 알림처럼 한 번 울려요',
  importance: Importance.high,
);

Future<void> _createChannels(FlutterLocalNotificationsPlugin plugin) async {
  final android = plugin.resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();
  if (android == null) return;
  await android.createNotificationChannel(const AndroidNotificationChannel(
    kDefaultChannelId,
    _kChannelName,
    description: _kChannelDescription,
    importance: Importance.high,
  ));
  for (final ch in [_routineAlarmChannel, _routineSilentChannel]) {
    await android.createNotificationChannel(ch);
  }
  for (final old in ['routine_alert_silent', 'routine_alert_sound', 'routine_alert_vibrate']) {
    await android.deleteNotificationChannel(channelId: old);
  }
}

/// 서버가 직접 그리라고 보낸 루틴 알림인가 (data-only + alertMode)
bool _isDrawnRoutineAlert(RemoteMessage m) =>
    m.notification == null && m.data['alertMode'] != null;

Future<void> _showRoutineAlert(FlutterLocalNotificationsPlugin plugin, RemoteMessage m) async {
  final data = m.data;
  final mode = data['alertMode'];
  final ch = switch (mode) {
    // VIBRATE 는 예전 '알람 진동' — 이제 '알람' 하나로 합쳐 진동 여부는 폰 모드가 정한다
    'SOUND' || 'VIBRATE' => _routineAlarmChannel,
    _ => _routineSilentChannel,
  };
  final ringing = mode == 'SOUND' || mode == 'VIBRATE';

  await plugin.show(
    id: _routineAlertId(data) ?? (m.hashCode & 0x7fffffff),
    title: data['title'],
    body: data['body'],
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        ch.id,
        ch.name,
        channelDescription: ch.description,
        importance: ch.importance,
        priority: ringing ? Priority.max : Priority.high,
        playSound: ch.playSound,
        sound: ch.sound,
        enableVibration: ch.enableVibration,
        vibrationPattern: ch.vibrationPattern,
        audioAttributesUsage: ch.audioAttributesUsage,
        category: ringing ? AndroidNotificationCategory.alarm : AndroidNotificationCategory.reminder,
        additionalFlags: ringing ? Int32List.fromList([_kFlagInsistent]) : null,
        // 울리는 방식이면 잠금화면 위로 알람 화면(RoutineAlarmScreen)을 바로 띄운다 (2026-12-08).
        // 폰을 쓰는 중이면 OS 가 화면 대신 상단 배너로 보여준다.
        // Android 14+ 는 사용자가 '전체 화면 알림'을 허용해야 한다 → 알림 설정 화면에서 안내
        fullScreenIntent: ringing,
        // 어디를 눌러야 꺼지는지 모르겠다는 제보 (2026-12-08) — '끄기'를 맨 앞에 둔다
        actions: const [
          AndroidNotificationAction(_kActionDismiss, '끄기'),
          AndroidNotificationAction(_kActionAlertSettings, '울림 방식 바꾸기',
              showsUserInterface: true),
        ],
      ),
    ),
    // 그린 시각을 실어 둔다 — 한참 지난 알림을 누르면 알람 화면 대신 바로 홈으로 (_isStaleAlarm)
    payload: jsonEncode({...data, 'shownAt': DateTime.now().millisecondsSinceEpoch}),
  );
}

/// 알람 화면은 막 울린 알림에만 띄운다 (2026-12-09 사용자 요청 — "이미 지난 건데 화면이 뜬다").
/// 울리는 동안(배너를 바로 누르는 경우)만 알람 화면, 그 뒤 알림창에서 누르면 그냥 홈으로. 알림창을 내리면 반복음이 멈추므로
/// 실제로는 울리는 중 배너를 누를 때만 이 안에 든다. 시각이 없는 건 이 변경 전에 그린 알림이라 지난 것으로 본다
const _kAlarmFreshFor = Duration(minutes: 1);

bool _isStaleAlarm(Map<String, dynamic> data) {
  final shownAt = int.tryParse('${data['shownAt']}');
  if (shownAt == null) return true;
  return DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(shownAt)) > _kAlarmFreshFor;
}

int? _routineAlertId(Map<String, dynamic> data) {
  final id = int.tryParse('${data['notificationId']}');
  return id == null ? null : id & 0x7fffffff;
}

/// 루틴 알림을 지운다 — 반복 울림(FLAG_INSISTENT)도 같이 멈춘다. 알람 화면이 닫힐 때 부른다
Future<void> cancelRoutineAlert(Map<String, dynamic> data) async {
  final id = _routineAlertId(data);
  if (id == null) return;
  try {
    await _localNotifications.cancel(id: id);
  } catch (e) {
    debugPrint('[FCM] 루틴 알림 지우기 실패: $e');
  }
}

/// 앱을 열지 않는 알림 버튼('끄기')이 눌렸을 때. 알림을 지우는 건 플러그인이 이미 했다 —
/// 이 콜백이 등록돼 있어야 플러그인이 백그라운드 엔진을 헛되이 띄우다 경고를 남기지 않는다
@pragma('vm:entry-point')
void routineAlertBackgroundResponse(NotificationResponse response) {}

/// 앱이 종료/백그라운드 상태일 때 도착한 메시지 핸들러.
/// 별도 isolate 에서 실행되므로 Firebase 를 다시 초기화해야 한다.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // notification 페이로드가 있으면 OS가 알아서 트레이에 띄운다.
  // 루틴 알림(data-only)만 여기서 직접 그린다 — 별도 isolate 라 플러그인도 새로 초기화한다.
  if (_isDrawnRoutineAlert(message)) {
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveBackgroundNotificationResponse: routineAlertBackgroundResponse,
    );
    await _createChannels(plugin);
    await _showRoutineAlert(plugin, message);
  }
}

final pushServiceProvider = Provider<PushService>((ref) => PushService(ref));

/// FCM 초기화 · 디바이스 토큰 등록 · 포그라운드 알림 표시 · 알림 탭 라우팅을 담당한다.
class PushService {
  final Ref _ref;
  PushService(this._ref);

  bool _initialized = false;
  String? _currentToken;

  /// 로그인 이후 호출. 권한 요청 → 채널 생성 → 토큰 등록 → 리스너 연결.
  Future<void> initialize() async {
    if (_initialized) {
      await registerToken();
      return;
    }

    final messaging = FirebaseMessaging.instance;

    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      debugPrint('[FCM] 알림 권한 거부됨 — 푸시 표시 불가 (토큰 등록은 계속 진행)');
    }

    await _setupLocalNotifications();

    // 포그라운드: OS가 알림을 띄우지 않으므로 로컬 알림으로 직접 표시
    // 알림함·빨간 점도 바로 갱신한다 — 안 하면 앱을 다시 열 때까지 새 알림이 안 보인다
    FirebaseMessaging.onMessage.listen((m) {
      _ref.invalidate(notificationListProvider);
      _showForegroundNotification(m);
    });

    // 백그라운드 상태에서 알림 탭으로 앱 복귀
    FirebaseMessaging.onMessageOpenedApp.listen(_handleMessageTap);

    // 종료 상태에서 알림 탭으로 앱 시작
    final initialMessage = await messaging.getInitialMessage();
    if (initialMessage != null) {
      _handleMessageTap(initialMessage);
    }

    // 종료 상태에서 우리가 직접 그린 알림(루틴 알림)을 눌러 앱 시작
    try {
      final launch = await _localNotifications.getNotificationAppLaunchDetails();
      final response = launch?.notificationResponse;
      if (launch?.didNotificationLaunchApp == true && response != null) {
        _onLocalResponse(response);
      }
    } catch (e) {
      debugPrint('[FCM] 알림 실행 정보 조회 실패: $e');
    }

    messaging.onTokenRefresh.listen(_sendTokenToServer);

    _initialized = true;
    await registerToken();
  }

  /// 현재 기기의 FCM 토큰을 서버에 등록
  Future<void> registerToken() async {
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) {
        await _sendTokenToServer(token);
      }
    } catch (e) {
      debugPrint('[FCM] 토큰 등록 실패: $e');
    }
  }

  static const _fcmTimeout = Duration(seconds: 3);

  /// 로그아웃·탈퇴 시 호출 — 서버에서 토큰 삭제 후 로컬 토큰도 폐기해 다음 로그인 때
  /// 새로 발급받는다. **절대 멈추지 않는 것이 이 함수의 계약이다.**
  ///
  /// 🔴 `FirebaseMessaging.getToken()` 은 FCM 서버에 닿지 못하면 **예외를 던지지 않고
  /// 그냥 안 돌아온다.** 예전엔 이 호출이 try 밖에 있었고, 부르는 쪽은 try/catch 로만
  /// 감싸고 있었다 — try/catch 는 예외를 잡을 뿐 멈춤은 잡지 못한다. 그래서 로그아웃을
  /// 누르면 여기서 멈춘 채 토큰 삭제도, 화면 이동도 일어나지 않았다
  /// (증상은 "확인을 눌렀는데 아무 일도 없다", 에러 한 줄 없이).
  ///
  /// 푸시 정리는 실패해도 잃을 게 적다 — 서버는 `UNREGISTERED` 응답을 받으면 죽은
  /// 토큰을 스스로 지운다. 반면 로그아웃이 막히는 건 사용자가 앱을 쓸 수 없는 상태다.
  /// 그래서 **모든 단계에 시간을 끊고, 안 되면 그냥 넘어간다.**
  Future<void> unregisterToken() async {
    var token = _currentToken;
    if (token == null) {
      try {
        token = await FirebaseMessaging.instance.getToken().timeout(_fcmTimeout);
      } catch (e) {
        debugPrint('[FCM] 토큰 조회 실패·시간초과 — 해제 생략: $e');
        return;
      }
    }
    if (token == null) return;
    try {
      await _ref
          .read(deviceTokenRepositoryProvider)
          .unregister(token)
          .timeout(_fcmTimeout);
    } catch (e) {
      debugPrint('[FCM] 토큰 해제 실패: $e');
    }
    try {
      await FirebaseMessaging.instance.deleteToken().timeout(_fcmTimeout);
    } catch (e) {
      debugPrint('[FCM] 토큰 삭제 실패: $e');
    }
    _currentToken = null;
  }

  Future<void> _sendTokenToServer(String token) async {
    try {
      await _ref.read(deviceTokenRepositoryProvider).register(
            deviceToken: token,
            platform: Platform.isIOS ? 'IOS' : 'ANDROID',
            deviceInfo: _deviceInfo(),
            // iOS 는 data-only 푸시를 앱이 그릴 수 없다 → 일반 푸시를 받는다
            alertCapable: Platform.isAndroid,
          );
      _currentToken = token;
      debugPrint('[FCM] 디바이스 토큰 등록 완료');
    } catch (e) {
      debugPrint('[FCM] 디바이스 토큰 서버 등록 실패: $e');
    }
  }

  String _deviceInfo() {
    final info = '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    return info.length > 255 ? info.substring(0, 255) : info;
  }

  Future<void> _setupLocalNotifications() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings();

    await _localNotifications.initialize(
      settings: const InitializationSettings(android: androidInit, iOS: iosInit),
      onDidReceiveNotificationResponse: _onLocalResponse,
      onDidReceiveBackgroundNotificationResponse: routineAlertBackgroundResponse,
    );
    await _createChannels(_localNotifications);
  }

  /// 우리가 그린 알림을 눌렀을 때. '울림 방식 바꾸기' 버튼이면 알림 설정으로 간다.
  /// 루틴 알림 본문(또는 잠금화면 전체화면 알림)이면 알람 화면을 연다.
  void _onLocalResponse(NotificationResponse response) {
    if (response.actionId == _kActionDismiss) return;
    if (response.actionId == _kActionAlertSettings) {
      _openOver(_ref.read(routerProvider), '/my/notifications', base: '/my');
      return;
    }
    final payload = response.payload;
    if (payload == null) return;
    final data = Map<String, dynamic>.from(jsonDecode(payload) as Map);
    if (data['type'] == 'ROUTINE_ALARM' && data['alertMode'] != null && !_isStaleAlarm(data)) {
      _openAlarm(data, overHome: true);
      return;
    }
    _routeToTarget(data);
  }

  /// 알람 화면을 연다. 이미 떠 있으면 새 알람으로 갈아 끼운다(두 겹으로 쌓지 않는다).
  /// [overHome] — 알림을 눌러 들어온 경우. 홈 위에 올려 닫으면 홈으로 돌아가게 한다
  void _openAlarm(Map<String, dynamic> data, {required bool overHome}) {
    final router = _ref.read(routerProvider);
    final here = router.routerDelegate.currentConfiguration.uri.path;
    if (here == '/routine-alarm') {
      router.pushReplacement('/routine-alarm', extra: data);
    } else if (overHome) {
      router.go('/home');
      router.push('/routine-alarm', extra: data);
    } else {
      router.push('/routine-alarm', extra: data);
    }
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    if (_isDrawnRoutineAlert(message)) {
      await _showRoutineAlert(_localNotifications, message);
      // 앱을 보고 있을 때는 OS 가 전체화면을 띄우지 않는다 — 울리는 방식이면 직접 연다
      final mode = message.data['alertMode'];
      if (mode == 'SOUND' || mode == 'VIBRATE') {
        _openAlarm(Map<String, dynamic>.from(message.data), overHome: false);
      }
      return;
    }
    final notification = message.notification;
    if (notification == null) return;

    await _localNotifications.show(
      id: notification.hashCode,
      title: notification.title,
      body: notification.body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          kDefaultChannelId,
          _kChannelName,
          channelDescription: _kChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
      ),
      payload: jsonEncode(message.data),
    );
  }

  void _handleMessageTap(RemoteMessage message) => _routeToTarget(message.data);

  /// 폰 상단 알림창에 남은 우리 앱 푸시를 모두 걷는다.
  ///
  /// 안드로이드 런처 아이콘의 빨간 숫자는 **알림창에 남은 푸시 개수**다 — 앱 안 알림함에서
  /// 읽거나 지워도 알림창의 푸시는 그대로라 숫자가 안 사라졌다 (2026-11-20 사용자 제보).
  /// 알림함을 열었다는 건 알림을 확인했다는 뜻이라 그때 같이 걷는다.
  /// 서버가 푸시로 보낸 것(FCM 이 직접 띄운 것)도 앱 소유라 cancelAll 로 함께 지워진다.
  Future<void> clearTray() async {
    try {
      await _localNotifications.cancelAll();
    } catch (e) {
      debugPrint('[FCM] 알림창 정리 실패: $e');
    }
  }

  /// 서버 FcmSender.buildData() 가 실어 보낸 type/참조 ID 로 이동 대상을 결정한다.
  void _routeToTarget(Map<String, dynamic> data) {
    final router = _ref.read(routerProvider);
    final type = data['type'] as String?;

    // 알림함(_open)과 같은 곳으로 보낸다. 상세는 홈(글은 커뮤니티 목록) 위에 push — go 로 바로 열면
    // 뒤로가기 할 곳이 없어 앱이 닫힌다.
    switch (type) {
      case 'ROUTINE_ALARM':
        router.go('/home');
      case 'COMMUNITY_COMMENT':
      case 'COMMUNITY_LIKE':
        // 서버가 postId 를 풀어 보낸다(댓글은 referenceId 가 commentId). 이전 푸시엔 없다.
        final postId = data['postId'] ??
            (type == 'COMMUNITY_LIKE' ? data['referenceId'] : null);
        // 글은 커뮤니티 목록 위에 연다 — 뒤로가기가 홈보다 목록으로 가는 게
        // 자연스럽다 (2026-11-26 사용자 지적).
        if (postId != null) {
          _openOver(router, '/community/$postId', base: '/community');
        } else {
          _openOverHome(router, '/notifications');
        }
      case 'AI_CONSULTING':
        final petId = data['petId'];
        _openOverHome(router, petId != null ? '/pets/$petId' : '/notifications');
      default:
        _openOverHome(router, '/notifications');
    }
  }

  void _openOverHome(GoRouter router, String location) =>
      _openOver(router, location, base: '/home');

  void _openOver(GoRouter router, String location, {required String base}) {
    router.go(base);
    router.push(location);
  }
}
