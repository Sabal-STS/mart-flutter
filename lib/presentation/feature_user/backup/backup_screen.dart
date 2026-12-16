import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../data/models/models_shared/report_date_range.dart';
import '../../feature_shared/auth/controller/auth_controller.dart';

class SheetResource {
  const SheetResource(this.label, this.path, this.readRoles, this.importRoles);
  final String label;
  final String path;
  final Set<String> readRoles;
  final Set<String> importRoles;
  bool get isInvoice => path == '/sales' || path == '/purchases';
}

const _inventory = {'ADMIN', 'STORE_MANAGER', 'INVENTORY_MANAGER'};
const sheetResources = [
  SheetResource('Categories', '/inventory/categories', _inventory, _inventory),
  SheetResource('Products', '/inventory/products', _inventory, _inventory),
  SheetResource(
    'Customers',
    '/customers',
    {
      'ADMIN',
      'STORE_MANAGER',
      'SALES_EXECUTIVE',
      'ACCOUNTANT',
      'CASHIER',
      'CUSTOMER_SUPPORT',
    },
    {'ADMIN', 'STORE_MANAGER', 'ACCOUNTANT'},
  ),
  SheetResource(
    'Vendors',
    '/vendors',
    {
      'ADMIN',
      'STORE_MANAGER',
      'INVENTORY_MANAGER',
      'PURCHASE_OFFICER',
      'ACCOUNTANT',
    },
    {
      'ADMIN',
      'STORE_MANAGER',
      'INVENTORY_MANAGER',
      'PURCHASE_OFFICER',
      'ACCOUNTANT',
    },
  ),
  SheetResource('Stock', '/stock', {
    'ADMIN',
    'STORE_MANAGER',
    'INVENTORY_MANAGER',
    'STORE_KEEPER',
  }, _inventory),
  SheetResource(
    'Purchases',
    '/purchases',
    {
      'ADMIN',
      'STORE_MANAGER',
      'INVENTORY_MANAGER',
      'PURCHASE_OFFICER',
      'STORE_KEEPER',
      'ACCOUNTANT',
    },
    {'ADMIN', 'STORE_MANAGER', 'INVENTORY_MANAGER', 'PURCHASE_OFFICER'},
  ),
  SheetResource(
    'Sales',
    '/sales',
    {
      'ADMIN',
      'STORE_MANAGER',
      'SALES_EXECUTIVE',
      'ACCOUNTANT',
      'CASHIER',
      'CUSTOMER_SUPPORT',
    },
    {'ADMIN', 'STORE_MANAGER', 'ACCOUNTANT'},
  ),
];

class SheetReport {
  const SheetReport(this.rows, this.imported, this.dryRun, this.errors);
  final int rows;
  final int imported;
  final bool dryRun;
  final List<SheetError> errors;

  factory SheetReport.fromResponse(Map<String, dynamic> body) {
    final raw = body['data'] is Map
        ? Map<String, dynamic>.from(body['data'] as Map)
        : body;
    if (raw['rows'] is! num ||
        raw['errors'] is! List ||
        raw['dryRun'] is! bool ||
        raw['imported'] is! num) {
      throw const FormatException('Unexpected import report from server.');
    }
    return SheetReport(
      (raw['rows'] as num).toInt(),
      (raw['imported'] as num).toInt(),
      raw['dryRun'] as bool,
      (raw['errors'] as List)
          .map((e) => SheetError.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
    );
  }
}

class SheetError {
  const SheetError(this.line, this.identifier, this.message);
  final int line;
  final String identifier;
  final String message;
  factory SheetError.fromJson(Map<String, dynamic> json) => SheetError(
    (json['line'] as num?)?.toInt() ?? 0,
    (json['identifier'] ?? json['product'] ?? '').toString(),
    (json['message'] ?? 'Import error').toString(),
  );
}

class SheetService {
  const SheetService(this.dio);
  final Dio dio;
  Future<Uint8List> download(
    SheetResource resource, {
    required bool template,
    ReportDateRange dateRange = ReportDateRange.thisMonth,
  }) async {
    final response = await dio.get<List<int>>(
      '${resource.path}/${template ? 'import/template' : 'export'}',
      queryParameters: !template && resource.isInvoice
          ? {'dateRange': dateRange.apiValue}
          : null,
      options: Options(responseType: ResponseType.bytes),
    );
    if (response.data == null || response.data!.isEmpty)
      throw const FormatException('The downloaded file is empty.');
    return Uint8List.fromList(response.data!);
  }

  Future<SheetReport> upload(
    SheetResource resource,
    PlatformFile file, {
    required bool dryRun,
  }) async {
    final response = await dio.post<Map<String, dynamic>>(
      '${resource.path}/import',
      queryParameters: {'dryRun': dryRun},
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(file.bytes!, filename: file.name),
      }),
      options: Options(
        validateStatus: (status) => status == 200 || status == 422,
      ),
    );
    if (response.data == null)
      throw const FormatException('Empty import response.');
    final report = SheetReport.fromResponse(response.data!);
    if (response.statusCode == 422 && report.errors.isEmpty)
      throw const FormatException('Import was rejected without row details.');
    return report;
  }
}

String _message(Object error) => error is DioException
    ? ApiException.fromDioException(error).message
    : error.toString();

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});
  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool busy = false;
  final Map<String, ReportDateRange> ranges = {};
  Future<void> download(SheetResource resource, bool template) async {
    setState(() => busy = true);
    try {
      final bytes = await SheetService(ref.read(dioClientProvider)).download(
        resource,
        template: template,
        dateRange: ranges[resource.path] ?? ReportDateRange.thisMonth,
      );
      final filename =
          '${resource.label.toLowerCase()}_${template ? 'import_template' : 'export'}.xlsx';
      await FilePicker.platform.saveFile(
        dialogTitle: 'Save $filename',
        fileName: filename,
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
        bytes: bytes,
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: ${_message(error)}')),
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final role = auth is AuthAuthenticated ? auth.session.role : null;
    final resources = sheetResources
        .where((item) => item.readRoles.contains(role))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Backup and export')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            'Spreadsheet tools',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text(
            'Download Excel exports or templates, and check a spreadsheet before importing it. Exports cover these individual lists; they are not a full system backup.',
          ),
          if (resources.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Text('No spreadsheet tools are available for your role.'),
            ),
          for (final resource in resources)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      resource.label,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (resource.label == 'Stock')
                      const Text(
                        'Stock imports create adjustments. Review the type and quantities carefully.',
                      ),
                    if (resource.label == 'Vendors')
                      const Text(
                        'Only admins and accountants can import opening balances.',
                      ),
                    if (resource.isInvoice) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: 260,
                        child: DropdownButtonFormField<ReportDateRange>(
                          initialValue:
                              ranges[resource.path] ??
                              ReportDateRange.thisMonth,
                          decoration: const InputDecoration(
                            labelText: 'Export period',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            for (final range in ReportDateRange.values)
                              DropdownMenuItem(
                                value: range,
                                child: Text(range.label),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (range) {
                                  if (range != null)
                                    setState(
                                      () => ranges[resource.path] = range,
                                    );
                                },
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () => download(resource, true),
                          icon: const Icon(Icons.description_outlined),
                          label: const Text('Template'),
                        ),
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () => download(resource, false),
                          icon: const Icon(Icons.download),
                          label: const Text('Export Excel'),
                        ),
                        if (resource.importRoles.contains(role))
                          FilledButton.icon(
                            onPressed: busy
                                ? null
                                : () => showDialog<void>(
                                    context: context,
                                    builder: (_) =>
                                        _ImportDialog(resource: resource),
                                  ),
                            icon: const Icon(Icons.upload_file),
                            label: const Text('Import'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ImportDialog extends ConsumerStatefulWidget {
  const _ImportDialog({required this.resource});
  final SheetResource resource;
  @override
  ConsumerState<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends ConsumerState<_ImportDialog> {
  PlatformFile? file;
  SheetReport? report;
  String? error;
  bool busy = false;
  bool completed = false;

  Future<void> pick() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls', 'csv'],
        withData: true,
      );
      if (result != null && mounted)
        setState(() {
          file = result.files.single;
          report = null;
          error = null;
          completed = false;
        });
    } catch (e) {
      if (mounted) setState(() => error = _message(e));
    }
  }

  Future<void> run(bool dryRun) async {
    if (file?.bytes == null) {
      setState(() => error = 'Choose an Excel or CSV file first.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      report = null;
    });
    try {
      final result = await SheetService(ref.read(dioClientProvider))
          .upload(widget.resource, file!, dryRun: dryRun);
      if (!mounted) return;
      setState(() {
        report = result;
        completed = !dryRun && result.errors.isEmpty && !result.dryRun;
      });
    } catch (e) {
      if (mounted) setState(() => error = _message(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Import ${widget.resource.label}'),
    content: SizedBox(
      width: 650,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Choose an .xlsx, .xls or .csv file. Check it first; if any row has an error, nothing is imported.',
            ),
            if (widget.resource.label == 'Stock')
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Each row creates a stock adjustment. Importing the same file again applies the adjustments again.',
                ),
              ),
            if (widget.resource.isInvoice) ...[
              const SizedBox(height: 8),
              const Text(
                'Use one row per item. Rows with the same bill number form one bill; a blank bill number continues the previous bill. Products can be identified by barcode, SKU, product code or name. Leave unit or rate blank to use the product defaults.',
              ),
              const SizedBox(height: 8),
              Text(
                widget.resource.path == '/purchases'
                    ? 'Purchases add stock and update the vendor balance. Importing old purchases after opening stock can count goods twice. Vendors are matched by name or PAN.'
                    : 'Historical sales do not change stock or sync to IRD/CBMS. Credit or partially paid bills must identify a registered customer by phone. The Nepali date is calculated from the AD date when omitted.',
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy ? null : pick,
              icon: const Icon(Icons.attach_file),
              label: Text(file?.name ?? 'Choose file'),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (report case final result?) ...[
              const SizedBox(height: 12),
              Text(
                result.errors.isNotEmpty
                    ? '${result.rows} rows checked; ${result.errors.length} problems. Nothing was imported.'
                    : result.dryRun
                    ? '${result.rows} rows checked. Ready to import.'
                    : '${result.imported} ${widget.resource.isInvoice ? 'bills' : 'rows'} imported.',
              ),
              for (final issue in result.errors)
                ListTile(
                  dense: true,
                  title: Text(
                    'Line ${issue.line}${issue.identifier.isEmpty ? '' : ' - ${issue.identifier}'}',
                  ),
                  subtitle: Text(issue.message),
                ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      if (!completed)
        TextButton(
          onPressed: busy || file == null ? null : () => run(true),
          child: const Text('Check file'),
        ),
      if (!completed && report?.dryRun == true && report!.errors.isEmpty)
        FilledButton(
          onPressed: busy ? null : () => run(false),
          child: const Text('Import checked file'),
        ),
    ],
  );
}
