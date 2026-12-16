import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sts_retail/presentation/feature_shared/user_manual/user_manual_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled manual contains retail topics and produces a PDF', () async {
    final json = jsonDecode(
      await rootBundle.loadString('assets/manuals/manual.json'),
    ) as List;
    final sections = json
        .map((item) => ManualSection.fromJson(item as Map<String, dynamic>))
        .toList();
    expect(
      sections.any((section) => section.title == 'Make a bill at the POS'),
      isTrue,
    );
    expect(sections.every((section) => section.body.isNotEmpty), isTrue);
    final pdf = await buildManualPdf(sections);
    expect(ascii.decode(pdf.take(5).toList()), '%PDF-');
  });
}
