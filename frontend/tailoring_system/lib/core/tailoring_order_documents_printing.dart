import 'dart:io';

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

enum TailoringDocumentTarget { officePrinter, savePdf }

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

  static Future<TailoringOrderPrintData> load(int orderId,
      {OrderRepository? repository}) async {
    final data = await (repository ?? OrderRepository()).getDetails(orderId);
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

  static Future<TailoringDocumentTarget?> chooseTarget(BuildContext context,
      {required bool finalInvoice}) {
    return showModalBottomSheet<TailoringDocumentTarget>(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.light
          ? const Color(0xFFFFFFFF)
          : UiPalette.surfaceCard,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton.icon(
              autofocus: true,
              onPressed: () => Navigator.of(sheetContext)
                  .pop(TailoringDocumentTarget.officePrinter),
              icon: const Icon(Icons.print_outlined),
              label: const Text('طباعة على طابعة مكتبية'),
            ),
            ListTile(
              leading: const Icon(Icons.save_alt_outlined),
              title: const Text('حفظ PDF'),
              onTap: () => Navigator.of(sheetContext)
                  .pop(TailoringDocumentTarget.savePdf),
            ),
          ],
        ),
      ),
    );
  }

  static Future<bool> printInitialReceipt(
      BuildContext context, int orderId) async {
    final stopwatch = Stopwatch()..start();
    final data = await load(orderId);
    debugPrint(
      '[PrintTiming] receipt_live_load_ms=${stopwatch.elapsedMilliseconds}',
    );
    final bytes = await _buildDocument(data, finalInvoice: false);
    final result = await _execute(context, bytes, 'إيصال طلب تفصيل',
        'tailoring_receipt_${data.order.number}');
    debugPrint(
        '[PrintTiming] receipt_total_ms=${stopwatch.elapsedMilliseconds}');
    return result;
  }

  static Future<bool> printFinalInvoice(
      BuildContext context, int orderId) async {
    final stopwatch = Stopwatch()..start();
    final data = await load(orderId);
    if (data.order.status.toLowerCase() != 'delivered') {
      throw StateError('لا يمكن طباعة الفاتورة قبل نجاح تسليم الطلب.');
    }
    debugPrint(
      '[PrintTiming] invoice_live_load_ms=${stopwatch.elapsedMilliseconds}',
    );
    final bytes = await _buildDocument(data, finalInvoice: true);
    final result = await _execute(
        context,
        bytes,
        'الفاتورة النهائية لطلب تفصيل',
        'tailoring_invoice_${data.order.number}');
    debugPrint(
        '[PrintTiming] invoice_total_ms=${stopwatch.elapsedMilliseconds}');
    return result;
  }

  static Future<Uint8List> _buildDocument(TailoringOrderPrintData data,
      {required bool finalInvoice}) async {
    final stopwatch = Stopwatch()..start();
    final font = await DocumentPrintSupport.loadArabicFont();
    final header = await DocumentPrintSupport.loadHeaderSettings(
      const String.fromEnvironment('LUMAR_API_URL',
          defaultValue: 'http://127.0.0.1:5093'),
    );
    final bytes = await renderPdf(
      data,
      finalInvoice: finalInvoice,
      font: font,
      header: header,
    );
    debugPrint(
      '[PrintTiming] document_build_ms=${stopwatch.elapsedMilliseconds} bytes=${bytes.length}',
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
    final pdf = pw.Document();
    final dateFormat = DateFormat('yyyy/MM/dd');
    final headerWidget = await DocumentPrintSupport.buildHeader(header, font);
    final terms = finalInvoice
        ? const [
            'المبالغ المثبتة في الفاتورة النهائية لا تُخفض أو تُعدل إلا في حال ثبت خطأ  .',
            'لا يمكن تغيير القطعة بعد اكتمال تجهيزها وتسليمها، وأي طلب لإعادة التنفيذ أو الاستبدال يكون على حساب العميل.',
            'أي تغيير سبق تنفيذه بعد بدء القص أو الخياطة تُضاف تكلفته إلى الطلب وفق تكلفة القماش والعمل المنفذ.',
          ]
        : const [
            'يرجى التأكد من اختيار القماش قبل بدء القص والخياطة؛ وأي تغيير بعد بدء التنفيذ يتحمل العميل تكلفة القماش والعمل المنفذ.',
            'المبالغ المثبتة في الإيصال لا تُخفض بعد اعتماد الطلب إلا في حال خدث خطأ حسابي مثبت.',
            'يرجى استلام الطلب خلال مدة لا تتجاوز شهرين من تاريخ الجاهزية؛ ولا تتحمل المؤسسة مسؤولية الطلبات المتروكة بعد هذه المدة.',
            'لا يمكن تغيير القطعة بعد اكتمال تجهيزها، وأي طلب لاستبدالها أو إعادة تنفيذها يكون على حساب العميل.',
            'تابع حالة طلبك من تطبيق LUMAR Mobile (لومار موبايل)، وستصلك رسالة عند جاهزية الطلب للاستلام لومار سعداء بخدمتكم تقبلو خالص تحياتنا شكرى لختياركم لومار.',
          ];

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
      detail('الهاتف: ${data.customer.phoneNumber ?? '-'}'),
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
    final termsBox = pw.Container(
      decoration:
          pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400)),
      padding: pw.EdgeInsets.all(finalInvoice ? 5 : 7),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Text(
              finalInvoice
                  ? 'شروط الفاتورة'
                  : ' عزيزي العميل تنبه لهذه الشروط ',
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(
                  font: font, fontSize: 11, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: finalInvoice ? 3 : 4),
          for (var index = 0; index < terms.length; index++)
            pw.Padding(
              padding: pw.EdgeInsets.only(bottom: finalInvoice ? 2 : 3),
              child: pw.Text('${index + 1}. ${terms[index]}',
                  textAlign: pw.TextAlign.right,
                  textDirection: pw.TextDirection.rtl,
                  style: pw.TextStyle(font: font, fontSize: 8.5)),
            ),
        ],
      ),
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: const PdfPageFormat(
            148 * PdfPageFormat.mm, 210 * PdfPageFormat.mm,
            marginAll: 8 * PdfPageFormat.mm),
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
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                        children: [
                          orderNumber,
                          detail('حالة الطلب: تم التسليم', size: 11),
                          orderDate,
                          totalPieces,
                        ],
                      ),
                    ),
                    pw.SizedBox(width: 14),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                        children: [
                          ...customerDetails,
                          pickupDate,
                          if (data.order.revenueRecognizedAt != null)
                            detail(
                                'تاريخ التسليم: ${dateFormat.format(data.order.revenueRecognizedAt!)}'),
                        ],
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 6),
                itemsTable,
                pw.SizedBox(height: 6),
                pw.Table(
                  defaultColumnWidth: const pw.FlexColumnWidth(),
                  border:
                      pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
                  children: [
                    pw.TableRow(children: [
                      amountCell('المتبقي', data.order.remainingAmount),
                      amountCell('المدفوع', data.order.paidAmount),
                      amountCell('الخصم', data.order.discountAmount),
                      amountCell('القيمة الإجمالية', data.order.totalAmount),
                    ]),
                  ],
                ),
                pw.SizedBox(height: 8),
                termsBox,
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
                      ...customerDetails,
                      pw.SizedBox(height: 6),
                      orderDate,
                      pickupDate,
                      totalPieces,
                      pw.SizedBox(height: 8),
                      itemsTable,
                      pw.SizedBox(height: 8),
                      detail(
                          'القيمة الإجمالية: ${money.format(data.order.totalAmount)}'),
                      detail(
                          'الخصم: ${money.format(data.order.discountAmount)}'),
                      detail(
                          'المدفوع مقدمًا: ${money.format(data.order.paidAmount)}'),
                      detail(
                          'المتبقي: ${money.format(data.order.remainingAmount)}'),
                      pw.SizedBox(height: 10),
                      termsBox,
                    ],
                  ),
                ),
              ],
      ),
    );

    return pdf.save();
  }

  static Future<bool> _execute(BuildContext context, Uint8List bytes,
      String title, String baseName) async {
    final target =
        await chooseTarget(context, finalInvoice: title.contains('الفاتورة'));
    if (target == null) return false;
    if (target == TailoringDocumentTarget.officePrinter) {
      final stopwatch = Stopwatch()..start();
      await Printing.layoutPdf(onLayout: (_) => bytes);
      debugPrint(
        '[PrintTiming] layout_ms=${stopwatch.elapsedMilliseconds}',
      );
      return true;
    }
    final defaultDirectory = Directory(r'D:\تجارب طباعة المقاسات والمستندات');
    if (!await defaultDirectory.exists()) {
      await defaultDirectory.create(recursive: true);
    }
    final fullPath =
        '${defaultDirectory.path}${Platform.pathSeparator}$baseName.pdf';
    await File(fullPath).writeAsBytes(bytes);
    if (!context.mounted) return true;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
          content: Text(title.contains('الفاتورة')
              ? 'تم حفظ الفاتورة النهائية بصيغة PDF بنجاح.'
              : 'تم حفظ الإيصال بصيغة PDF بنجاح.')),
    );
    return true;
  }
}
