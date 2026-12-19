import 'package:e_barangay/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('unconfigured build explains Firebase setup', (tester) async {
    await app.main();
    await tester.pumpAndSettle();
    expect(
      find.text('Firebase configuration is missing. See README.md.'),
      findsOneWidget,
    );
  });
}
