import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bitpet_app/core/theme/app_colors.dart';
import 'package:bitpet_app/features/record/data/feed_recent_repository.dart';
import 'package:bitpet_app/features/record/presentation/widgets/feed_items_editor.dart';
import 'harness.dart';

/// 급여 편집기 — '빠른 추가'와 담긴 '급여 내용'이 섞여 보이지 않는지 (2026-12-21).
const _recent = [
  FeedFormData(foodType: FoodType.custom, customText: '냉동 마우스', sizeLabel: '1마리'),
  FeedFormData(foodType: FoodType.custom, customText: '귀뚜라미', sizeLabel: '5마리'),
  FeedFormData(foodType: FoodType.custom, customText: '슈퍼푸드', sizeLabel: '2g'),
];

Widget _editor(List<FeedFormData> items) => Scaffold(
      backgroundColor: AppColors.canvas,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
              color: AppColors.card, borderRadius: BorderRadius.circular(20)),
          child: FeedItemsEditor(items: items, onChanged: (_) {}, petId: 1),
        ),
      ),
    );

void main() {
  final overrides = [
    recentFeedsProvider.overrideWith((ref, id) async => const RecentFeeds(_recent)),
  ];
  testWidgets('빠른 추가 — 비었을 때', (t) async {
    await shot(t, 'feed_quick_add_empty', _editor(const []), overrides: overrides,
        before: (t) async => t.pump(const Duration(milliseconds: 100)));
  });
  testWidgets('빠른 추가 — 하나 담김', (t) async {
    await shot(t, 'feed_quick_add_filled', _editor([_recent[0]]), overrides: overrides,
        before: (t) async => t.pump(const Duration(milliseconds: 100)));
  });
}
