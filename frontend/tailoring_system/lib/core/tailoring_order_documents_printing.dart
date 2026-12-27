import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/order_models.dart';
import '../repositories/order_repository.dart';
import 'document_printing.dart';
import 'ui_palette.dart';

enum TailoringDocumentTarget { officePrinter }

class TailoringOrderPrintData {
  const TailoringOrderPrintData({
    required this.order,
    required this.customer,
    required this.items,
  });

  final OrderDetails order;
  final OrderCustomer customer;
  final List<OrderItem> items;

  int get totalPieces => items.fold<int>(0, (sum, item) => sum + item.quantity);
}

class TailoringOrderDocumentsPrinting {
  const TailoringOrderDocumentsPrinting._();

  static Future<TailoringOrderPrintData> load(
    int orderId, {
    OrderRepository? repository,
    bool includeTracking = true,
  }) async {
    final data = await (repository ?? OrderRepository()).getDetails(
      orderId,
      includeTracking: includeTracking,
      includeExtendedData: false,
    );
    if (data.order.id != orderId) {
      throw StateError('تعذر تحميل بيانات الطلب المحفوظ.');
    }
    return TailoringOrderPrintData(
        order: data.order, customer: data.customer, items: data.items);
  }

  static Future<bool> confirm(BuildContext context, String title,
      {required String approveText}) async {
    final approved = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        final isLight = Theme.of(dialogContext).brightness == Brightness.light;
        final background =
            isLight ? const Color(0xFFFFFFFF) : UiPalette.surfaceCard;
        final foreground = UiPalette.adaptiveTextColor(background);
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(dialogContext).pop(false),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                FocusScope.of(dialogContext).nextFocus(),
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                FocusScope.of(dialogContext).previousFocus(),
          },
          child: Focus(
            autofocus: true,
            child: AlertDialog(
              backgroundColor: background,
              title: Text(title, style: TextStyle(color: foreground)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('لاحقًا'),
                ),
                FilledButton(
                  autofocus: true,
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: Text(approveText),
                ),
              ],
            ),
          ),
        );
      },
    );
    return approved == true;
  }

  static Future<bool> confirmReprint(BuildContext context) =>
      confirm(context, 'هل تريد إعادة طباعة هذا المستند؟',
          approveText: 'نعم، إعادة الطباعة');

  static Future<bool> printInitialReceipt(
      BuildContext context, int orderId) async {
    final stopwatch = Stopwatch()..start();
    final data = await load(orderId, includeTracking: false);
    debugPrint(
      '[PrintTiming] LIVE_DATA_LOAD_MS=${stopwatch.elapsedMilliseconds}',
    );
    final bytes = await _buildDocument(data, finalInvoice: false);
    final suggestedName = DocumentPrintSupport.buildPrintPdfFileName(
      [data.customer.name, 'سند قبض', data.order.number],
      fallbackTitle: 'إيصال طلب تفصيل',
    );
    final result = await _execute(
      context,
      bytes,
      'إيصال طلب تفصيل',
      suggestedName,
    );
    debugPrint('[PrintTiming] TOTAL_PRINT_MS=${stopwatch.elapsedMilliseconds}');
    return result;
  }

  static Future<bool> printFinalInvoice(
      BuildContext context, int orderId) async {
    final stopwatch = Stopwatch()..start();
    final data = await load(orderId, includeTracking: false);
    if (data.order.status.toLowerCase() != 'delivered') {
      throw StateError('لا يمكن طباعة الفاتورة قبل نجاح تسليم الطلب.');
    }
    debugPrint(
      '[PrintTiming] LIVE_DATA_LOAD_MS=${stopwatch.elapsedMilliseconds}',
    );
    final bytes = await _buildDocument(data, finalInvoice: true);
    final suggestedName = DocumentPrintSupport.buildPrintPdfFileName(
      [data.customer.name, data.order.number],
      fallbackTitle: 'الفاتورة النهائية لطلب تفصيل',
    );
    final result = await _execute(
      context,
      bytes,
      'الفاتورة النهائية لطلب تفصيل',
      suggestedName,
    );
    debugPrint('[PrintTiming] TOTAL_PRINT_MS=${stopwatch.elapsedMilliseconds}');
    return result;
  }

  static Future<Uint8List> _buildDocument(TailoringOrderPrintData data,
      {required bool finalInvoice}) async {
    final stopwatch = Stopwatch()..start();
    final fontStopwatch = Stopwatch()..start();
    final font = await DocumentPrintSupport.loadArabicFont();
    debugPrint(
      '[PrintTiming] FONT_RESOLVE_MS=${fontStopwatch.elapsedMilliseconds}',
    );
    final settingsStopwatch = Stopwatch()..start();
    final header = await DocumentPrintSupport.loadHeaderSettings(
      const String.fromEnvironment('LUMAR_API_URL',
          defaultValue: 'http://127.0.0.1:5093'),
    );
    debugPrint(
      '[PrintTiming] PRINT_SETTINGS_RESOLVE_MS=${settingsStopwatch.elapsedMilliseconds}',
    );
    final bytes = await renderPdf(
      data,
      finalInvoice: finalInvoice,
      font: font,
      header: header,
    );
    debugPrint(
      '[PrintTiming] PDF_BUILD_MS=${stopwatch.elapsedMilliseconds} bytes=${bytes.length}',
    );
    return bytes;
  }

  @visibleForTesting
  static Future<Uint8List> renderPdf(
    TailoringOrderPrintData data, {
    required bool finalInvoice,
    required pw.Font font,
    required DocumentPrintHeader header,
  }) async {
    final pdfBuildStopwatch = Stopwatch()..start();
    final pdf = pw.Document();
    final dateFormat = DateFormat('yyyy/MM/dd');
    final headerWidget = await DocumentPrintSupport.buildHeader(
      header,
      font,
      pageFormat: DocumentPrintSupport.tailoringDocumentPortrait,
    );
    final termsText =
        (finalInvoice ? header.invoiceTerms : header.receiptTerms).trim();
    final termsLines = termsText
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    pw.Text detail(String text, {double size = 10}) => pw.Text(
          text,
          textAlign: pw.TextAlign.right,
          style: pw.TextStyle(font: font, fontSize: size),
        );

    final title = pw.Text(
      finalInvoice ? 'الفاتورة النهائية لطلب تفصيل' : 'إيصال طلب تفصيل',
      textAlign: pw.TextAlign.center,
      style: pw.TextStyle(
          font: font, fontSize: 16, fontWeight: pw.FontWeight.bold),
    );
    final orderNumber = detail('رقم الطلب: ${data.order.number}', size: 11);
    final customerDetails = [
      pw.Text('بيانات العميل',
          style: pw.TextStyle(font: font, fontWeight: pw.FontWeight.bold)),
      detail('الاسم: ${data.customer.name}'),
      detail('الكود: ${data.customer.code ?? '-'}'),
    ];
    final orderDate = detail(
        'تاريخ الطلب: ${dateFormat.format(finalInvoice ? data.order.createdDate : data.order.orderDate)}');
    final pickupDate = detail(
        'موعد الاستلام: ${data.order.deliveryDate == null ? '-' : dateFormat.format(data.order.deliveryDate!)}');
    final totalPieces = detail('إجمالي القطع: ${data.totalPieces}');
    final itemsTable = pw.TableHelper.fromTextArray(
      headers: [
        'القطعة',
        'العدد',
        'الكتالوج',
        'كود القماش',
        'نوع القماش',
        'لون القماش',
      ],
      headerStyle:
          pw.TextStyle(font: font, fontSize: 8, fontWeight: pw.FontWeight.bold),
      cellStyle: pw.TextStyle(font: font, fontSize: 8),
      cellPadding: finalInvoice
          ? const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3)
          : const pw.EdgeInsets.all(5),
      columnWidths: finalInvoice
          ? const {
              0: pw.FlexColumnWidth(1.3),
              1: pw.FlexColumnWidth(0.6),
              2: pw.FlexColumnWidth(1.25),
              3: pw.FlexColumnWidth(1.25),
              4: pw.FlexColumnWidth(1.4),
              5: pw.FlexColumnWidth(1.2),
            }
          : null,
      data: data.items
          .map((item) => [
                item.pieceType,
                '${item.quantity}',
                item.catalogNumber ?? '-',
                item.fabricCode ?? '-',
                item.fabricType ?? '-',
                item.fabricColor ?? '-',
              ])
          .toList(),
    );
    final money = NumberFormat('#,##0.00');
    pw.Widget amountCell(String label, double amount) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Text(label,
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                      font: font,
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 2),
              pw.Text(money.format(amount),
                  textAlign: pw.TextAlign.center,
                  textDirection: pw.TextDirection.ltr,
                  style: pw.TextStyle(font: font, fontSize: 10)),
            ],
          ),
        );
    pw.Widget? termsBox;
    if (termsLines.isNotEmpty) {
      termsBox = pw.Container(
        decoration:
            pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400)),
        padding: pw.EdgeInsets.all(finalInvoice ? 5 : 7),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(
                finalInvoice
                    ? ' عميلنا العزيز'
                    : ' عميلنا العزيز  ',
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                    font: font, fontSize: 11, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: finalInvoice ? 3 : 4),
            for (final term in termsLines)
              pw.Padding(
                padding: pw.EdgeInsets.only(bottom: finalInvoice ? 2 : 3),
                child: pw.Text(term,
                    textAlign: pw.TextAlign.right,
                    textDirection: pw.TextDirection.rtl,
                    style: pw.TextStyle(font: font, fontSize: 8.5)),
              ),
          ],
        ),
      );
    }

    final summaryTable = pw.Table(
      defaultColumnWidth: const pw.FlexColumnWidth(),
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
      children: [
        pw.TableRow(children: [
          amountCell('المتبقي', data.order.remainingAmount),
          amountCell('المدفوع', data.order.paidAmount),
          amountCell('الخصم', data.order.discountAmount),
          amountCell('القيمة الإجمالية', data.order.totalAmount),
        ]),
      ],
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: DocumentPrintSupport.tailoringDocumentPortrait,
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: font, bold: font),
        header: (_) => pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: headerWidget,
        ),
        build: (_) => finalInvoice
            ? [
                pw.SizedBox(height: 6),
                title,
                pw.SizedBox(height: 6),
                pw.Directionality(
                  textDirection: pw.TextDirection.rtl,
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Expanded(
                        child: pw.Padding(
                          padding: const pw.EdgeInsets.only(right: 2),
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                            children: [
                              ...customerDetails,
                              if (data.order.revenueRecognizedAt != null)
                                detail(
                                    'تاريخ التسليم: ${dateFormat.format(data.order.revenueRecognizedAt!)}'),
                            ],
                          ),
                        ),
                      ),
                      pw.SizedBox(width: 14),
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                          children: [
                            orderNumber,
                            detail('حالة الطلب: تم التسليم', size: 11),
                            orderDate,
                            pickupDate,
                            totalPieces,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(height: 6),
                itemsTable,
                pw.SizedBox(height: 6),
                summaryTable,
                pw.SizedBox(height: 8),
                if (termsBox != null) termsBox,
              ]
            : [
                pw.Directionality(
                  textDirection: pw.TextDirection.rtl,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      pw.SizedBox(height: 8),
                      title,
                      orderNumber,
                      pw.SizedBox(height: 6),
                      pw.Directionality(
                        textDirection: pw.TextDirection.rtl,
                        child: pw.Row(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Expanded(
                              child: pw.Padding(
                                padding: const pw.EdgeInsets.only(right: 2),
                                child: pw.Column(
                                  crossAxisAlignment:
                                      pw.CrossAxisAlignment.stretch,
                                  children: customerDetails,
                                ),
                              ),
                            ),
                            pw.SizedBox(width: 14),
                            pw.Expanded(
                              child: pw.Column(
                                crossAxisAlignment:
                                    pw.CrossAxisAlignment.stretch,
                                children: [
                                  orderDate,
                                  pickupDate,
                                  totalPieces,
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      pw.SizedBox(height: 8),
                      itemsTable,
                      pw.SizedBox(height: 8),
                      summaryTable,
                      pw.SizedBox(height: 10),
                      if (termsBox != null) termsBox,
                    ],
                  ),
                ),
              ],
      ),
    );

    final saveStopwatch = Stopwatch()..start();
    final bytes = await pdf.save();
    debugPrint(
      '[PrintTiming] PDF_SAVE_TO_BYTES_MS=${saveStopwatch.elapsedMilliseconds}',
    );
    debugPrint(
      '[PrintTiming] PDF_BUILD_MS=${pdfBuildStopwatch.elapsedMilliseconds}',
    );
    return bytes;
  }

  static Future<bool> _execute(BuildContext context, Uint8List bytes,
      String title, String baseName) async {
    final stopwatch = Stopwatch()..start();
    debugPrint(
      '[PrintTiming] TIME_BEFORE_LAYOUTPDF_MS=${stopwatch.elapsedMilliseconds}',
    );
    final suggestedName = DocumentPrintSupport.buildPrintPdfFileName(
      [baseName],
      fallbackTitle: title,
    );
    final printed = await Printing.layoutPdf(
      name: suggestedName,
      onLayout: (_) => bytes,
    );
    debugPrint(
      '[PrintTiming] LAYOUTPDF_RETURN_MS=${stopwatch.elapsedMilliseconds}',
    );
    return printed;
  }
}
