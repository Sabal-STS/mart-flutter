import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../feature_user/shell/controllers/sidebar_controller.dart';
import '../../feature_user/shell/models/sidebar_menu_registry.dart';
import '../auth/controller/auth_controller.dart';

class ManualSection {
  const ManualSection(this.category, this.title, this.paths, this.body);
  final String category;
  final String title;
  final List<String> paths;
  final String body;

  factory ManualSection.fromJson(Map<String, dynamic> json) => ManualSection(
    json['category'] as String,
    json['title'] as String,
    (json['paths'] as List).cast<String>(),
    json['body'] as String,
  );
}

final manualProvider = FutureProvider<List<ManualSection>>((ref) async {
  final data = jsonDecode(
    await rootBundle.loadString('assets/manuals/manual.json'),
  ) as List;
  return data
      .map((item) => ManualSection.fromJson(item as Map<String, dynamic>))
      .toList();
});

class UserManualScreen extends ConsumerStatefulWidget {
  const UserManualScreen({super.key});

  @override
  ConsumerState<UserManualScreen> createState() => _UserManualScreenState();
}

class _UserManualScreenState extends ConsumerState<UserManualScreen> {
  String query = '';
  ManualSection? selected;

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final superAdmin = auth is AuthAuthenticated && auth.session.isSuperAdmin;
    final sidebar = superAdmin ? null : ref.watch(sidebarControllerProvider);
    final paths = <String>{};
    if (sidebar != null && !sidebar.isLoading && sidebar.error == null) {
      for (final section in sidebar.sections) {
        for (final entry in section.entries) {
          if (entry is ResolvedSidebarLink) paths.add(entry.path);
          if (entry is ResolvedSidebarGroup)
            paths.addAll(entry.children.map((e) => e.path));
        }
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('User Manual')),
      body: ref
          .watch(manualProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, stack) =>
                Center(child: Text('Could not load the manual: $error')),
            data: (all) {
              final scope = all
                  .where(
                    (s) =>
                        s.paths.isEmpty ||
                        (superAdmin
                            ? s.paths.contains('superadmin')
                            : s.paths.any(paths.contains)),
                  )
                  .toList();
              final results = scope
                  .where(
                    (s) => '${s.title} ${s.category} ${s.body}'
                        .toLowerCase()
                        .contains(query.toLowerCase().trim()),
                  )
                  .toList();
              final current = selected != null && scope.contains(selected)
                  ? selected
                  : (scope.isEmpty ? null : scope.first);
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 380,
                          child: TextField(
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              labelText: 'Search the manual',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (value) => setState(() => query = value),
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  ManualPreviewScreen(sections: scope),
                            ),
                          ),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: const Text('View PDF / Print'),
                        ),
                      ],
                    ),
                  ),
                  if (sidebar != null &&
                      (sidebar.isLoading || sidebar.error != null))
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        sidebar.isLoading ? 'Loading your available topics...' : 'Your menu could not be loaded. Common topics are shown; refresh the sidebar and try again.',
                      ),
                    ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final list = _topicList(results, current);
                        if (constraints.maxWidth < 700) {
                          return ListView(
                            children: [
                              ExpansionTile(
                                title: const Text('Manual topics'),
                                initiallyExpanded: true,
                                children: [SizedBox(height: 250, child: list)],
                              ),
                              if (current != null) _content(current),
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(width: 290, child: list),
                            const VerticalDivider(width: 1),
                            Expanded(
                              child: current == null
                                  ? const Center(
                                      child: Text('No topics available.'),
                                    )
                                  : SingleChildScrollView(
                                      child: _content(current),
                                    ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
    );
  }

  Widget _topicList(List<ManualSection> sections, ManualSection? current) {
    if (sections.isEmpty)
      return const Center(child: Text('No matching topics.'));
    return ListView.builder(
      itemCount: sections.length,
      itemBuilder: (context, index) {
        final section = sections[index];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (index == 0 || sections[index - 1].category != section.category)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Text(
                  section.category,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ListTile(
              title: Text(section.title),
              selected: section == current,
              onTap: () => setState(() => selected = section),
            ),
          ],
        );
      },
    );
  }

  Widget _content(ManualSection section) => Padding(
    padding: const EdgeInsets.all(24),
    child: SelectableText(
      '${section.title}\n\n${section.body}',
      style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.6),
    ),
  );
}

class ManualPreviewScreen extends StatelessWidget {
  const ManualPreviewScreen({super.key, required this.sections});
  final List<ManualSection> sections;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('User Manual PDF')),
    body: PdfPreview(
      build: (_) => buildManualPdf(sections),
      pdfFileName: 'STS_POS_User_Manual.pdf',
    ),
  );
}

Future<Uint8List> buildManualPdf(List<ManualSection> sections) async {
  final doc = pw.Document(title: 'STS POS User Manual');
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      build: (_) => pw.Center(
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          children: [
            pw.Text(
              'STS POS',
              style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 20),
            pw.Text(
              'User Manual',
              style: pw.TextStyle(fontSize: 32, fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 16),
            pw.Text('Your available topics'),
          ],
        ),
      ),
    ),
  );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      maxPages: 200,
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'STS POS User Manual  |  ${context.pageNumber}',
          style: const pw.TextStyle(fontSize: 9),
        ),
      ),
      build: (_) => [
        pw.Text(
          'Contents',
          style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 16),
        for (final section in sections)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 5),
            child: pw.Text('${section.category} - ${section.title}'),
          ),
        pw.NewPage(),
        for (final section in sections) ...[
          pw.Text(
            section.category.toUpperCase(),
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 5),
          pw.Text(
            section.title,
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 10),
          for (final paragraph in section.body.split('\n\n'))
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 10),
              child: pw.Text(
                paragraph,
                style: const pw.TextStyle(fontSize: 11, lineSpacing: 3),
              ),
            ),
          pw.SizedBox(height: 16),
        ],
      ],
    ),
  );
  return doc.save();
}
