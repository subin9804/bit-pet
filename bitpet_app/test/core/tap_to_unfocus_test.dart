import 'package:bitpet_app/core/widgets/tap_to_unfocus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FocusNode a;
  late FocusNode b;
  var pressed = 0;

  Widget app() => MaterialApp(
        builder: (context, child) => TapToUnfocus(child: child!),
        home: Scaffold(
          body: Column(children: [
            TextField(key: const Key('a'), focusNode: a),
            TextField(key: const Key('b'), focusNode: b),
            ElevatedButton(onPressed: () => pressed++, child: const Text('btn')),
            const Expanded(child: SizedBox.expand(key: Key('empty'))),
          ]),
        ),
      );

  setUp(() {
    a = FocusNode();
    b = FocusNode();
    pressed = 0;
  });

  testWidgets('빈 곳을 누르면 포커스가 풀린다', (t) async {
    await t.pumpWidget(app());
    await t.tap(find.byKey(const Key('a')));
    await t.pump();
    expect(a.hasFocus, isTrue);
    await t.tap(find.byKey(const Key('empty')));
    await t.pump();
    expect(a.hasFocus, isFalse);
  });

  testWidgets('다른 입력칸을 누르면 그쪽으로 옮겨간다', (t) async {
    await t.pumpWidget(app());
    await t.tap(find.byKey(const Key('a')));
    await t.pump();
    await t.tap(find.byKey(const Key('b')));
    await t.pump();
    expect(b.hasFocus, isTrue);
  });

  testWidgets('버튼은 원래 동작만 한다', (t) async {
    await t.pumpWidget(app());
    await t.tap(find.byKey(const Key('a')));
    await t.pump();
    await t.tap(find.text('btn'));
    await t.pump();
    expect(pressed, 1);
  });

  testWidgets('바텀시트 안에서도 풀린다', (t) async {
    final c = FocusNode();
    await t.pumpWidget(MaterialApp(
      builder: (context, child) => TapToUnfocus(child: child!),
      home: Builder(
        builder: (ctx) => Scaffold(
          body: TextButton(
            onPressed: () => showModalBottomSheet(
              context: ctx,
              builder: (_) => SizedBox(
                height: 300,
                child: Column(children: [
                  TextField(key: const Key('c'), focusNode: c),
                  const Expanded(child: SizedBox.expand(key: Key('sheetEmpty'))),
                ]),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('c')));
    await t.pump();
    expect(c.hasFocus, isTrue);
    await t.tap(find.byKey(const Key('sheetEmpty')));
    await t.pump();
    expect(c.hasFocus, isFalse);
    expect(find.byKey(const Key('c')), findsOneWidget); // 시트는 안 닫힘
  });
}
