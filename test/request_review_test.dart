import 'package:e_barangay/widgets/operation_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('document form validates, reviews, and keeps edits', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Operation(
            label: 'Request',
            action: 'submit',
            fields: ['purpose', 'copies', 'preferredClaimDate'],
            serviceName: 'Barangay Clearance',
          ),
        ),
      ),
    );
    await tester.tap(find.text('Request'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review request'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a purpose up to 1,000 characters.'),
      findsOneWidget,
    );
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Synthetic purpose');
    await tester.enterText(fields.at(1), '2');
    await tester.enterText(fields.at(2), '2099-03-01');
    await tester.tap(find.text('Review request'));
    await tester.pumpAndSettle();
    expect(find.text('Submit request'), findsOneWidget);
    expect(find.text('Barangay Clearance'), findsOneWidget);
    await tester.tap(find.text('Back to edit'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(fields.at(0)).controller!.text,
      'Synthetic purpose',
    );
  });
}
