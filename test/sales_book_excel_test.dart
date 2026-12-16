import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sts_retail/data/models/models_user/sales_book_model.dart';
import 'package:sts_retail/presentation/feature_user/sales_reports/services/sales_book_excel.dart';

void main() {
  test('exports bill rows as text and amounts as numbers', () {
    final book = SalesBookModel.fromJson({
      'firmName': 'A & B',
      'pan': '001',
      'duration': 'Today',
      'rows': [
        {
          'date': '2026-01-01',
          'billNumber': '001',
          'buyerName': '=Example',
          'buyerPan': '0001',
          'totalSales': 123.5,
        },
      ],
      'total': {'totalSales': 123.5},
    });
    final files = ZipDecoder().decodeBytes(buildSalesBookExcel(book));
    final sheet = utf8.decode(
      files.findFile('xl/worksheets/sheet1.xml')!.content as List<int>,
    );
    expect(sheet, contains('A &amp; B'));
    expect(sheet, contains('<t xml:space="preserve">=Example</t>'));
    expect(sheet, contains('<v>123.5</v>'));
    expect(sheet, contains('>001</t>'));
  });
}
