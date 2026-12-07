import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:tailoring_system/core/document_printing.dart';
import 'package:tailoring_system/core/tailoring_order_documents_printing.dart';
import 'package:tailoring_system/models/order_models.dart';

const _margin = 8 * PdfPageFormat.mm;
const _pageWidth = 148 * PdfPageFormat.mm;
const _pageHeight = 210 * PdfPageFormat.mm;
const _customerName = 'عبد الرحمن محمد أحمد صالح';
const _fabricType = 'قماش قطني مخلوط مع نسيج خفيف';
const _fabricColor = 'أبيض';
const _pieceType = 'ثوب رجالي';
const _orderStatus = 'حالة الطلب: تم التسليم';
const _headerName = 'مؤسسة لومار';
const _title = 'الفاتورة النهائية لطلب تفصيل';
const _columnLabels = [
  'القطعة',
  'العدد',
  'الكتالوج',
  'كود القماش',
  'نوع القماش',
  'لون القماش',
];
const _summaryLabels = ['القيمة الإجمالية', 'الخصم', 'المدفوع', 'المتبقي'];
const _summaryValues = ['18,450.75', '325.50', '12,000.00', '6,125.25'];
const _invoiceTermsTitle = 'شروط الفاتورة';
const _invoiceTermsText =
    'نص شرط الفاتورة الأول القابل للتعديل من إعدادات الطباعة.\nنص شرط الفاتورة الثاني القابل للتعديل.';
const _receiptTermsText =
    'نص شرط إيصال التفصيل القابل للتعديل من إعدادات الطباعة.\nنص إضافي للاختبار.';
const _terms = [
  _invoiceTermsTitle,
  'نص شرط الفاتورة الأول القابل للتعديل من إعدادات الطباعة.',
  'نص شرط الفاتورة الثاني القابل للتعديل.',
];

void main() {
  test('tailoring print terms cache updates without network reload', () async {
    const baseUrl = 'http://print-settings-cache-test.invalid';
    await DocumentPrintSupport.updateHeaderSettingsCache(baseUrl, {
      'MeasurementCardHeaderUseImage': 'false',
      'MeasurementCardHeaderName': 'مؤسسة لومار',
      'MeasurementCardLocation': '',
      'MeasurementCardPhone1': '',
      'MeasurementCardPhone2': '',
      DocumentPrintHeader.receiptTermsSettingKey:
          'إيصال معدل بعد الحفظ',
      DocumentPrintHeader.invoiceTermsSettingKey:
          'فاتورة معدلة بعد الحفظ',
    });

    final header = await DocumentPrintSupport.loadHeaderSettings(baseUrl);
    expect(header.receiptTerms, 'إيصال معدل بعد الحفظ');
    expect(header.invoiceTerms, 'فاتورة معدلة بعد الحفظ');
  });

  test('tailoring hardcoded operational terms are removed', () async {
    final source = await File(
      'lib/core/tailoring_order_documents_printing.dart',
    ).readAsString();
    expect(source, isNot(contains('يرجى التأكد من اختيار القماش')));
    expect(source, isNot(contains('المبالغ المثبتة في الإيصال')));
    expect(source, isNot(contains('المبالغ المثبتة في الفاتورة النهائية')));
  });

  test('tailoring receipt and invoice use the approved printable width', () {
    const pageFormat = DocumentPrintSupport.tailoringDocumentPortrait;
    final printableWidth = DocumentPrintSupport.printableWidthFor(pageFormat);
    final headerWidth = DocumentPrintSupport.headerImageWidthFor(pageFormat);

    expect(pageFormat.width, closeTo(148 * PdfPageFormat.mm, 0.1));
    expect(pageFormat.height, closeTo(210 * PdfPageFormat.mm, 0.1));
    expect(printableWidth,
        closeTo(pageFormat.width - 2 * 8 * PdfPageFormat.mm, 0.1));
    expect(headerWidth, closeTo(printableWidth, 0.1));
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  late PdfTtfFont metricsFont;
  late Map<String, List<String>> shaped;

  setUpAll(() async {
    metricsFont = PdfTtfFont(
      PdfDocument(),
      await rootBundle.load('assets/fonts/Tahoma.ttf'),
    );
    const phrases = [
      _headerName,
      _title,
      _customerName,
      _orderStatus,
      _pieceType,
      _fabricType,
      _fabricColor,
      ..._columnLabels,
      ..._summaryLabels,
      ..._terms,
    ];
    final reference = pw.Document();
    final font = await DocumentPrintSupport.loadArabicFont();
    for (final phrase in phrases) {
      reference.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4.landscape,
        textDirection: pw.TextDirection.rtl,
        build: (_) => pw.Text(phrase, style: pw.TextStyle(font: font)),
      ));
    }
    shaped = Map.fromIterables(
      phrases,
      _printedPages(await reference.save(), metricsFont)
          .map((page) => page.map((word) => word.text).toList()),
    );
  });

  test('short A5 invoice keeps both columns, table, amounts and terms',
      () async {
    final bytes = await _renderInvoice(3);
    _expectA5Pages(latin1.decode(bytes), 1);
    final page = _printedPages(bytes, metricsFont).single;
    _expectInsideMargins(page);
    final split = _pageWidth / 2;
    final firstRow = _word(page, 'FAB-1000');
    final details =
        page.where((word) => word.size >= 10 && word.y > firstRow.y);
    final rightColumn = details.where((word) => word.x > split);
    final leftColumn = details.where((word) => word.bounds.right < split);
    expect(_word(page, 'ORD-730').x, lessThan(split));
    expect(_word(page, '2026/11/28').x, lessThan(split));
    expect(_word(page, '2026/12/01').x, lessThan(split));
    expect(_word(page, '6').x, lessThan(split));
    expect(_word(page, 'CUS-7007').x, greaterThan(split));
    expect(_word(page, '700123456').x, greaterThan(split));
    expect(
      _word(page, '2026/12/02').x,
      greaterThan(split),
    );
    expect(
        _word(page, 'CUS-7007').y,
        inInclusiveRange(
          _word(page, '6').y,
          _word(page, 'ORD-730').y,
        ));
    expect(
        page.map((word) => word.text),
        containsAll([
          ...shaped[_headerName]!,
          ...shaped[_title]!,
        ]));

    final tableHeading = page.where((word) =>
        word.size == 8 &&
        word.y > firstRow.y &&
        word.y < _word(page, 'ORD-730').y);
    expect(
        tableHeading.map((word) => word.text),
        unorderedEquals([
          for (final label in _columnLabels) ...shaped[label]!,
        ]));
    final secondRow = _word(page, 'FAB-1001');
    final color =
        page.firstWhere((word) => word.text == shaped[_fabricColor]!.single);
    final firstRowWords = page.where((word) =>
        word.size == 8 && word.y <= firstRow.y + 1 && word.y > secondRow.y + 1);
    expect(
        firstRowWords.map((word) => word.text),
        unorderedEquals([
          ...shaped[_pieceType]!,
          '1',
          'CAT-1000',
          'FAB-1000',
          ...shaped[_fabricType]!,
          ...shaped[_fabricColor]!,
        ]));
    final fabricWords = firstRowWords
        .where((word) => word.x > firstRow.bounds.right && word.x < color.x);
    expect(fabricWords.any((word) => word.y < firstRow.y - 2), isTrue,
        reason: 'The longer fabric description wraps without losing words.');

    final amounts = _summaryValues.map((value) => _word(page, value)).toList();
    final summaryWidth = (_pageWidth - 2 * _margin) / 4;
    for (var index = 0; index < amounts.length; index++) {
      final amount = amounts[index];
      final left = _margin + (3 - index) * summaryWidth;
      final right = left + summaryWidth;
      expect(amount.y, closeTo(amounts.first.y, 0.1));
      expect(
          (amount.x + amount.bounds.right) / 2, closeTo((left + right) / 2, 1));
      final labels = page.where((word) =>
          word.x >= left &&
          word.bounds.right <= right &&
          word.y > amount.y &&
          word.y < amount.y + 18);
      expect(labels.map((word) => word.text),
          unorderedEquals(shaped[_summaryLabels[index]]!));
    }
    expect(
        page.map((word) => word.text),
        containsAll([for (final term in _terms) ...shaped[term]!]),
        reason: 'Settings-based terms must render in the invoice PDF.');
    await _writeProof('final-invoice-a5-short.pdf', bytes);
  });

  test('empty receipt terms do not render a terms box', () async {
    final bytes = await _renderInvoice(
      3,
      finalInvoice: false,
      receiptTerms: '',
    );
    _expectA5Pages(latin1.decode(bytes), 1);
    final page = _printedPages(bytes, metricsFont).single;
    expect(page.map((word) => word.text).join(' '),
        isNot(contains('شروط إيصال طلب التفصيل')));
  });

  test('empty invoice terms do not render a terms box', () async {
    final bytes = await _renderInvoice(3, invoiceTerms: '');
    _expectA5Pages(latin1.decode(bytes), 1);
    final page = _printedPages(bytes, metricsFont).single;
    expect(page.map((word) => word.text).join(' '),
        isNot(contains(_invoiceTermsTitle)));
  });

  test('long A5 invoice prints all 40 rows once across two pages', () async {
    final bytes = await _renderInvoice(40);
    _expectA5Pages(latin1.decode(bytes), 2);
    final pages = _printedPages(bytes, metricsFont);
    final codes = <String>[];
    for (final page in pages) {
      _expectInsideMargins(page);
      final fabricCodes =
          page.where((word) => word.text.startsWith('FAB-')).toList();
      expect(fabricCodes, isNotEmpty);
      expect(
          page
              .where((word) => word.y > fabricCodes.first.y)
              .map((word) => word.text),
          containsAll([for (final label in _columnLabels) ...shaped[label]!]));
      for (final fabric in fabricCodes) {
        codes.add(fabric.text);
        final suffix = fabric.text.substring(4);
        final catalog = _word(page, 'CAT-$suffix');
        expect(catalog.y, closeTo(fabric.y, 1));
        final quantity = '${int.parse(suffix) - 999}';
        expect(
            page.where((word) =>
                word.text == quantity &&
                word.x < catalog.x &&
                (word.y - fabric.y).abs() < 1),
            hasLength(1));
      }
    }
    expect(codes,
        orderedEquals(List.generate(40, (index) => 'FAB-${1000 + index}')));
    final tail = pages.last.map((word) => word.text);
    expect(
        tail,
        containsAll(
            [..._summaryValues, for (final term in _terms) ...shaped[term]!]));
    await _writeProof('final-invoice-a5-long.pdf', bytes);
  });

  test('initial receipt retains its order date and uses one financial row',
      () async {
    final bytes = await _renderInvoice(3, finalInvoice: false);
    _expectA5Pages(latin1.decode(bytes), 1);
    final page = _printedPages(bytes, metricsFont).single;
    expect(page.map((word) => word.text), contains('2026/11/27'));
    expect(page.map((word) => word.text), isNot(contains('2026/12/02')));
    final split = _pageWidth / 2;
    expect(_word(page, 'CUS-7007').x, greaterThan(split));
    expect(_word(page, '2026/11/27').x, lessThan(split));
    expect(_word(page, '2026/12/01').x, lessThan(split));
    final baselines =
        _summaryValues.map((value) => _word(page, value).y).toList();
    for (var baseline in baselines) {
      expect(baseline, closeTo(baselines.first, 0.1));
    }
  });
}

Future<List<int>> _renderInvoice(
  int itemCount, {
  bool finalInvoice = true,
  String? invoiceTerms,
  String? receiptTerms,
}) async {
  final order = OrderDetails.fromJson({
    'orderId': 1,
    'orderNumber': 'ORD-730',
    'customerId': 7,
    'orderDate': '2026-11-27',
    'createdDate': '2026-11-28',
    'deliveryDate': '2026-12-01',
    'revenueRecognizedAt': '2026-12-02',
    'totalAmount': 18450.75,
    'discountAmount': 325.50,
    'paidAmount': 12000.00,
    'remainingAmount': 6125.25,
    'urgencyStatus': 'Normal',
    'orderStatus': 'Delivered',
    'saleCategory': 'Tailoring',
    'revenueRecognized': true,
  });
  final items = List.generate(
    itemCount,
    (index) => OrderItem.fromJson({
      'orderItemId': index + 1,
      'orderId': order.id,
      'pieceType': _pieceType,
      'quantity': index + 1,
      'fabricCode': 'FAB-${1000 + index}',
      'fabricType': index % 8 == 0 ? _fabricType : 'قطن سادة',
      'fabricColor': _fabricColor,
      'measurementSnapshot': '{"catalogNumber":"CAT-${1000 + index}"}',
      'createdDate': '2026-11-28',
    }),
  );
  return TailoringOrderDocumentsPrinting.renderPdf(
    TailoringOrderPrintData(
      order: order,
      customer: const OrderCustomer(
        id: 7,
        name: _customerName,
        code: 'CUS-7007',
        phoneNumber: '700123456',
      ),
      items: items,
    ),
    finalInvoice: finalInvoice,
    font: await DocumentPrintSupport.loadArabicFont(),
    header: DocumentPrintHeader(
      useImage: false,
      imageValue: '',
      name: _headerName,
      location: 'العنوان التجاري',
      phone1: '700000000',
      phone2: '',
      invoiceTerms: invoiceTerms ?? _invoiceTermsText,
      receiptTerms: receiptTerms ?? _receiptTermsText,
    ),
  );
}

Future<void> _writeProof(String filename, List<int> bytes) async {
  final path = Platform.environment['LUMAR_FINAL_INVOICE_PROOF_DIR'];
  if (path == null || path.isEmpty) return;
  final directory = await Directory(path).create(recursive: true);
  final file = File('${directory.path}${Platform.pathSeparator}$filename');
  await file.create(exclusive: true);
  await file.writeAsBytes(bytes);
}

void _expectA5Pages(String pdf, int pageCount) {
  final boxes = RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]')
      .allMatches(pdf)
      .toList();
  expect(boxes, hasLength(pageCount));
  for (final box in boxes) {
    expect(double.parse(box[1]!), closeTo(_pageWidth, 0.1));
    expect(double.parse(box[2]!), closeTo(_pageHeight, 0.1));
  }
}

typedef _PrintedWord = ({
  String text,
  double size,
  double x,
  double y,
  PdfRect bounds
});

_PrintedWord _word(Iterable<_PrintedWord> page, String text) {
  final matches = page.where((word) => word.text == text).toList();
  expect(matches, hasLength(1), reason: 'Expected one printed $text');
  return matches.single;
}

void _expectInsideMargins(List<_PrintedWord> page) {
  for (final word in page) {
    expect(word.bounds.left, greaterThanOrEqualTo(_margin - 0.75),
        reason: word.text);
    expect(word.bounds.right, lessThanOrEqualTo(_pageWidth - _margin + 0.75),
        reason: word.text);
    expect(word.bounds.bottom, greaterThanOrEqualTo(_margin - 0.75),
        reason: word.text);
    expect(word.bounds.top, lessThanOrEqualTo(_pageHeight - _margin + 0.75),
        reason: word.text);
  }
}

List<List<_PrintedWord>> _printedPages(List<int> bytes, PdfTtfFont font) {
  final pdf = latin1.decode(bytes);
  String stream(String id) {
    final object = RegExp(
      r'(?:^|\n)' '$id' r'\s+0\s+obj\s*<<([^>]+)>>\s*stream\r?\n',
    ).firstMatch(pdf)!;
    final dictionary = object[1]!;
    final length =
        int.parse(RegExp(r'/Length\s+(\d+)').firstMatch(dictionary)![1]!);
    final content = bytes.sublist(object.end, object.end + length);
    return latin1.decode(
        dictionary.contains('/FlateDecode') ? zlib.decode(content) : content);
  }

  final cmap = RegExp(r'/ToUnicode\s+(\d+)\s+0\s+R').allMatches(pdf).single;
  final codes = {
    for (final pair in RegExp(r'^<([0-9a-f]{4})>\s+<([0-9a-f]+)>$',
            caseSensitive: false, multiLine: true)
        .allMatches(stream(cmap[1]!)))
      int.parse(pair[1]!, radix: 16): int.parse(pair[2]!, radix: 16),
  };
  const number = r'-?(?:\d+(?:\.\d+)?|\.\d+)';
  final operators = RegExp(
    r'(?:^|\s)(q|Q|BT\s+.*?\sET|'
    '(?:$number\\s+){6}cm)'
    r'(?=\s|$)',
    dotAll: true,
  );
  final fontSize = RegExp('/[^\\s]+\\s+($number)\\s+Tf');
  final textRun = RegExp('($number)\\s+($number)'
      r'\s+Td\s+\[<([0-9a-fA-F]+)>\]\s*TJ');
  return RegExp(r'/Contents\s+(\d+)\s+0\s+R').allMatches(pdf).map((page) {
    var origin = const PdfPoint(0, 0);
    final stack = <PdfPoint>[];
    final words = <_PrintedWord>[];
    for (final operator in operators.allMatches(stream(page[1]!))) {
      final command = operator[1]!;
      if (command == 'q') {
        stack.add(origin);
      } else if (command == 'Q') {
        origin = stack.removeLast();
      } else if (command.endsWith('cm')) {
        final matrix =
            command.split(RegExp(r'\s+')).take(6).map(double.parse).toList();
        expect(matrix.take(4), orderedEquals([1, 0, 0, 1]));
        origin = PdfPoint(origin.x + matrix[4], origin.y + matrix[5]);
      } else {
        final run = textRun.firstMatch(command)!;
        final size = double.parse(fontSize.firstMatch(command)![1]!);
        final x = origin.x + double.parse(run[1]!);
        final y = origin.y + double.parse(run[2]!);
        final text = String.fromCharCodes(RegExp(r'.{4}')
            .allMatches(run[3]!)
            .map((match) => codes[int.parse(match[0]!, radix: 16)]!));
        final glyphs = (font.stringMetrics(text) * size).toPdfRect();
        words.add((
          text: text,
          size: size,
          x: x,
          y: y,
          bounds: PdfRect.fromLBRT(
            x + glyphs.left,
            y + glyphs.bottom,
            x + glyphs.right,
            y + glyphs.top,
          )
        ));
      }
    }
    expect(stack, isEmpty);
    expect(words, isNotEmpty);
    return words;
  }).toList();
}
