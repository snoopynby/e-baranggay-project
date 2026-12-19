import 'package:e_barangay/screens/catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('home offers simple registration and service entry points', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Home())));
    expect(find.text('Barangay 76-A, Bucana'), findsOneWidget);
    expect(find.text('Register'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('View services'), findsOneWidget);
  });
}
