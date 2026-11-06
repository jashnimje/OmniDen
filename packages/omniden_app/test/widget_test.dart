import 'package:flutter_test/flutter_test.dart';
import 'package:omniden_app/main.dart';
import 'package:omniden_engine/omniden_engine.dart';

void main() {
  testWidgets('shows the embedded engine version', (tester) async {
    await tester.pumpWidget(const OmniDenApp());
    expect(find.text('Omni Den engine $omnidenEngineVersion'), findsOneWidget);
  });
}
