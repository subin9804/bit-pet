// 랜딩(tailog.me) 히어로 폰 목업에 넣는 홈 화면 컷 — 앱 목 모드 데이터를 그대로 쓴다.
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/core/mock/mock_repositories.dart';
import 'package:bitpet_app/features/home/presentation/dashboard_tab.dart';
import 'package:bitpet_app/features/home/presentation/home_screen.dart';
import 'fakes.dart';
import 'harness.dart';

void main() {
  testWidgets('홈 — 랜딩 목업용', (t) async {
    await shot(t, 'home_landing',
        const HomeScreen(location: '/', child: DashboardTab()),
        overrides: [...loggedIn(), ...buildMockOverrides()]);
  });
}
