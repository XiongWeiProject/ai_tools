// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_copy_tool/main.dart';

void main() {
  testWidgets('AI 文案页完整组件展示', (WidgetTester tester) async {
    await tester.pumpWidget(const AiCopyToolApp());

    expect(find.text('AI 文案生成工具'), findsOneWidget);
    expect(find.text('生成文案'), findsOneWidget);
    expect(find.text('生成参数'), findsOneWidget);
    expect(find.text('允许带 emoji'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('历史记录'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('历史记录'), findsOneWidget);
  });
}
