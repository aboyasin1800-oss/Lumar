import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:tailoring_system/core/document_printing.dart';
import 'package:tailoring_system/core/measurement_snapshot.dart';
import 'package:tailoring_system/screens/printing_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    DocumentPrintSupport.resetMeasurementCardSettingsForTest();
  });

  test('measurement request display keeps only request 1', () {
    final lines = buildMeasurementRequestLines(
      request1: 'تخصيص الجيب',
      request2: '',
      specialRequest: 'لا يوجد',
    );

    expect(lines.map((line) => line.number).toList(), [1]);
    expect(lines.map((line) => line.text).toList(), ['تخصيص الجيب']);
  });

  test('measurement request display keeps request 1 and 2', () {
    final lines = buildMeasurementRequestLines(
      request1: 'تخصيص الجيب',
      request2: 'توسيع اليد',
      specialRequest: '',
    );

    expect(lines.map((line) => line.number).toList(), [1, 2]);
  });

  test('measurement request display keeps all three requests', () {
    final lines = buildMeasurementRequestLines(
      request1: 'طلب أول',
      request2: 'طلب ثاني',
      specialRequest: 'طلب خاص',
    );

    expect(lines.map((line) => line.number).toList(), [1, 2, 3]);
  });

  test('measurement request display hides missing request placeholders', () {
    final lines = buildMeasurementRequestLines(
      request1: 'لا يوجد',
      request2: '  ',
      specialRequest: '-',
    );

    expect(lines, isEmpty);
  });

  test('measurement request display keeps request 3 identity', () {
    final lines = buildMeasurementRequestLines(
      request1: '',
      request2: '',
      specialRequest: 'الطلب الخاص فقط',
    );

    expect(lines.map((line) => line.number).toList(), [3]);
    expect(lines.single.text, 'الطلب الخاص فقط');
  });

  test('extractRealPieceMeasurements keeps only actual measurement fields', () {
    final snapshot = {
      'الطول': '26',
      'الكتف': '17',
      'request1': 'تخصيص 1',
      'specialRequest': 'طلب خاص',
      'notes1': 'ملاحظة 1',
      'fabricCode': 'FAB-01',
      'fabricType': 'قماش',
      'fabricColor': 'أبيض',
      'consumption': '7.5',
      'catalogNumber': 'CAT-100',
      'fullCost': '150.0',
      'source': 'sales',
    };

    expect(extractRealPieceMeasurements(snapshot), {
      'الطول': '26',
      'الكتف': '17',
    });
  });

  test(
      'parseMeasurementSnapshot and cleanup match the production details source',
      () {
    const source =
        '{"الطول":"26","الكتف":"17","request1":"تخصيص","fabricCode":"FAB-01","catalogNumber":"CAT-100","specialRequest":"طلب خاص"}';

    final parsed = parseMeasurementSnapshot(source);
    final cleaned = extractRealPieceMeasurements(parsed);

    expect(parsed['الطول'], '26');
    expect(cleaned, {
      'الطول': '26',
      'الكتف': '17',
    });
  });

  test('JSON string snapshot keeps only real measurement keys', () {
    const source =
        '{"الطول":"26","الكتف":"17","request1":"تخصيص","specialRequest":"طلب خاص","fabricCode":"FAB-01"}';

    final parsed = parseMeasurementSnapshot(source);

    expect(parsed['الطول'], '26');
    expect(extractRealPieceMeasurements(parsed), {
      'الطول': '26',
      'الكتف': '17',
    });
  });

  test('direct map snapshot keeps only real measurement keys', () {
    final source = {
      'الطول': '26',
      'الكتف': '17',
      'request1': 'تخصيص',
      'specialRequest': 'طلب خاص',
      'fabricCode': 'FAB-01',
    };

    expect(extractRealPieceMeasurements(source), {
      'الطول': '26',
      'الكتف': '17',
    });
  });

  test('nested measurementSnapshot key unwraps the contained map', () {
    final source = {
      'measurementSnapshot': {
        'الطول': '26',
        'الكتف': '17',
        'request1': 'تخصيص',
        'fabricCode': 'FAB-01',
      },
    };

    final parsed = parseMeasurementSnapshot(source);

    expect(parsed['الطول'], '26');
    expect(extractRealPieceMeasurements(parsed), {
      'الطول': '26',
      'الكتف': '17',
    });
  });

  test('MeasurementSnapshot key with nested JSON string is also supported', () {
    final source = {
      'MeasurementSnapshot':
          '{"الطول":"26","الكتف":"17","request1":"تخصيص","fabricCode":"FAB-01"}',
      'specialRequest': 'طلب خاص',
    };

    final parsed = parseMeasurementSnapshot(source);

    expect(parsed['الطول'], '26');
    expect(extractRealPieceMeasurements(parsed), {
      'الطول': '26',
      'الكتف': '17',
    });
  });

  test('snapshot with descriptive fields still keeps only real measurements',
      () {
    final source = {
      'MeasurementSnapshot': {
        'الطول': '26',
        'الكتف': '17',
        'اليد': '18',
        'وسع الصدر': '100',
        'وسع البطن': '96',
        'فتحة اليد': '22',
        'وسع المرفق': '30',
        'request1': 'تخصيص',
        'notes1': 'ملاحظة',
        'fabricCode': 'FAB-01',
        'consumption': '7.5',
      },
      'fabricType': 'قماش',
      'catalogNumber': 'CAT-100',
    };

    final parsed = parseMeasurementSnapshot(source);
    final cleaned = extractRealPieceMeasurements(parsed);

    expect(cleaned, {
      'الطول': '26',
      'الكتف': '17',
      'اليد': '18',
      'وسع الصدر': '100',
      'وسع البطن': '96',
      'فتحة اليد': '22',
      'وسع المرفق': '30',
    });
  });

  test('measurement grid batches into rows of six and preserves order', () {
    final cases = <int, List<String>>{
      5: ['الطول', 'الكتف', 'اليد', 'وسع الصدر', 'وسع البطن'],
      6: ['الطول', 'الكتف', 'اليد', 'وسع الصدر', 'وسع البطن', 'فتحة اليد'],
      7: [
        'الطول',
        'الكتف',
        'اليد',
        'وسع الصدر',
        'وسع البطن',
        'فتحة اليد',
        'وسع المرفق'
      ],
      10: [
        'الطول',
        'الكتف',
        'اليد',
        'وسع الصدر',
        'وسع البطن',
        'فتحة اليد',
        'وسع المرفق',
        'عرض الكتف',
        'طول الجيب',
        'عرض الخاصرة',
      ],
      12: [
        'الطول',
        'الكتف',
        'اليد',
        'وسع الصدر',
        'وسع البطن',
        'فتحة اليد',
        'وسع المرفق',
        'عرض الكتف',
        'طول الجيب',
        'عرض الخاصرة',
        'محيط الرقبة',
        'محيط المعصم',
      ],
      13: [
        'الطول',
        'الكتف',
        'اليد',
        'وسع الصدر',
        'وسع البطن',
        'فتحة اليد',
        'وسع المرفق',
        'عرض الكتف',
        'طول الجيب',
        'عرض الخاصرة',
        'محيط الرقبة',
        'محيط المعصم',
        'العرض الكلي',
      ],
    };

    final expectedRows = {
      5: [5],
      6: [6],
      7: [6, 1],
      10: [6, 4],
      12: [6, 6],
      13: [6, 6, 1],
    };

    for (final entry in cases.entries) {
      final size = entry.key;
      final measurements = <String, dynamic>{
        for (var i = 0; i < size; i++) entry.value[i]: i + 1,
      };
      final rows = DocumentPrintSupport.buildMeasurementGridRows(measurements);
      expect(rows.length, expectedRows[size]!.length);
      expect(rows.map((row) => row.length).toList(), expectedRows[size]!);
      expect(rows.every((row) => row.length <= 6), isTrue);
      expect(
        rows.expand((row) => row).map((entry) => entry.key).toList(),
        entry.value,
      );
      expect(
        rows.expand((row) => row).map((entry) => entry.key).toList().length,
        size,
      );
    }
  });

  test('measurement card keeps the approved 3x6 inch portrait sizing', () {
    final pageFormat = DocumentPrintSupport.measurementCardPortrait;
    expect(pageFormat.width, closeTo(3 * 72, 0.1));
    expect(pageFormat.height, closeTo(6 * 72, 0.1));
    expect(pageFormat.width, lessThan(pageFormat.height));

    final printableWidth = DocumentPrintSupport.printableWidthFor(pageFormat);
    final headerWidth = DocumentPrintSupport.headerImageWidthFor(pageFormat);
    expect(printableWidth,
        closeTo(pageFormat.width - 2 * 4 * PdfPageFormat.mm, 0.1));
    expect(headerWidth, closeTo(printableWidth, 0.1));
  });

  test('measurement card settings keep the legacy defaults', () {
    const settings = MeasurementCardSettings.defaults;

    expect(settings.widthInches, 3);
    expect(settings.heightInches, 6);
    expect(settings.fontScale, 1);
    expect(settings.fontWeight, MeasurementCardFontWeight.regular);
    expect(settings.validationError, isNull);

    final pageFormat = settings.toPageFormat();
    expect(pageFormat.width, closeTo(3 * 72, 0.1));
    expect(pageFormat.height, closeTo(6 * 72, 0.1));
  });

  test('measurement card settings reject invalid dimensions and font scales',
      () {
    expect(
      const MeasurementCardSettings(widthInches: 1).validationError,
      isNotNull,
    );
    expect(
      const MeasurementCardSettings(heightInches: 13).validationError,
      isNotNull,
    );
    expect(
      const MeasurementCardSettings(fontScale: 1.5).validationError,
      isNotNull,
    );
    expect(
      MeasurementCardSettings.tryParseJson(jsonEncode({
        'widthInches': 3,
        'heightInches': 6,
        'fontScale': 1,
        'fontWeight': 'unsupported',
      })),
      isNull,
    );
  });

  test('font scale preserves text hierarchy without changing page borders', () {
    const settings = MeasurementCardSettings(fontScale: 1.2);
    final layout = DocumentPrintSupport.layout.scaledFontSizes(
      settings.fontScale,
    );

    expect(layout.headerTitleSize, closeTo(13 * 1.2, 0.001));
    expect(layout.measurementLabelSize, closeTo(6.5 * 1.2, 0.001));
    expect(layout.measurementValueSize, closeTo(11.5 * 1.2, 0.001));
    expect(
        layout.outerBorderWidth, DocumentPrintSupport.layout.outerBorderWidth);
    expect(layout.qrSize, DocumentPrintSupport.layout.qrSize);
    expect(layout.barcodeWidth, DocumentPrintSupport.layout.barcodeWidth);

    expect(
      settings.shouldTextBeBold(currentlyBold: true),
      isTrue,
    );
    expect(
      settings.shouldTextBeBold(
        currentlyBold: false,
        mediumElevates: true,
        boldElevates: true,
      ),
      isFalse,
    );

    const bold = MeasurementCardSettings(
      fontWeight: MeasurementCardFontWeight.bold,
    );
    expect(
      bold.shouldTextBeBold(
        currentlyBold: false,
        mediumElevates: false,
        boldElevates: true,
      ),
      isTrue,
    );
  });

  test('measurement card settings save, survive reset, and reload', () async {
    const custom = MeasurementCardSettings(
      widthInches: 4,
      heightInches: 8,
      fontScale: 1.1,
      fontWeight: MeasurementCardFontWeight.medium,
    );

    final initial = await DocumentPrintSupport.loadMeasurementCardSettings();
    expect(initial.widthInches, 3);
    expect(initial.heightInches, 6);

    await DocumentPrintSupport.saveMeasurementCardSettings(custom);
    DocumentPrintSupport.resetMeasurementCardSettingsForTest();

    final reloaded = await DocumentPrintSupport.loadMeasurementCardSettings();
    expect(reloaded.widthInches, 4);
    expect(reloaded.heightInches, 8);
    expect(reloaded.fontScale, 1.1);
    expect(reloaded.fontWeight, MeasurementCardFontWeight.medium);
  });

  test('invalid save leaves previously saved measurement settings intact',
      () async {
    const valid = MeasurementCardSettings(
      widthInches: 3.5,
      heightInches: 7,
      fontScale: 1.05,
      fontWeight: MeasurementCardFontWeight.bold,
    );
    await DocumentPrintSupport.saveMeasurementCardSettings(valid);

    await expectLater(
      DocumentPrintSupport.saveMeasurementCardSettings(
        const MeasurementCardSettings(widthInches: 0),
      ),
      throwsA(isA<ArgumentError>()),
    );

    final preserved = await DocumentPrintSupport.loadMeasurementCardSettings();
    expect(preserved.widthInches, 3.5);
    expect(preserved.heightInches, 7);
    expect(preserved.fontScale, 1.05);
    expect(preserved.fontWeight, MeasurementCardFontWeight.bold);
  });

  test('single and bulk cards use the same custom measurement settings',
      () async {
    const header = DocumentPrintHeader(
      useImage: false,
      imageValue: '',
      name: 'معمل ياسين',
      location: 'صنعاء',
      phone1: '010000000',
      phone2: '',
    );
    const cardSettings = MeasurementCardSettings(
      widthInches: 4,
      heightInches: 8,
      fontScale: 1.1,
      fontWeight: MeasurementCardFontWeight.bold,
    );
    final card = {
      'orderNumber': 'ORD-5001',
      'customerName': 'عميل بطاقة القياسات الطويل الاسم',
      'pieceType': 'ثوب رسمي',
      'trackingCode': 'TRK-5001',
      'qrCode': 'https://example.test/TRK-5001',
      'barcode': 'TRK-5001',
      'orderDate': '2026-12-01',
      'deliveryDate': '2026-12-06',
      'measurementSnapshot': {
        'الطول': 54,
        'الكتف': 17,
        'اليد': 24,
        'وسع الصدر': 21,
        'وسع البطن': 22,
      },
    };

    final single = await renderMeasurementCardPdfForTest(
      [card],
      header: header,
      bulk: false,
      cardSettings: cardSettings,
    );
    final bulk = await renderMeasurementCardPdfForTest(
      [card, card],
      header: header,
      bulk: true,
      cardSettings: cardSettings,
    );

    final singlePdf = latin1.decode(single);
    final bulkPdf = latin1.decode(bulk);
    expect(
      RegExp(r'/MediaBox\s*\[\s*0\s+0\s+288\s+576\s*\]').allMatches(singlePdf),
      hasLength(1),
    );
    expect(
      RegExp(r'/MediaBox\s*\[\s*0\s+0\s+288\s+576\s*\]').allMatches(bulkPdf),
      hasLength(2),
    );
  });

  test('measurement card moves QR, removes horizontal barcode, and shows official created date',
      () async {
    const header = DocumentPrintHeader(
      useImage: false,
      imageValue: '',
      name: 'معمل ياسين',
      location: 'صنعاء',
      phone1: '010000000',
      phone2: '',
    );
    final card = <String, dynamic>{
      'orderNumber': 'ORD-6001',
      'orderId': 6001,
      'orderDate': '2026-12-15',
      'createdDate': '2026-12-10T08:30:00',
      'customerName': 'عميل QR والتاريخ',
      'pieceType': 'ثوب رسمي',
      'trackingCode': 'TRK-6001',
      'qrCode': 'TRK-6001',
      'measurementSnapshot': {
        'الطول': 54,
        'الكتف': 17,
      },
    };

    expect(measurementCardOrderCreatedDateText(card), '2026/12/10');
    final withoutCreatedDate = Map<String, dynamic>.from(card)
      ..remove('createdDate');
    expect(measurementCardOrderCreatedDateText(withoutCreatedDate), '-');

    final bytes = await renderMeasurementCardPdfForTest(
      [card],
      header: header,
      bulk: false,
    );
    final pdf = latin1.decode(bytes);
    expect(
      RegExp(r'/MediaBox\s*\[\s*0\s+0\s+216\s+432\s*\]').allMatches(pdf),
      hasLength(1),
    );

    final source = await File('lib/screens/printing_screen.dart').readAsString();
    final pageIndex = source.indexOf('static pw.Page _buildPage');
    final nextClassIndex = source.indexOf('class _TailoringOrdersPrintingTab', pageIndex);
    expect(pageIndex, greaterThanOrEqualTo(0));
    expect(nextClassIndex, greaterThan(pageIndex));
    final pageBlock = source.substring(pageIndex, nextClassIndex);

    expect(
      RegExp(r'pw\.BarcodeWidget\s*\(\s*barcode:\s*pw\.Barcode\.qrCode\(\)').allMatches(pageBlock),
      hasLength(1),
    );
    expect(pageBlock.contains('pw.Barcode.code128()'), isFalse);
    expect(pageBlock.contains('تاريخ إنشاء الطلب:'), isTrue);
    expect(source.contains('await _attachOfficialOrderCreationDate('), isTrue);

    final loadIndex = source.indexOf('Future<_OrderPieceDetail> _loadPieceCard');
    final bulkIndex = source.indexOf('Future<void> _executeBulkPrint');
    final resumeIndex = source.indexOf('Future<void> _resumePendingBulk');
    expect(loadIndex, greaterThanOrEqualTo(0));
    expect(bulkIndex, greaterThan(loadIndex));
    expect(resumeIndex, greaterThan(bulkIndex));
  });

  test('measurement customer names use a centered bounded size for long text',
      () {
    expect(DocumentPrintSupport.measurementCustomerNameSize('عميل قصير'), 12);
    expect(
      DocumentPrintSupport.measurementCustomerNameSize(
        'عبد الرحمن محمد أحمد صالح بن عبدالله المقطري الطويل',
      ),
      lessThan(12),
    );
  });

  test('long customer name uses one centered full-width PDF row', () async {
    const longName = 'عبد الرحمن محمد أحمد صالح بن عبدالله المقطري الطويل';
    const header = DocumentPrintHeader(
      useImage: false,
      imageValue: '',
      name: 'معمل ياسين',
      location: 'صنعاء',
      phone1: '010000000',
      phone2: '',
    );

    final card = {
      'orderNumber': 'ORD-4231',
      'customerName': longName,
      'pieceType': 'ثوب رسمي',
      'trackingCode': 'TRK-4231',
      'qrCode': 'https://example.test/TRK-4231',
      'barcode': 'TRK-4231',
      'orderDate': '2026-12-01',
      'deliveryDate': '2026-12-06',
      'fabricCode': 'FA0001',
      'fabricType': 'قماش قطني',
      'fabricColor': 'أبيض',
      'catalogNumber': 'CAT-77',
      'consumption': 29.5,
      'consumptionUnit': 'بوصة',
      'measurementSnapshot': {'الطول': 54, 'الكتف': 17},
    };

    final bytes = await renderMeasurementCardPdfForTest(
      [card],
      header: header,
      bulk: false,
    );
    final pdf = latin1.decode(bytes);
    expect(
      RegExp(r'/MediaBox\s*\[\s*0\s+0\s+216\s+432\s*\]').allMatches(pdf),
      hasLength(1),
      reason: 'The long name must not create an extra card page.',
    );

    final source =
        await File('lib/screens/printing_screen.dart').readAsString();
    final pageIndex = source.indexOf('static pw.Page _buildPage');
    final nameIndex = source.indexOf('piece.customerName', pageIndex);
    final qrIndex = source.indexOf('barcode: pw.Barcode.qrCode()', nameIndex);
    expect(nameIndex, greaterThanOrEqualTo(0));
    expect(qrIndex, greaterThan(nameIndex));

    final nameRowStart = source.lastIndexOf('pw.Container(', nameIndex);
    final nameBlock = source.substring(nameRowStart, qrIndex);
    expect(nameBlock, contains('width: double.infinity'));
    expect(nameBlock, contains('pw.Alignment.center'));
    expect(nameBlock, contains('pw.FittedBox'));
    expect(nameBlock, contains('pw.BoxFit.scaleDown'));
    expect(nameBlock, contains('textAlign: pw.TextAlign.center'));
    expect(nameBlock, contains('textDirection: pw.TextDirection.rtl'));
    expect(nameBlock, contains('softWrap: false'));
    expect(nameBlock, contains('maxLines: 1'));

    expect(source.substring(qrIndex).contains('width: 60'), isTrue);
    expect(source.substring(qrIndex).contains('height: 60'), isTrue);
  });

  test('single and bulk measurement cards render only official catalog values',
      () async {
    const header = DocumentPrintHeader(
      useImage: false,
      imageValue: '',
      name: 'معمل ياسين',
      location: 'صنعاء - شارع المطار',
      phone1: '010000000',
      phone2: '020000000',
    );
    final noRequests = <String, dynamic>{
      'orderNumber': 'ORD-4231',
      'customerName': 'عميل بطاقة القياسات',
      'pieceType': 'ثوب رسمي',
      'trackingCode': 'TRK-4231',
      'qrCode': 'https://example.test/TRK-4231',
      'barcode': 'TRK-4231',
      'orderDate': '2026-12-01',
      'deliveryDate': '2026-12-06',
      'fabricCode': 'FA0001',
      'fabricType': 'قماش قطني',
      'fabricColor': 'أبيض',
      'catalogNumber': 'CAT-77',
      'consumption': 29.5,
      'consumptionUnit': 'بوصة',
      'measurementSnapshot': {
        'الطول': 54,
        'الكتف': 17,
        'اليد': 24,
        'وسع الصدر': 21,
        'وسع البطن': 22,
        'فتحة اليد': 7,
        'وسع المرفق': 9,
        'عرض الكتف': 18,
        'طول الجيب': 8,
        'عرض الخاصرة': 19,
        'محيط الرقبة': 15,
        'محيط المعصم': 9.5,
        'العرض الكلي': 44,
        'fullCost': 2001.11,
      },
    };
    final full = {
      ...noRequests,
      'request1': 'تطريز الجيب الأمامي مع إضافة زر احتياطي داخل الجيب.',
      'request2': 'توسيع فتحة اليد وتثبيت البطانة بخياطة داخلية غير ظاهرة.',
      'specialRequest':
          'يرجى مطابقة اللون وتسليم القطعة داخل غلاف مرقم مع الطلب.',
    };
    Future<List<String>> pages(
        List<Map<String, dynamic>> cards, bool bulk) async {
      final bytes = await renderMeasurementCardPdfForTest(cards,
          header: header, bulk: bulk, copyNumber: 2);
      final pdf = latin1.decode(bytes);
      expect(RegExp(r'/MediaBox\s*\[\s*0\s+0\s+216\s+432\s*\]').allMatches(pdf),
          hasLength(cards.length));
      return _pageStreams(pdf, bytes);
    }

    final fullPage = (await pages([full], false)).single;
    final plainPage = (await pages([noRequests], false)).single;
    expect(fullPage == plainPage, isFalse,
        reason: 'Requests must change the card.');
    final bulkFullFirst = await pages([full, noRequests], true);
    final bulkPlainFirst = await pages([noRequests, full], true);
    expect(bulkFullFirst, hasLength(2));
    expect(bulkPlainFirst, hasLength(2));
    expect(bulkFullFirst.first == fullPage, isTrue,
        reason: 'Full card differs.');
    expect(bulkPlainFirst.first == plainPage, isTrue,
        reason: 'No-request card differs.');

    const rawBarcode = '{"snapshot":"NOT-A-CATALOG"}';
    final snapshot = <String, dynamic>{
      ...full['measurementSnapshot'] as Map<String, dynamic>,
      'Barcode': rawBarcode,
    };
    final barcodeOnly = {
      ...full,
      'barcode': rawBarcode,
      'measurementSnapshot': snapshot,
    }..remove('catalogNumber');
    final emptyCatalogPage = (await pages([
      {...barcodeOnly, 'catalogNumber': 'غير محدد'},
    ], false))
        .single;
    final catalogCard = {...barcodeOnly, 'CatalogNumber': 'CAT-0001'};
    final catalogPage = (await pages([catalogCard], false)).single;
    expect(catalogPage, isNot(emptyCatalogPage));
    expect(
        (await pages([
          {...barcodeOnly, 'catalogNumber': 'CAT-0001'},
        ], false))
            .single,
        catalogPage);
    expect(
        (await pages([
          {
            ...barcodeOnly,
            'measurementSnapshot':
                jsonEncode({...snapshot, 'Catalog_Number': 'CAT-0001'}),
          },
        ], false))
            .single,
        catalogPage);

    expect((await pages([barcodeOnly], false)).single, emptyCatalogPage);
    expect((await pages([barcodeOnly, catalogCard], true)).first,
        emptyCatalogPage);
    expect((await pages([catalogCard, barcodeOnly], true)).first, catalogPage);
    expect(
        (await pages([
          {
            ...barcodeOnly,
            'CatalogNumber': {'metadata': rawBarcode},
            'measurementSnapshot': {...snapshot, 'catalogNumber': rawBarcode},
          },
        ], false))
            .single,
        emptyCatalogPage);

    Iterable<String?> rectangles(String page) =>
        RegExp(r'(?:-?[\d.]+\s+){4}re\b')
            .allMatches(page)
            .map((match) => match[0]);

    final changedTrackingPage = (await pages([
      {...catalogCard, 'trackingCode': 'TRK-4232'},
    ], false))
        .single;
    expect(rectangles(changedTrackingPage), isNot(rectangles(catalogPage)),
        reason: 'Tracking code must change the drawn QR code.');
    final changedBarcodePage = (await pages([
      {...catalogCard, 'barcode': 'PRINT-4231'},
    ], false))
        .single;
    expect(rectangles(changedBarcodePage), rectangles(catalogPage),
        reason: 'The card QR code uses trackingCode, not barcode.');
    for (final (field, value) in [
      ('fabricCode', 'FA0002-ALT'),
      ('fabricType', 'قماش كتان'),
      ('fabricColor', 'أحمر غامق'),
      ('consumption', 31.25),
      ('measurementSnapshot', {...snapshot, 'الطول': 59.25}),
    ]) {
      expect(
          (await pages([
            {...catalogCard, field: value},
          ], false))
              .single,
          isNot(catalogPage),
          reason: '$field must still be rendered.');
    }
  });

  test('requests section remains active when request values exist', () {
    final source = {
      'request1': 'تخصيص داخلي',
      'request2': 'خياطة خاصة',
      'specialRequest': 'حزام مزخرف',
      'الطول': '26',
      'الكتف': '17',
      'fullCost': '150.0',
    };

    final cleaned =
        extractRealPieceMeasurements(parseMeasurementSnapshot(source));
    expect(cleaned.containsKey('الطول'), isTrue);
    expect(cleaned.containsKey('الكتف'), isTrue);
    expect(cleaned.containsKey('fullCost'), isFalse);
    expect(cleaned.length, 2);
  });

  test('print metadata accepts PascalCase JSON keys for fabric and requests',
      () {
    final json = {
      'FabricCode': 'FAB-77',
      'FabricType': 'قماش',
      'FabricColor': 'أبيض',
      'CatalogNumber': 'CAT-77',
      'Request1': 'تخصيص داخلي',
      'Request2': 'خياطة خاصة',
      'SpecialRequest': 'حزام مزخرف',
      'MeasurementSnapshot': '{"الطول":"26","الكتف":"17"}',
      'deliveryDate': '2026-02-15T00:00:00Z',
    };

    final detail = _buildDetailFromJsonForTest(json);
    expect(detail.fabricCode, 'FAB-77');
    expect(detail.fabricType, 'قماش');
    expect(detail.request1, 'تخصيص داخلي');
    expect(detail.request2, 'خياطة خاصة');
    expect(detail.specialRequest, 'حزام مزخرف');
    expect(detail.deliveryDate, DateTime.utc(2026, 2, 15));
    expect(detail.measurements, {'الطول': '26', 'الكتف': '17'});
  });
}

List<String> _pageStreams(String pdf, List<int> bytes) {
  return RegExp(r'/Contents\s+(\d+)\s+0\s+R').allMatches(pdf).map((reference) {
    final stream = RegExp(
      r'(?:^|\n)' '${reference[1]}' r'\s+0\s+obj\s*<<([^>]+)>>\s*stream\r?\n',
    ).firstMatch(pdf)!;
    final dictionary = stream[1]!;
    final length =
        int.parse(RegExp(r'/Length\s+(\d+)').firstMatch(dictionary)![1]!);
    final content = bytes.sublist(stream.end, stream.end + length);
    final decoded = latin1.decode(
        dictionary.contains('/FlateDecode') ? zlib.decode(content) : content);
    final fonts = <String, String>{};
    return decoded.replaceAllMapped(RegExp(r'/F\d+(?=\s+\d+(?:\.\d+)?\s+Tf)'),
        (match) => fonts.putIfAbsent(match[0]!, () => '/FONT${fonts.length}'));
  }).toList();
}

_OrderPieceDetailForTest _buildDetailFromJsonForTest(
    Map<String, dynamic> json) {
  final snapshotValue = json['MeasurementSnapshot'];
  final measurementMap = parseMeasurementSnapshot(snapshotValue);

  final fabricCode = DocumentPrintSupport.firstAvailableString([
    json['fabricCode'],
    json['FabricCode'],
    measurementMap['fabricCode'],
    measurementMap['FabricCode'],
  ]);
  final fabricType = DocumentPrintSupport.firstAvailableString([
    json['fabricType'],
    json['FabricType'],
    measurementMap['fabricType'],
    measurementMap['FabricType'],
  ]);
  final request1 = DocumentPrintSupport.firstAvailableString([
    json['request1'],
    json['Request1'],
    measurementMap['request1'],
    measurementMap['Request1'],
  ]);
  final request2 = DocumentPrintSupport.firstAvailableString([
    json['request2'],
    json['Request2'],
    measurementMap['request2'],
    measurementMap['Request2'],
  ]);
  final specialRequest = DocumentPrintSupport.firstAvailableString([
    json['specialRequest'],
    json['SpecialRequest'],
    measurementMap['specialRequest'],
    measurementMap['SpecialRequest'],
  ]);

  final deliveryDate =
      DateTime.tryParse((json['deliveryDate'] ?? '').toString());

  return _OrderPieceDetailForTest(
    fabricCode: fabricCode,
    fabricType: fabricType,
    request1: request1,
    request2: request2,
    specialRequest: specialRequest,
    deliveryDate: deliveryDate,
    measurements: extractRealPieceMeasurements(measurementMap),
  );
}

class _OrderPieceDetailForTest {
  const _OrderPieceDetailForTest({
    required this.fabricCode,
    required this.fabricType,
    required this.request1,
    required this.request2,
    required this.specialRequest,
    required this.deliveryDate,
    required this.measurements,
  });

  final String fabricCode;
  final String fabricType;
  final String request1;
  final String request2;
  final String specialRequest;
  final DateTime? deliveryDate;
  final Map<String, dynamic> measurements;
}
