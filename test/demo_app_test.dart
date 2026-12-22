// The demo build's screens, with no server: flutter test --dart-define=DEMO=true test/demo_app_test.dart
// (skipped in a normal test run).
import 'package:flutter_test/flutter_test.dart';
import 'package:pick_and_bite/api.dart';
import 'package:pick_and_bite/demo/demo_server.dart';
import 'package:pick_and_bite/main.dart';
import 'package:pick_and_bite/screens/account.dart' show LoginPage;
import 'package:pick_and_bite/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('the demo starts without a server and a sample student signs in', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const PickAndBiteApp());
    await tester.runAsync(app.start);
    await settle(tester);
    expect(app.server, 'demo');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await settle(tester);
    expect(find.text('Bean & Brew Van'), findsWidgets);

    final context = tester.element(find.byType(Shell));
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LoginPage()));
    await settle(tester);
    expect(find.textContaining('password123'), findsOneWidget);
    await tester.tap(find.text('Fill in a sample account'));
    await settle(tester);
    expect(find.text('student1@msa.edu.eg'), findsOneWidget);

    await tester.tap(find.widgetWithText(SubmitButton, 'Sign in'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    expect(app.role, 'user');
    expect(app.me?['email'], 'student1@msa.edu.eg');
    expect(find.text('Home'), findsWidgets);
    await tester.pump(const Duration(seconds: 20)); // the welcome message and request timers run out
  }, skip: !kDemo);
}
