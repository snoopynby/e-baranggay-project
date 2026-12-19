import 'package:e_barangay/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses Material 3 and the barangay palette', () {
    expect(portalTheme.useMaterial3, isTrue);
    expect(portalTheme.colorScheme.primary, const Color(0xFF193B78));
    expect(portalTheme.colorScheme.secondary, const Color(0xFF702B36));
    expect(portalTheme.colorScheme.tertiary, const Color(0xFFEBCB50));
    expect(portalTheme.scaffoldBackgroundColor, const Color(0xFFF4F6FA));
  });
}
