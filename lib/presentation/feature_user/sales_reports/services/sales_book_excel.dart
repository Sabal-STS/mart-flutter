import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../../data/models/models_user/sales_book_model.dart';

/// A workbook of the same bill-level data displayed in the sales book.
Uint8List buildSalesBookExcel(SalesBookModel book) {
  final archive = Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  String escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;')
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
  String row(List<Object> values) =>
      '<row>${values.map((value) => value is num ? '<c t="n"><v>$value</v></c>' : '<c t="inlineStr"><is><t xml:space="preserve">${escape(value.toString())}</t></is></c>').join()}</row>';
  final sheet = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>',
  );
  sheet.write(
    row(['Firm', book.firmName, 'PAN', book.pan, 'Period', book.duration]),
  );
  sheet.write(
    row([
      'Date',
      'Bill no.',
      'Buyer',
      'Buyer PAN',
      'Total sales',
      'Non-taxable',
      'Export',
      'Discount',
      'Taxable',
      'Tax',
    ]),
  );
  for (final item in book.rows) {
    sheet.write(
      row([
        item.date,
        item.billNumber,
        item.buyerName,
        item.buyerPan,
        item.totalSales,
        item.nonTaxableSales,
        item.exportSales,
        item.discount,
        item.taxableAmount,
        item.tax,
      ]),
    );
  }
  final total = book.total;
  sheet.write(
    row([
      '',
      'TOTAL',
      '',
      '',
      total.totalSales,
      total.nonTaxableSales,
      total.exportSales,
      total.discount,
      total.taxableAmount,
      total.tax,
    ]),
  );
  sheet.write('</sheetData></worksheet>');
  add(
    '[Content_Types].xml',
    '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>',
  );
  add(
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
  );
  add(
    'xl/workbook.xml',
    '<?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="Sales book" sheetId="1" r:id="rId1"/></sheets></workbook>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
  );
  add('xl/worksheets/sheet1.xml', sheet.toString());
  return Uint8List.fromList(ZipEncoder().encode(archive));
}
