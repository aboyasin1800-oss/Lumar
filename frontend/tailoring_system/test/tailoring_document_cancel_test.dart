import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailoring_system/core/tailoring_order_documents_printing.dart';

void main() {
  testWidgets(
      'receipt and final invoice return false when printing is cancelled',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final messenger = tester.binding.defaultBinaryMessenger;
    final fontBytes = await tester
        .runAsync(() => File('assets/fonts/Tahoma.ttf').readAsBytes());
    messenger.setMockMessageHandler(
        'flutter/assets', (message) async => ByteData.sublistView(fontBytes!));
    addTearDown(() => messenger.setMockMessageHandler('flutter/assets', null));
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(pathChannel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(pathChannel, null));
    const printingChannel = MethodChannel('net.nfet.printing');
    var printCalls = 0;
    messenger.setMockMethodCallHandler(printingChannel, (call) async {
      if (call.method != 'printPdf') return null;
      printCalls++;
      final job = (call.arguments as Map)['job'];
      await messenger.handlePlatformMessage(
        'net.nfet.printing',
        const StandardMethodCodec().encodeMethodCall(
            MethodCall('onCompleted', {'job': job, 'completed': false})),
        (_) {},
      );
      return 0;
    });
    addTearDown(
        () => messenger.setMockMethodCallHandler(printingChannel, null));

    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (current) {
      context = current;
      return const SizedBox();
    })));
    await http.runWithClient(() async {
      for (final finalInvoice in [false, true]) {
        final result = finalInvoice
            ? TailoringOrderDocumentsPrinting.printFinalInvoice(context, 1)
            : TailoringOrderDocumentsPrinting.printInitialReceipt(context, 1);
        for (var index = 0; index < 40; index++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(await result, isFalse);
      }
    },
        () => MockClient((request) async {
              if (request.url.path == '/orders/1') {
                return http.Response(
                    jsonEncode({
                      'orderId': 1,
                      'orderNumber': 'ORD-1',
                      'customerId': 2,
                      'orderDate': '2026-01-01',
                      'createdDate': '2026-01-01',
                      'totalAmount': 10,
                      'discountAmount': 0,
                      'paidAmount': 10,
                      'remainingAmount': 0,
                      'urgencyStatus': 'Normal',
                      'orderStatus': 'Delivered',
                      'saleCategory': 'Tailoring',
                    }),
                    200);
              }
              if (request.url.path == '/customers/2') {
                return http.Response(
                    '{"customerId":2,"customerName":"Test"}', 200);
              }
              if (request.url.path.startsWith('/settings/')) {
                return http.Response('{}', 200);
              }
              return http.Response('[]', 200);
            }));
    expect(printCalls, 2);
  });
}
