import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sts_retail/presentation/feature_user/backup/backup_screen.dart';
import 'package:sts_retail/data/models/models_shared/report_date_range.dart';

void main() {
  test('invoice downloads send period only for exports', () async {
    final dio = Dio();
    var calls = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls++;
          expect(
            options.path,
            calls == 1 ? '/purchases/export' : '/purchases/import/template',
          );
          expect(
            options.queryParameters['dateRange'],
            calls == 1 ? 'THIS_YEAR' : null,
          );
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: <int>[80, 75],
            ),
          );
        },
      ),
    );
    final resource = sheetResources.firstWhere(
      (item) => item.path == '/purchases',
    );
    await SheetService(
      dio,
    ).download(resource, template: false, dateRange: ReportDateRange.thisYear);
    await SheetService(
      dio,
    ).download(resource, template: true, dateRange: ReportDateRange.thisYear);
    expect(resource.importRoles.contains('ACCOUNTANT'), isFalse);
    final sales = sheetResources.firstWhere((item) => item.path == '/sales');
    expect(sales.readRoles.contains('CASHIER'), isTrue);
    expect(sales.importRoles.contains('CASHIER'), isFalse);
  });

  test('checks a multipart file and retains 422 row errors', () async {
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.path, '/stock/import');
          expect(options.queryParameters['dryRun'], true);
          final form = options.data as FormData;
          expect(form.files.single.key, 'file');
          expect(form.files.single.value.filename, 'stock.xlsx');
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 422,
              data: {
                'success': false,
                'data': {
                  'rows': 2,
                  'imported': 0,
                  'dryRun': true,
                  'errors': [
                    {
                      'line': 3,
                      'identifier': 'ABC',
                      'message': 'Invalid quantity',
                    },
                  ],
                },
              },
            ),
          );
        },
      ),
    );
    final result = await SheetService(dio).upload(
      sheetResources.firstWhere((resource) => resource.path == '/stock'),
      PlatformFile(name: 'stock.xlsx', size: 1, bytes: Uint8List.fromList([1])),
      dryRun: true,
    );
    expect(result.imported, 0);
    expect(result.errors.single.line, 3);
    expect(result.errors.single.identifier, 'ABC');
  });

  test('parses product error identifiers and downloads export bytes', () async {
    final report = SheetReport.fromResponse(
      jsonDecode(
        '{"rows":1,"imported":0,"dryRun":true,"errors":[{"line":2,"product":"Milk","message":"Invalid"}]}',
      ) as Map<String, dynamic>,
    );
    expect(report.errors.single.identifier, 'Milk');
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.path, '/inventory/products/export');
          expect(options.responseType, ResponseType.bytes);
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: <int>[80, 75],
            ),
          );
        },
      ),
    );
    expect(
      await SheetService(dio).download(sheetResources[1], template: false),
      [80, 75],
    );
  });
}
