import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailoring_system/models/pending_receipt_storage.dart';
import 'package:tailoring_system/screens/inventory/bulk_fabric_entry_screen.dart';

void main() {
  testWidgets('new fabric shows unallocated identities and storage controls', (tester) async {
    await _withScreen(tester, (requests) async {
      final code = tester.widget<TextFormField>(find.byKey(const ValueKey('fabric-code-0-newFabric')));
      final catalog = tester.widget<TextFormField>(find.byKey(const ValueKey('fabric-catalog-0-newFabric')));
      final batchCatalog = tester.widget<TextFormField>(_field('رقم الكتالوج التلقائي'));

      expect(code.initialValue, 'يُحدد عند الحفظ');
      expect(catalog.initialValue, 'يُحدد عند الحفظ');
      expect(batchCatalog.initialValue, 'يُحدد عند الحفظ');
      expect(find.text('حفظ دفعة القماش'), findsOneWidget);
      expect(find.text('إضافة رول جديد'), findsOneWidget);
      expect(requests, isEmpty);
    });
  });

  testWidgets('new fabric sends placeholders and displays the returned first code', (tester) async {
    await _withScreen(tester, (requests) async {
      await tester.enterText(_field('عرض القماش (بوصة) *'), '58');
      await tester.enterText(_field('لون القماش *'), 'أبيض');
      await tester.enterText(_field('كمية القماش (ياردة) *'), '12');
      await tester.ensureVisible(find.text('حفظ دفعة القماش'));
      await tester.tap(find.text('حفظ دفعة القماش'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(requests, hasLength(1));
      final payload = requests.single;
      final roll = (payload['rolls'] as List).single as Map<String, dynamic>;
      expect(payload['goodsReceiptItemId'], 77);
      expect(payload['itemCode'], startsWith('LOCAL-ITEM-'));
      expect(payload['catalogNumber'], startsWith('LOCAL-CATALOG-'));
      expect(roll['fabricCode'], startsWith('LOCAL-ROLL-'));
      expect(roll['rollCode'], roll['fabricCode']);
      expect(roll['fabricCode'], isNot('FA0023'));
      expect(find.textContaining('كود الرول الأول: FA0024'), findsOneWidget);
      expect(find.textContaining('CAT0005'), findsNothing);
      expect(find.text('طباعة الملصقات'), findsOneWidget);
      expect(find.text('لاحقًا'), findsOneWidget);
    });
  });
}

Finder _field(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(TextFormField),
    );

Future<void> _withScreen(
  WidgetTester tester,
  Future<void> Function(List<Map<String, dynamic>> requests) check,
) async {
  final requests = <Map<String, dynamic>>[];
  final pending = PendingReceiptStorage(
    goodsReceiptItemId: 77,
    goodsReceiptId: 12,
    supplierId: 9,
    supplierName: 'مورد اختبار',
    receiptNumber: 'TEST-RECEIPT-2',
    receiptDate: DateTime(2026, 12, 25),
    itemType: 'Fabric',
    itemDescription: 'قماش تجريبي',
    receivedQuantity: 12,
    storedQuantity: 0,
    remainingQuantity: 12,
    unit: 'ياردة',
    unitCost: 10,
    supplierInvoiceLineId: 25,
  );

  tester.view.physicalSize = const Size(1600, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await http.runWithClient(() async {
    await tester.pumpWidget(MaterialApp(home: BulkFabricEntryScreen(pendingReceipt: pending)));
    await tester.pumpAndSettle();
    await check(requests);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }, () => MockClient((request) async {
    final response = switch (request.url.path) {
      '/suppliers' => [
          {'supplierId': 9, 'supplierName': 'مورد اختبار', 'supplierCode': 'TEST'},
        ],
      '/settings/code-prefixes' => [],
      '/inventory/items' => [
          {'inventoryItemId': 1, 'itemCode': 'FA0023', 'itemName': 'قماش قديم', 'category': 'fabric', 'barcode': 'CAT0004'},
        ],
      '/inventory/foundation/fabric-receipts' => () {
          requests.add(jsonDecode(request.body) as Map<String, dynamic>);
          return {'itemCode': 'FA0024'};
        }(),
      _ => throw StateError('Unexpected mocked request: ${request.method} ${request.url.path}'),
    };
    return http.Response(jsonEncode(response), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  }));
}