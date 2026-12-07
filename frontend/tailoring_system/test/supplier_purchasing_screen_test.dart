import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailoring_system/repositories/supplier_repository.dart';
import 'package:tailoring_system/screens/supplier_purchasing_screen.dart';

SupplierRepository _emptySupplierRepository() => SupplierRepository(
      client: MockClient((request) async {
        switch (request.url.path) {
          case '/suppliers':
            return http.Response.bytes(utf8.encode(jsonEncode([
              {
                'supplierId': 1,
                'supplierCode': 'SUP-001',
                'supplierName': 'مورد تجريبي',
                'phone': '0500000000',
                'email': null,
                'isActive': true,
              },
            ])), 200,
                headers: const {'content-type': 'application/json; charset=utf-8'});
          case '/finance/supplier-invoices':
          case '/finance/supplier-payments':
            return http.Response(jsonEncode(const []), 200,
                headers: const {'content-type': 'application/json; charset=utf-8'});
          default:
            return http.Response('not found', 404);
        }
      }),
    );

void main() {
  testWidgets('supplier purchasing screen renders main tabs and add actions', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SupplierPurchasingScreen(repository: _emptySupplierRepository()),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('الموردون والمشتريات'), findsOneWidget);
    expect(find.text('الموردون'), findsOneWidget);
    expect(find.text('فواتير المشتريات'), findsOneWidget);
    expect(find.text('دفعات الموردين'), findsOneWidget);
    expect(find.text('التسوية'), findsOneWidget);
    expect(find.text('إضافة مورد'), findsOneWidget);
  });

  testWidgets('payment and invoice dialogs include required review fields', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SupplierPurchasingScreen(repository: _emptySupplierRepository()),
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('دفعات الموردين'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إنشاء دفعة جديدة'));
    await tester.pumpAndSettle();

    expect(find.text('الرصيد السابق'), findsOneWidget);
    expect(find.text('الرصيد النهائي'), findsOneWidget);

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('فواتير المشتريات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة فاتورة'));
    await tester.pumpAndSettle();

    expect(find.text('عدد البنود'), findsOneWidget);
    expect(find.text('ملاحظة'), findsOneWidget);
  });
}
