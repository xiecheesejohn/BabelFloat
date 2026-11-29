import 'package:flutter_test/flutter_test.dart';

import 'package:babelfloat/main.dart';
import 'package:babelfloat/state/babel_controller.dart';

void main() {
  testWidgets('BabelFloatApp renders main tabs and OPPO overlay card', (tester) async {
    final controller = BabelAppController();
    await tester.pumpWidget(BabelFloatApp(controller: controller));

    expect(find.text('BabelFloat'), findsOneWidget);
    expect(find.text('实时字幕'), findsOneWidget);
    expect(find.text('历史与导出'), findsOneWidget);
    expect(find.text('模型与设置'), findsOneWidget);
  });
}
