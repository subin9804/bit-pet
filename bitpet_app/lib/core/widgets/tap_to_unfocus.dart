import 'package:flutter/widgets.dart';

/// 입력 중 빈 곳을 누르면 포커스를 풀어 키보드를 내린다 (2026-12-25 사용자 요청 —
/// 검색·폼 작성 중 키보드를 내릴 방법이 없어 불편했다).
///
/// `MaterialApp.builder` 에서 앱 전체를 한 번 감싼다 — 화면마다 달지 말 것.
/// 바텀시트·다이얼로그도 이 아래 Navigator 에 뜨므로 같이 적용된다.
///
/// 부모 쪽 `onTap` 은 제스처 경쟁에서 자식에게 진다. 그래서:
/// - 버튼·목록 행·다른 입력칸을 누르면 그쪽 동작만 일어난다 (입력칸 이동 시 키보드가 깜빡이지 않는다)
/// - 스크롤은 탭이 아니라 포커스를 건드리지 않는다
/// - 아무 동작 없는 빈 곳을 눌렀을 때만 포커스가 풀린다
class TapToUnfocus extends StatelessWidget {
  final Widget child;
  const TapToUnfocus({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: child,
    );
  }
}
