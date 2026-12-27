import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailoring_system/core/customer_phone_privacy.dart';
import 'package:tailoring_system/core/environment_config.dart';
import 'package:tailoring_system/screens/measurements_screen.dart';
import 'package:tailoring_system/screens/order_details_content.dart';
import 'package:tailoring_system/screens/sales_screen.dart';
import 'package:tailoring_system/models/order_models.dart';
import 'package:tailoring_system/services/sales_reference_cache.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<void> checkFabricEnter(WidgetTester tester, String prefix,
      String input, String expected) async {
      final backend = SalesBackend()..fabricPrefix = prefix;
      await withSalesScreen(tester, (state) async {
        final field = find.byKey(const ValueKey('sales-piece-0-fabricCode'));
        await tester.ensureVisible(field);
        await tester.enterText(field, input);
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();
        expect(state.fabricCodeControllers[0].text, expected);
        expect(state.fabricTypeControllers[0].text, 'قطن');
        expect(state.fabricColorControllers[0].text, 'أبيض');
        expect(state.catalogNumberControllers[0].text, 'CAT-12');
      }, backend: backend, editOrderId: 81);
  }
  testWidgets('fabric Enter resolves numeric code', (tester) =>
      checkFabricEnter(tester, 'FA', '00012', 'FA00012'));
  testWidgets('fabric Enter resolves full code', (tester) =>
      checkFabricEnter(tester, 'FA', 'FA00012', 'FA00012'));
  testWidgets('fabric Enter uses configured prefix', (tester) =>
      checkFabricEnter(tester, 'FAB', '00012', 'FAB00012'));

  testWidgets('fabric Enter reports an unknown code without creating it', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      final field = find.byKey(const ValueKey('sales-piece-0-fabricCode'));
      await tester.ensureVisible(field);
      await tester.enterText(field, '99999');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(find.text('لم يتم العثور على القماش بهذا الكود.'), findsOneWidget);
      expect(state.fabricCodeControllers[0].text, '99999');
      expect(backend.requests.where((request) => request.startsWith('POST /inventory')), isEmpty);
    }, backend: backend, editOrderId: 81);
  });

  testWidgets('changed phone blocks save before validating pieces', (tester) async {
    await withSalesScreen(tester, (state) async {
      await tester.runAsync(() async => await state.searchCustomerByTerm('A'));
      state.phoneController.text = '222';
      await state.saveOrder();
      await tester.pump();
      expect(find.text('تحقق من اختيار العميل وبياناته قبل حفظ الطلب.'),
          findsOneWidget);
    });
  });

  testWidgets('SavedEdit without changes performs no API write', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      expect(state.saveState, SalesSaveState.savedEdit);
      await state.saveOrder();
      await tester.pumpAndSettle();
      expect(backend.editWrites, isEmpty);
      expect(backend.requests.where((request) => request.startsWith('POST /orders')), isEmpty);
      expect(backend.orders, isEmpty);
      expect(state.saveState, SalesSaveState.savedLocked);
    }, backend: backend, editOrderId: 81);
  });

  testWidgets('safe-edit add payload preserves selected fabric metadata', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await tester.tap(find.byKey(const ValueKey('sales-add-piece')));
      await tester.pumpAndSettle();
      state.pieceTypes[1] = 'ثوب';
      state.fabricCodeControllers[1].text = 'FA0105';
      state.fabricTypeControllers[1].text = 'الصحراء';
      state.fabricColorControllers[1].text = 'كحلي';
      state.catalogNumberControllers[1].text = 'CAT-ADD-1';
      state.measurementValuesByType['piece_1'] = {
        'الطول': '20',
        '_officialPricingField:116': '999',
      };

      final saving = state.saveOrder();
      await tester.pumpAndSettle();
      await saving;

      final added = backend.editWrites.single['addedPieces'].single;
      expect(added['productTypeId'], 10);
      expect(added['fabricCode'], 'FA0105');
      expect(added['fabricType'], 'الصحراء');
      expect(added['fabricColor'], 'كحلي');
      expect(added['catalogNumber'], 'CAT-ADD-1');
      expect(added['measurements'], {'الطول': '20'});
      expect(added['officialMeasurements'], isEmpty);
      expect(backend.orders, isEmpty);
      expect(backend.requests.where((request) => request == 'POST /orders'), isEmpty);
    }, backend: backend, editOrderId: 81);
  });

  Future<void> checkOfficialPricing(WidgetTester tester, bool editing) async {
      final backend = SalesBackend()..useOfficialPricingField = true;
      await withSalesScreen(tester, (state) async {
        final index = editing ? 1 : 0;
        final productTypeId = editing ? 10 : 11;
        final fieldId = editing ? 116 : 216;
        final typeName = editing ? 'ثوب قطري' : 'ثوب حجازي';
        if (editing) {
          final addPiece = find.byKey(const ValueKey('sales-add-piece'));
          await tester.ensureVisible(addPiece);
          await tester.tap(addPiece);
          await tester.pumpAndSettle();
        } else {
          await select(tester, state, 'A');
          state.phoneFocusNode.requestFocus();
          await tester.pump();
          await tester.testTextInput.receiveAction(TextInputAction.next);
          await tester.pumpAndSettle();
        }
        final typeMenu = find.byKey(ValueKey('sales-piece-type-$index'));
        await tester.ensureVisible(typeMenu);
        await tester.pumpAndSettle();
        final menu = tester.widget<DropdownMenu<String>>(typeMenu);
        expect(menu.dropdownMenuEntries.map((entry) => entry.value), contains(typeName));
        final menuController = menu.menuController!;
        if (!menuController.isOpen) menuController.open();
        await tester.pumpAndSettle();
        final typeOption = find.widgetWithText(MenuItemButton, typeName);
        expect(typeOption, findsOneWidget);
        await tester.ensureVisible(typeOption);
        await tester.tap(typeOption);
        await tester.pumpAndSettle();
        expect(state.pieceTypes[index], typeName);
        expectKeyFocused(tester, ValueKey('sales-edit-measurements-$index'));
        state.fabricCodeControllers[index].text = 'FAB';
        state.measurementValuesByType['piece_$index']['_officialPricingField:$fieldId'] = '999';

        Future<void> enterMeasurement(String value, {bool checkImmediate = false}) async {
          final delayedFields = checkImmediate ? Completer<http.Response>() : null;
          if (delayedFields != null) backend.nextPricingFields = delayedFields;
          final requestsBefore = backend.requests.where((request) =>
              request == 'GET /pricing-engine/tailoring-measurements/$productTypeId').length;
          final button = find.byKey(ValueKey('sales-edit-measurements-$index'));
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
          final screen = find.byType(MeasurementEntryScreen);
          expect(screen, findsOneWidget);
          expect(tester.widget<MeasurementEntryScreen>(screen).pricingFields, isEmpty);
          expect(find.textContaining('للتسعير:'), findsNothing);
          if (checkImmediate) {
            expect(backend.requests.where((request) =>
                request == 'GET /pricing-engine/tailoring-measurements/$productTypeId'),
                hasLength(requestsBefore));
          }
          Navigator.of(tester.element(screen)).pop({
            'الطول': value,
          });
          if (delayedFields != null) {
            await tester.pump(const Duration(milliseconds: 350));
            expect(state.totalAmountController.text, '0.00');
            delayedFields.complete(jsonResponse([
              {'measurementFieldId': fieldId, 'nameAr': 'الطول', 'unit': 'Inch', 'code': 'length'},
            ]));
          }
          await tester.pumpAndSettle();
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
        }

        await enterMeasurement('44', checkImmediate: true);
        expect(backend.quotes.last['officialMeasurements'], [
          {'measurementFieldId': fieldId, 'value': 44},
        ]);
        expect(state.measurementValuesByType['piece_$index']['_officialPricingField:$fieldId'], '999');
        expect(backend.consumptionRequests.last['measurements'], {'length': 44});
        final consumptionCalls = backend.consumptionRequests.length;
        final quoteCalls = backend.quotes.length;
        await enterMeasurement('71', checkImmediate: true);
        final official = [{'measurementFieldId': fieldId, 'value': 71}];
        expect(backend.quotes, hasLength(quoteCalls + 1));
        expect(backend.quotes.last['officialMeasurements'], official);
        expect(backend.quotes.last['productTypeId'], productTypeId);
        expect(backend.quotes.last['consumption'], 36);
        expect(backend.consumptionRequests, hasLength(consumptionCalls + 1));
        expect(backend.consumptionRequests.last['measurements'], {'length': 71});

        backend.rejectNextQuote = true;
        await save(tester, state);
        expect(find.text('حدّث السعر واعتمده مجددًا قبل الحفظ.'), findsOneWidget);
        await enterMeasurement('72');
        expect(backend.consumptionRequests.last['measurements'], {'length': 72});
        await save(tester, state);
        final writes = editing ? backend.editWrites : backend.orders;
        expect(writes, hasLength(2));
        final itemKey = editing ? 'addedPieces' : 'items';
        expect(writes.first[itemKey].single['measurementCostQuoteVersion'], 'quote-71');
        final item = writes.last[itemKey].single;
        expect(item['productTypeId'], productTypeId);
        expect(item['officialMeasurements'], [{'measurementFieldId': fieldId, 'value': 72}]);
        expect(item['measurementCostQuoteVersion'], 'quote-72');
        expect(editing ? item['measurements'] : jsonDecode(item['measurementSnapshot'] as String),
          isNot(contains('_officialPricingField:$fieldId')));
        expect(backend.requests,
          contains('GET /pricing-engine/tailoring-measurements/$productTypeId'));
      }, backend: backend, editOrderId: editing ? 81 : null);
  }

  testWidgets('official pricing measurement survives create',
      (tester) => checkOfficialPricing(tester, false));
  testWidgets('official pricing measurement survives add',
      (tester) => checkOfficialPricing(tester, true));

  testWidgets('normal measurements save and restore without duplicate fields',
      (tester) async {
    Map<String, String> saved = {};
    Map<String, double>? submitted;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async {
            final result = await Navigator.of(context).push<Map<String, String>>(
              MaterialPageRoute(builder: (_) => MeasurementEntryScreen(
                pieceType: 'ثوب',
                fields: const ['الطول', 'وسع الصدر'],
                initialValues: saved,
                onSave: (values) async => submitted = Map.of(values),
              )),
            );
            if (result != null) saved = result;
          },
          child: const Text('فتح'),
        ),
      )),
    ));
    await tester.tap(find.text('فتح'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'الطول'), '44');
    await tester.enterText(find.widgetWithText(TextFormField, 'وسع الصدر'), '28,5');
    expect(find.textContaining('للتسعير:'), findsNothing);
    await tester.ensureVisible(find.text('حفظ المقاسات'));
    await tester.tap(find.text('حفظ المقاسات'));
    await tester.pumpAndSettle();
    expect(submitted, {'الطول': 44.0, 'وسع الصدر': 28.5});
    expect(saved, {'الطول': '44', 'وسع الصدر': '28.5'});
    await tester.tap(find.text('فتح'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'الطول')).controller!.text, '44');
    expect(tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'وسع الصدر')).controller!.text, '28.5');
  });

  testWidgets('base cost pricing remains available without measurement groups',
      (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      expect(backend.quotes.last['officialMeasurements'], isEmpty);
      expect(backend.quotes.last['consumption'], 36);
      expect(state.totalAmountController.text, '36.00');
    }, backend: backend);
  });

  testWidgets('missing required cost rule blocks pricing with server message',
      (tester) async {
    final backend = SalesBackend()..missingCostRule = true;
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      expect(find.text('إعداد قواعد التكلفة للمجموعة 1 غير صالح.'), findsOneWidget);
      expect(state.totalAmountController.text, '0.00');
      await save(tester, state);
      expect(backend.orders, isEmpty);
    }, backend: backend);
  });

  testWidgets('invalid pricing field configuration reports its server message',
      (tester) async {
    final backend = SalesBackend()
      ..pricingFieldsError = 'إعداد تفعيل قواعد التكاليف غير صالح.';
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      expect(find.text('إعداد تفعيل قواعد التكاليف غير صالح.'), findsOneWidget);
      expect(state.totalAmountController.text, '0.00');
      expect(backend.quotes, isEmpty);
      await save(tester, state);
      expect(backend.orders, isEmpty);
    }, backend: backend);
  });

  testWidgets('Qatari thobe consumption receives official measurement aliases',
      (tester) async {
    final backend = SalesBackend()..useQatariConsumption = true;
    await withSalesScreen(tester, (state) async {
      await select(tester, state, 'A');
      final typeMenu = find.byKey(const ValueKey('sales-piece-type-0'));
      await tester.ensureVisible(typeMenu);
      final menu = tester.widget<DropdownMenu<String>>(typeMenu).menuController!;
      if (!menu.isOpen) menu.open();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'ثوب قطري'));
      await tester.pumpAndSettle();
      state.fabricCodeControllers[0].text = 'FA0001';

      final button = find.byKey(const ValueKey('sales-edit-measurements-0'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      final screen = find.byType(MeasurementEntryScreen);
      expect(tester.widget<MeasurementEntryScreen>(screen).pricingFields, isEmpty);
      Navigator.of(tester.element(screen)).pop({
        'الطول': '50',
        'اليد': '20',
        'وسع الصدر': '33',
      });
      await tester.pumpAndSettle();

      final input = backend.consumptionRequests.last['measurements'] as Map;
      expect(input['chest'], 33);
      expect(input['length'], 50);
      expect(input['sleeve'], 20);
      expect(find.text('القياسات المطلوبة ناقصة: chest.'), findsNothing);
      expect(backend.quotes.last['consumption'], 80);

      final quoteCount = backend.quotes.length;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(MeasurementEntryScreen))).pop({
        'الطول': '50',
        'اليد': '20',
      });
      await tester.pumpAndSettle();
      final missing = backend.consumptionRequests.last['measurements'] as Map;
      expect(missing.containsKey('chest'), isFalse);
      expect(find.text('القياسات المطلوبة ناقصة: chest.'), findsOneWidget);
      expect(backend.quotes, hasLength(quoteCount));
      expect(state.totalAmountController.text, '0.00');
    }, backend: backend);
  });

  testWidgets('pants quote binds catalog IDs and shows the full rejection',
      (tester) async {
    final backend = SalesBackend()..usePantsPricing = true;
    await withSalesScreen(tester, (state) async {
      await select(tester, state, 'A');
      state.phoneFocusNode.requestFocus();
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();

      final typeMenu = find.byKey(const ValueKey('sales-piece-type-0'));
      await tester.ensureVisible(typeMenu);
      final menu = tester.widget<DropdownMenu<String>>(typeMenu).menuController!;
      if (!menu.isOpen) menu.open();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'بنطلون'));
      await tester.pumpAndSettle();
      state.fabricCodeControllers[0].text = 'FA0001';

      Future<void> enterMeasurements({required bool withWaist}) async {
        final button = find.byKey(const ValueKey('sales-edit-measurements-0'));
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        final screen = find.byType(MeasurementEntryScreen);
        Navigator.of(tester.element(screen)).pop({
          'الطول': '24',
          if (withWaist) 'الحزام': '22',
          'الأرداف': '26',
          'الركبة': '6',
          'الفتحة': '5',
        });
        await tester.pumpAndSettle();
      }

      await enterMeasurements(withWaist: true);
      const official = [
        {'measurementFieldId': 54, 'value': 24},
        {'measurementFieldId': 55, 'value': 22},
      ];
      expect(backend.quotes.last, containsPair('officialMeasurements', official));
      expect(backend.quotes.last, containsPair('productTypeId', 7));
      expect(backend.quotes.last, containsPair('fabricCode', 'FA0001'));
      expect(backend.quotes.last, containsPair('consumption', 29));
      expect(backend.consumptionRequests.last['measurements'], {
        'length': 24, 'waist': 22, 'hips': 26, 'knee': 6, 'opening': 5,
      });
      expect(state.totalAmountController.text, '2401.33');
      expect(find.text('2401.33'), findsWidgets);

      state.measurementValuesByType['piece_0']['_officialPricingField:55'] = '99';
      final previousConsumptionCalls = backend.consumptionRequests.length;
      await enterMeasurements(withWaist: true);
      expect(backend.quotes.last['officialMeasurements'], official);
      expect(backend.quotes.last['consumption'], 29);
      expect(backend.consumptionRequests, hasLength(previousConsumptionCalls));
      expect(state.totalAmountController.text, '2401.33');
      await enterMeasurements(withWaist: false);
      expect(backend.quotes.last['officialMeasurements'], [official.first]);
      expect(state.measurementValuesByType['piece_0']['_officialPricingField:55'], '99');
      final reason = tester.widget<Text>(find.text(_pantsMissingWaist));
      expect(reason.maxLines, isNull);
      expect(reason.overflow, isNot(TextOverflow.ellipsis));
      expect(find.text('29.00 بوصة'), findsOneWidget);
      expect(state.totalAmountController.text, '0.00');
      expect(backend.orders, isEmpty);
    }, backend: backend);
  });

  test('order item reads full cost from reserved pricing metadata', () {
    final item = OrderItem.fromJson({
      'orderItemId': 1271,
      'orderId': 1579,
      'pieceType': 'قميص',
      'quantity': 1,
      'fabricCode': 'FA0105',
      'fabricType': 'الصحراء',
      'fabricColor': 'كحلي',
      'request1': null,
      'request2': null,
      'specialRequest': null,
      'notes1': null,
      'notes2': null,
      'trackingCode': 'TRK-000060',
      'pieceStatus': 'New',
      'createdDate': '2026-11-01T20:41:42Z',
      'measurementSnapshot': jsonEncode({
        'الطول': '20',
        '_fullCost': 2292.22,
      }),
    });
    expect(item.fullCost, 2292.22);
    expect(item.measurements, {'الطول': '20'});
  });

  testWidgets('adding and cancelling pieces sends typed operations and no DELETE', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await tester.ensureVisible(find.byKey(const ValueKey('sales-add-piece')));
      await tester.tap(find.byKey(const ValueKey('sales-add-piece')));
      await tester.pumpAndSettle();
      state.pieceTypes[1] = 'ثوب';
      state.fabricCodeControllers[1].text = 'FAB';
      state.measurementValuesByType['piece_1'] = {'الطول': '20'};
      await tester.ensureVisible(find.byKey(const ValueKey('sales-remove-piece-0')));
      await tester.tap(find.byKey(const ValueKey('sales-remove-piece-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف'));
      await tester.pumpAndSettle();
      final saving = state.saveOrder();
      await tester.pumpAndSettle();
      await saving;
      final request = backend.editWrites.single;
      expect(request['addedPieces'], hasLength(1));
      expect(request['addedPieces'].single['addOperationId'], isNotEmpty);
      expect(request['addedPieces'].single['productTypeId'], 10);
      expect(request['cancelledPieces'], [
        {'pieceId': 901, 'reason': 'إلغاء القطعة من شاشة تعديل الطلب'}
      ]);
      expect(backend.requests.where((entry) => entry.startsWith('DELETE ')), isEmpty);
      expect(backend.orders, isEmpty);
      expect(state.savedOrderId, 81);
      expect(state.savedOrderNumber, 'ORD-81');
      expect(state.savedCustomerId, 1);
    }, backend: backend, editOrderId: 81);
  });

  testWidgets('double submit during edit sends one apply request', (tester) async {
    final response = Completer<http.Response>();
    final backend = SalesBackend()..editResponse = response;
    await withSalesScreen(tester, (state) async {
      state.deliveryDateController.text = '2027-02-02';
      final saving = state.saveOrder();
      expect(state.saveState, SalesSaveState.updating);
      await state.saveOrder();
      await tester.runAsync(() async => await Future<void>.delayed(Duration.zero));
      expect(backend.editWrites, hasLength(1));
      response.complete(jsonResponse(editSnapshot(version: 'version-2')));
      await tester.pumpAndSettle();
      await saving;
      expect(backend.editWrites, hasLength(1));
      expect(backend.orders, isEmpty);
      expect(state.saveState, SalesSaveState.savedLocked);
    }, backend: backend, editOrderId: 81);
  });

  testWidgets('HTTP 409 keeps edit open and offers snapshot reload', (tester) async {
    final backend = SalesBackend()..editStatusCode = 409;
    await withSalesScreen(tester, (state) async {
      state.deliveryDateController.text = '2027-02-02';
      final saving = state.saveOrder();
      await tester.pumpAndSettle();
      await saving;
      expect(state.saveState, SalesSaveState.savedEdit);
      expect(find.text('تعارض إصدار الطلب. أعد تحميل اللقطة قبل التعديل.'), findsOneWidget);
      expect(find.text('إعادة تحميل'), findsOneWidget);
      expect(backend.orders, isEmpty);
    }, backend: backend, editOrderId: 81);
  });

  testWidgets('switching a populated customer draft requires confirmation',
      (tester) async {
    await withSalesScreen(tester, (state) async {
        await tester.runAsync(() async => await state.searchCustomerByTerm('A'));
      state.notes1Controllers.first.text = 'original note';
        late Future<dynamic> selection;
        await tester.runAsync(() async {
          selection = state.searchCustomerByTerm('B');
          await Future<void>.delayed(Duration.zero);
        });
      await tester.pumpAndSettle();
      expect(find.text('تغيير العميل'), findsOneWidget);
      expect(state.currentCustomerId, 1);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async => await selection);
      expect(state.currentCustomerId, 1);
      expect(
        state.phoneController.text,
        CustomerPhonePrivacy.maskForDisplay('111'),
      );
      expect(state.notes1Controllers.first.text, 'original note');
    });
  });

  testWidgets('empty draft switches customer and replaces official identity', (tester) async {
    await withSalesScreen(tester, (state) async {
      await select(tester, state, 'A');
      await select(tester, state, 'B');
      expect(state.currentCustomerId, 2);
      expect(
        state.phoneController.text,
        CustomerPhonePrivacy.maskForDisplay('222'),
      );
      expect(state.customerCodeController.text, 'B');
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  testWidgets('confirmed switch clears all dependent data and loads B measurements', (tester) async {
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      state.notes1Controllers.first.text = 'A note';
      state.catalogNumberControllers.first.text = 'A catalog';
      state.paidAmountController.text = '5';
      state.discountAmountController.text = '3';
      state.deliveryDateController.text = '2027-01-01';
      await confirmSwitch(tester, state);
      expect(state.currentCustomerId, 2);
      expect(state.pieceTypes, ['']);
      expect(state.notes1Controllers.first.text, isEmpty);
      expect(state.catalogNumberControllers.first.text, isEmpty);
      expect(state.fabricCodeControllers.first.text, isEmpty);
      expect(state.paidAmountController.text, '0.00');
      expect(state.discountAmountController.text, '0.00');
      expect(state.deliveryDateController.text, isEmpty);
      state.pieceTypes[0] = 'ثوب';
      await tester.runAsync(() async => await state.loadMeasurementPreview());
      expect(state.measurementValuesByType['piece_0']['الطول'], '20');
    });
  });

  testWidgets('late A measurements cannot overwrite B', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await select(tester, state, 'A');
      state.pieceTypes[0] = 'ثوب';
      final delayed = Completer<http.Response>();
      backend.nextMeasurement = delayed;
      late Future<dynamic> oldLoad;
      await tester.runAsync(() async {
        oldLoad = state.loadMeasurementPreview();
        await Future<void>.delayed(Duration.zero);
      });
      await confirmSwitch(tester, state);
      state.pieceTypes[0] = 'ثوب';
      await tester.runAsync(() async => await state.loadMeasurementPreview());
      await tester.runAsync(() async {
        delayed.complete(jsonResponse(measurements('99')));
        await oldLoad;
      });
      expect(state.currentCustomerId, 2);
      expect(state.measurementValuesByType['piece_0']['الطول'], '20');
    }, backend: backend);
  });

  testWidgets('late search cannot replace the newer selected customer', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      final delayed = Completer<http.Response>();
      backend.nextSearch = delayed;
      late Future<dynamic> oldSearch;
      await tester.runAsync(() async {
        oldSearch = state.searchCustomerByTerm('A');
        await Future<void>.delayed(Duration.zero);
      });
      await select(tester, state, 'B');
      await tester.runAsync(() async {
        delayed.complete(jsonResponse([customer(false)]));
        await oldSearch;
      });
      expect(state.currentCustomerId, 2);
      expect(
        state.phoneController.text,
        CustomerPhonePrivacy.maskForDisplay('222'),
      );
    }, backend: backend);
  });

  testWidgets('double click during cash lookup sends only one order', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      state.paidAmountController.text = '5';
      final cash = Completer<http.Response>();
      backend.cashLookup = cash;
      final Future<void> saving = state.saveOrder();
      expect(state.saveState, SalesSaveState.saving);
      await state.saveOrder();
      await state.searchCustomerByTerm('B');
      expect(state.currentCustomerId, 1);
      cash.complete(jsonResponse({'cashAccountId': 7}));
        await finishSave(tester, saving);
      expect(backend.orders, hasLength(1));
      expect(state.saveState, SalesSaveState.savedLocked);
    }, backend: backend);
  }, timeout: const Timeout(Duration(seconds: 20)));

  testWidgets('success retains order identity and second save sends zero requests', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      await save(tester, state);
      expect(state.savedOrderId, 81);
      expect(state.savedOrderNumber, 'ORD-81');
      expect(state.savedCustomerId, 1);
      expect(state.savedRequestReference, backend.orders.single['requestReference']);
      expect(state.saveState, SalesSaveState.savedLocked);
      await state.saveOrder();
      await tester.pumpAndSettle();
      expect(backend.orders, hasLength(1));
      expect(find.textContaining('الطلب ORD-81 محفوظ ومقفل'), findsOneWidget);
      expect(find.textContaining('هذا الطلب محفوظ بالفعل برقم ORD-81'), findsOneWidget);
    }, backend: backend);
  });

  testWidgets('success replaces the pending record before statistics or receipt finish', (tester) async {
    final backend = SalesBackend()..statistics = Completer<http.Response>();
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      final Future<void> saving = state.saveOrder();
      await tester.pumpAndSettle();
      expect(find.text('تم حفظ الطلب بنجاح. هل تريد طباعة إيصال الطلب الآن؟'), findsOneWidget);
      expect(state.saveState, SalesSaveState.savedLocked);
      final stored = await readStoredSession(tester);
      expect(stored['orderId'], 81);
      expect(stored['saveState'], 'savedLocked');
      expect(stored, isNot(contains('createPayload')));
      backend.statistics!.complete(jsonResponse({'message': 'Unavailable'}, 503));
      await finishSave(tester, saving);
      expect(state.saveState, SalesSaveState.savedLocked);
    }, backend: backend);
  });

  testWidgets('authoritative rejection unlocks the draft and keeps its reference', (tester) async {
    final backend = SalesBackend()..rejectNextCreate = true;
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      await save(tester, state);
      expect(state.saveState, SalesSaveState.createRejected);
      expect(find.text('تعذر حفظ الطلب — إعادة المحاولة'), findsOneWidget);
      expect(find.text('الطلب مرفوض قبل الحفظ.'), findsOneWidget);
      final stored = await readStoredSession(tester);
      expect(stored['createPayload'], isNull);
      expect(stored['saveState'], 'createRejected');
      expect(backend.statusReferences, isEmpty);
      expect(backend.committedOrders, isEmpty);
      await save(tester, state);
      expect(backend.orders.last['requestReference'], backend.orders.first['requestReference']);
      expect(backend.committedOrders, hasLength(1));
    }, backend: backend);
  });

  testWidgets('saved edit mode preserves the existing order without creating duplicates', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      expect(state.saveState, SalesSaveState.savedEdit);
      expect(state.savedOrderId, 81);
      expect(state.savedOrderNumber, 'ORD-81');
      expect(state.currentCustomerId, 1);
      expect(backend.requests, contains('GET /orders/81/tailoring-edit'));
      state.deliveryDateController.text = '2027-02-02';
      state.notes1Controllers[0].text = 'طلب معدل';
      final saving = state.saveOrder();
      expect(state.saveState, SalesSaveState.updating);
      await tester.pumpAndSettle();
      await saving;
      expect(backend.editWrites, hasLength(1));
      expect(backend.editWrites.single['expectedVersion'], 'version-1');
      expect(backend.editWrites.single['editOperationId'], isNotEmpty);
      expect(backend.requests, contains('POST /orders/81/tailoring-edit'));
      expect(backend.orders, isEmpty);
      expect(backend.editWrites.single.keys, containsAll([
        'editOperationId',
        'expectedVersion',
        'details',
        'changedPieces',
        'addedPieces',
        'cancelledPieces',
      ]));
      expect(backend.editWrites.single['changedPieces'], [
        {
          'pieceId': 901,
          'patch': {'request1': 'طلب معدل'},
        }
      ]);
      expect(state.saveState, SalesSaveState.savedLocked);
      expect(state.savedOrderId, 81);
      expect(state.savedOrderNumber, 'ORD-81');
      expect(state.savedCustomerId, 1);
      expect(find.text('تم تحديث الطلب ORD-81 بنجاح.'), findsOneWidget);
      expect(backend.requests.where((request) => request == 'POST /orders'), isEmpty);
    }, backend: backend, editOrderId: 81);
  });

  testWidgets('removing an unsaved draft piece is local only', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await tester.tap(find.byKey(const ValueKey('sales-add-piece')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('sales-remove-piece-1')));
      await tester.tap(find.byKey(const ValueKey('sales-remove-piece-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف'));
      await tester.pumpAndSettle();
      await state.saveOrder();
      await tester.pumpAndSettle();
      expect(backend.editWrites, isEmpty);
      expect(backend.requests.where((request) => request.startsWith('POST /orders')), isEmpty);
      expect(backend.requests.where((request) => request.startsWith('DELETE ')), isEmpty);
      expect(state.piecesCount, 1);
      expect(state.saveState, SalesSaveState.savedLocked);
    }, backend: backend, editOrderId: 81);
  });

  testWidgets('customer and measurements follow snapshot edit capabilities', (tester) async {
    final backend = SalesBackend()
      ..editCanEditDetails = false
      ..editCanEditMeasurements = false
      ..editCanCancel = false;
    await withSalesScreen(tester, (state) async {
      await state.searchCustomerByTerm('B');
      expect(state.currentCustomerId, 1);
        final phoneField = tester.widgetList<TextField>(find.byType(TextField))
          .firstWhere((field) => field.controller == state.phoneController);
      expect(phoneField.readOnly, isTrue);
      final measurementButton = tester.widget<FilledButton>(
          find.byKey(const ValueKey('sales-edit-measurements-0')));
      expect(measurementButton.onPressed, isNull);
      final cancelButton = tester.widget<IconButton>(
          find.byKey(const ValueKey('sales-remove-piece-0')));
      expect(cancelButton.onPressed, isNull);
      final requestField = tester.widgetList<TextField>(find.byType(TextField))
          .firstWhere((field) => field.controller == state.notes1Controllers[0]);
      expect(requestField.readOnly, isTrue);
    }, backend: backend, editOrderId: 81);
  });

  testWidgets('retry reuses the same EditOperationId and exact payload', (tester) async {
    final backend = SalesBackend()..failNextEdit = true;
    await withSalesScreen(tester, (state) async {
      state.deliveryDateController.text = '2027-02-02';
      await state.saveOrder();
      expect(state.saveState, SalesSaveState.savedEdit);
      expect(backend.editWrites, hasLength(1));
      final firstPayload = Map<String, dynamic>.from(backend.editWrites.single);
      await state.saveOrder();
      expect(backend.editWrites, hasLength(2));
      expect(backend.editWrites[1], firstPayload);
      expect(backend.editWrites[1]['editOperationId'], firstPayload['editOperationId']);
      expect(state.saveState, SalesSaveState.savedLocked);
      expect(backend.orders, isEmpty);
    }, backend: backend, editOrderId: 81);
  });

  testWidgets('reopening an edited order loads SavedEdit and never creates it', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await state.saveOrder();
      expect(state.saveState, SalesSaveState.savedLocked);
      final reopened = await reopen(tester, editOrderId: 81);
      expect(reopened.saveState, SalesSaveState.savedEdit);
      expect(reopened.savedOrderId, 81);
      expect(reopened.savedOrderNumber, 'ORD-81');
      await reopened.saveOrder();
      expect(backend.requests.where((request) => request == 'GET /orders/81/tailoring-edit'), hasLength(2));
      expect(backend.orders, isEmpty);
      expect(backend.editWrites, isEmpty);
    }, backend: backend, editOrderId: 81);
  });

  testWidgets('order details edit button opens the official SavedEdit route', (tester) async {
    final backend = SalesBackend();
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = MockClient(backend.respond);
    await http.runWithClient(() async {
      await tester.pumpWidget(
          const MaterialApp(home: OrderDetailsContent(orderId: 81)));
      await tester.pumpAndSettle();
      expect(find.text('تعديل الطلب'), findsOneWidget);
      await tester.tap(find.text('تعديل الطلب'));
      await tester.pumpAndSettle();
      expect(find.byType(SalesScreen), findsOneWidget);
      final dynamic state = tester.state(find.byType(SalesScreen));
      expect(state.saveState, SalesSaveState.savedEdit);
      expect(state.savedOrderId, 81);
      expect(state.savedOrderNumber, 'ORD-81');
      expect(backend.requests, contains('GET /orders/81/tailoring-edit'));
      expect(backend.orders, isEmpty);
      expect(backend.requests.where((request) => request == 'POST /orders'), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);
  });

  testWidgets('saved order blocks customer and piece editing and new order resets it', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      await save(tester, state);
      await tester.pumpAndSettle();
      await state.searchCustomerByTerm('B');
      expect(state.currentCustomerId, 1);
      final fields = tester.widget<AbsorbPointer>(find.byKey(const ValueKey('sales-draft-fields')));
      expect(fields.absorbing, isTrue);
      final add = tester.widget<FilledButton>(find.byKey(const ValueKey('sales-add-piece')));
      expect(add.onPressed, isNull);
      await tester.tap(find.text('طلب جديد').first);
      await tester.pumpAndSettle();
      expect(state.saveState, SalesSaveState.draft);
      expect(state.savedOrderId, isNull);
      expect(state.savedOrderNumber, isNull);
      expect(state.savedCustomerId, isNull);
      expect(state.savedRequestReference, isNull);
      expect(state.currentCustomerId, 0);
      expect(state.pieceTypes, ['']);
        expect(state.measurementValuesByType.values.every(
          (Map<String, String> values) => values.isEmpty), isTrue);
      expect(state.phoneController.text, isEmpty);
      expect(state.totalAmountController.text, '0.00');
      expect(backend.orders, hasLength(1));
    }, backend: backend);
  });

  testWidgets('reopening saved screen starts clean and cannot create it again', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      await save(tester, state);
      final reopened = await reopen(tester);
      expect(reopened.currentCustomerId, 0);
      expect(reopened.pieceTypes, ['']);
      expect(reopened.saveState, SalesSaveState.draft);
      await reopened.saveOrder();
      expect(backend.orders, hasLength(1));
    }, backend: backend);
  });

  for (final lostResponse in [false, true]) {
    testWidgets('retry retains persisted reference and exact payload lostResponse=$lostResponse', (tester) async {
      final backend = SalesBackend()..failNextOrder = true..loseResponse = lostResponse;
      await withSalesScreen(tester, (state) async {
        await prepareOrder(tester, state);
        await save(tester, state);
        expect(state.saveState, SalesSaveState.verifying);
        await state.saveOrder();
        expect(backend.orders, hasLength(1));
        expect(backend.statusReferences, hasLength(1));
        final stored = await readStoredSession(tester);
        expect(stored['requestReference'], backend.orders.single['requestReference']);
        expect(stored['saveState'], 'pendingVerification');
        expect(stored['createMayHaveBeenSent'], true);
        expect(stored['createResultReceived'], false);
        expect(stored['createPayload'], backend.orders.single);
        final reopened = await reopen(tester);
        await finishVerification(tester);
        expect(reopened.saveState, SalesSaveState.pendingVerification);
        expect(find.text('بانتظار التحقق من حفظ الطلب'), findsOneWidget);
        final fields = tester.widget<AbsorbPointer>(find.byKey(const ValueKey('sales-draft-fields')));
        expect(fields.absorbing, isTrue);
        await reopened.searchCustomerByTerm('B');
        expect(reopened.currentCustomerId, 1);
        expect(backend.orders, hasLength(1));
        await save(tester, reopened);
        expect(backend.orders, hasLength(2));
        expect(backend.orders[1], backend.orders[0]);
        expect(backend.committedOrders, hasLength(1));
        expect(reopened.saveState, SalesSaveState.savedLocked);
      }, backend: backend);
    });
  }

  testWidgets('reconnect resolves a committed order after an initial miss without posting', (tester) async {
    final signals = StreamController<List<ConnectivityResult>>.broadcast();
    addTearDown(signals.close);
    final backend = SalesBackend()..commitThenLoseResponse = true..statusOffline = true;
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      await save(tester, state);
      await finishVerification(tester);
      expect(state.saveState, SalesSaveState.pendingVerification);
      expect(backend.statusReferences, hasLength(3));
      expect(backend.orders, hasLength(1));
      backend.statusOffline = false;
      backend.statusMisses = 1;
      signals.add([ConnectivityResult.wifi]);
      await tester.pump();
      await tester.pump();
      expect(state.saveState, SalesSaveState.verifying);
      expect(backend.orders, hasLength(1));
      expect(backend.statusReferences, hasLength(4));
      expect(find.text('جارٍ التحقق من حفظ الطلب'), findsOneWidget);
      await finishVerification(tester);
      expect(state.saveState, SalesSaveState.savedLocked);
      expect(state.savedOrderId, 81);
      expect(backend.statusReferences, everyElement(backend.orders.single['requestReference']));
      expect(backend.statusReferences, hasLength(5));
      expect(backend.orders, hasLength(1));
      expect(backend.committedOrders, hasLength(1));
      expect((await readStoredSession(tester))['saveState'], 'savedLocked');
      expect(find.text('تم حفظ الطلب بنجاح. هل تريد طباعة إيصال الطلب الآن؟'), findsNothing);
    }, backend: backend, connectivityChanges: signals.stream);
  });

  testWidgets('reopening automatically checks a committed order using the stored reference', (tester) async {
    final backend = SalesBackend()..commitThenLoseResponse = true..statusOffline = true;
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      await save(tester, state);
      backend.statusOffline = false;
      final reopened = await reopen(tester);
      expect(reopened.saveState, SalesSaveState.savedLocked);
      expect(reopened.savedCustomerId, 1);
      expect(reopened.savedRequestReference, backend.orders.single['requestReference']);
      expect(backend.statusReferences, everyElement(reopened.savedRequestReference));
      expect(backend.committedOrders, hasLength(1));
    }, backend: backend);
  });

  testWidgets('explicit new order uses a different reference', (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      await prepareOrder(tester, state);
      await save(tester, state);
      await tester.pumpAndSettle();
      await tester.tap(find.text('طلب جديد').first);
      await tester.pumpAndSettle();
      await prepareOrder(tester, state, customerTerm: 'B');
      await save(tester, state);
      expect(backend.orders, hasLength(2));
      expect(backend.orders.last['customerId'], 2);
      expect(backend.orders[1]['requestReference'], isNot(backend.orders[0]['requestReference']));
    }, backend: backend);
  });

  testWidgets('deleting piece rebinds measurements catalog and all parallel controllers', (tester) async {
    await withSalesScreen(tester, (state) async {
      await select(tester, state, 'A');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('sales-add-piece')));
      await tester.tap(find.byKey(const ValueKey('sales-add-piece')));
      await tester.pumpAndSettle();
      state.measurementValuesByType['piece_0'] = <String, String>{'الطول': '10'};
      state.measurementValuesByType['piece_1'] = <String, String>{'الطول': '20'};
      state.catalogNumberControllers[0].text = 'first';
      state.catalogNumberControllers[1].text = 'second';
      state.availableInchesControllers[1].text = '200';
      state.notes1Controllers[1].text = 'second note';
      await tester.ensureVisible(find.byKey(const ValueKey('sales-remove-piece-0')));
      await tester.tap(find.byKey(const ValueKey('sales-remove-piece-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف'));
      await tester.pumpAndSettle();
      expect(state.piecesCount, 1);
      expect(state.measurementValuesByType, {'piece_0': {'الطول': '20'}});
      expect(state.catalogNumberControllers.single.text, 'second');
      expect(state.availableInchesControllers.single.text, '200');
      expect(state.notes1Controllers.single.text, 'second note');
    });
  });

  testWidgets('keyboard flow selects piece type confirms once and starts new order',
      (tester) async {
    final backend = SalesBackend();
    await withSalesScreen(tester, (state) async {
      state.phoneController.text = '111';
      state.phoneFocusNode.requestFocus();
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expectKeyFocused(tester, const ValueKey('sales-piece-type-0'));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(state.pieceTypes.single, 'ثوب');
      expectKeyFocused(
          tester, const ValueKey('sales-edit-measurements-0'));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final measurementScreen = find.byType(MeasurementEntryScreen);
      expect(measurementScreen, findsOneWidget);
      final firstMeasurement = tester.widget<EditableText>(find.descendant(
        of: measurementScreen,
        matching: find.byType(EditableText),
      ).first);
      expect(firstMeasurement.focusNode.hasPrimaryFocus, isTrue);
      Navigator.of(tester.element(measurementScreen)).pop(
        {'الطول': '20'},
      );
      await tester.pumpAndSettle();
      expectKeyFocused(tester, const ValueKey('sales-piece-0-notes1'));

      await tester.enterText(
          find.byKey(const ValueKey('sales-piece-0-fabricCode')), 'FAB');
      await tester.pump(const Duration(milliseconds: 350));
      tester
          .widget<TextField>(
              find.byKey(const ValueKey('sales-piece-0-notes1')))
          .focusNode!
          .requestFocus();
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expectKeyFocused(tester, const ValueKey('sales-piece-0-notes2'));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expectKeyFocused(tester,
          const ValueKey('sales-piece-0-specialRequests'));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expectKeyFocused(
          tester, const ValueKey('sales-field-عدد أيام الاستلام'));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expectKeyFocused(
          tester, const ValueKey('sales-field-تاريخ الاستلام YYYY-MM-DD'));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expectKeyFocused(tester, const ValueKey('sales-save-order'));

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('تأكيد حفظ الطلب'), findsOneWidget);
      expectKeyFocused(tester, const ValueKey('sales-confirm-yes'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(backend.orders, hasLength(1));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expectKeyFocused(tester, const ValueKey('sales-new-order'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expectKeyFocused(tester, const ValueKey('sales-field-رقم الهاتف'));
    }, backend: backend);
  });

  testWidgets('keyboard flow advances across active pieces', (tester) async {
    await withSalesScreen(tester, (state) async {
      await select(tester, state, 'A');
      state.pieceTypes[0] = 'ثوب';
      await tester.ensureVisible(find.byKey(const ValueKey('sales-add-piece')));
      await tester.tap(find.byKey(const ValueKey('sales-add-piece')));
      await tester.pumpAndSettle();
        expectKeyFocused(tester, const ValueKey('sales-piece-type-1'));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      state.fabricCodeControllers[0].text = 'FAB-1';
      state.fabricCodeControllers[1].text = 'FAB-2';
      expectKeyFocused(
          tester, const ValueKey('sales-edit-measurements-1'));

      tester
          .widget<TextField>(
              find.byKey(const ValueKey('sales-piece-0-specialRequests')))
          .focusNode!
          .requestFocus();
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expectKeyFocused(tester, const ValueKey('sales-piece-type-1'));

      tester
          .widget<TextField>(
              find.byKey(const ValueKey('sales-piece-1-specialRequests')))
          .focusNode!
          .requestFocus();
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expectKeyFocused(
          tester, const ValueKey('sales-field-عدد أيام الاستلام'));
    });
  });

  testWidgets(
      'legacy Kot and Shirt measurements bind official IDs, guard partial totals, and block unpriced save',
      (tester) async {
    final backend = SalesBackend()..useKotAndShirtScenario = true;
    await withSalesScreen(tester, (state) async {
      await select(tester, state, 'A');
      final type0 = find.byKey(const ValueKey('sales-piece-type-0'));
      await tester.ensureVisible(type0);
      final menu0 = tester.widget<DropdownMenu<String>>(type0).menuController!;
      if (!menu0.isOpen) menu0.open();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'كوت'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('sales-piece-0-fabricCode')), 'FA0001');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(backend.quotes.last['productTypeId'], 3);
      expect(backend.quotes.last['officialMeasurements'], [
        {'measurementFieldId': 29, 'value': 18},
        {'measurementFieldId': 32, 'value': 28},
      ]);
      expect(state.totalAmountController.text, '9240.00');

      await tester.ensureVisible(find.byKey(const ValueKey('sales-add-piece')));
      await tester.tap(find.byKey(const ValueKey('sales-add-piece')));
      await tester.pumpAndSettle();

      expect(state.totalAmountController.text, '0.00');
      expect(
        find.text('الإجمالي غير مكتمل: توجد قطعة غير مسعرة'),
        findsOneWidget,
      );
      final saveButtonBeforeSecondPiece = tester.widget<FilledButton>(
        find.byKey(const ValueKey('sales-save-order')),
      );
      expect(saveButtonBeforeSecondPiece.onPressed, isNull);

      final type1 = find.byKey(const ValueKey('sales-piece-type-1'));
      await tester.ensureVisible(type1);
      final menu1 = tester.widget<DropdownMenu<String>>(type1).menuController!;
      if (!menu1.isOpen) menu1.open();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'قميص').last);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('sales-piece-1-fabricCode')), 'FA0003');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(backend.quotes.last['productTypeId'], 4);
      expect(backend.quotes.last['officialMeasurements'], [
        {'measurementFieldId': 36, 'value': 18},
        {'measurementFieldId': 39, 'value': 28},
      ]);
      expect(state.totalAmountController.text, '11881.50');
      expect(
        find.text('الإجمالي غير مكتمل: توجد قطعة غير مسعرة'),
        findsNothing,
      );

      final button0 = find.byKey(const ValueKey('sales-edit-measurements-0'));
      await tester.ensureVisible(button0);
      await tester.tap(button0);
      await tester.pumpAndSettle();
      final measurementScreen = find.byType(MeasurementEntryScreen);
      expect(measurementScreen, findsOneWidget);
      final initialValues = tester
          .widget<MeasurementEntryScreen>(measurementScreen)
          .initialValues;
      Navigator.of(tester.element(measurementScreen)).pop(
        Map<String, String>.of(initialValues),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(state.totalAmountController.text, '11881.50');

      state.measurementValuesByType['piece_0']!.remove('وسع الصدر');
      state.measurementValuesByType['piece_0']!
          .remove('_officialPricingField:32');
      await tester.enterText(
          find.byKey(const ValueKey('sales-piece-0-fabricCode')), 'FA0003');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(state.totalAmountController.text, '0.00');
      expect(state.totalAmountController.text, isNot('2641.50'));
      expect(
        find.text('الإجمالي غير مكتمل: توجد قطعة غير مسعرة'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('sales-save-order')))
            .onPressed,
        isNull,
      );
      await state.saveOrder();
      await tester.pumpAndSettle();
      expect(backend.orders, isEmpty);

      state.measurementValuesByType['piece_0']!['وسع الصدر'] = '28';
      await tester.enterText(
          find.byKey(const ValueKey('sales-piece-0-fabricCode')), 'FA0001');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(state.totalAmountController.text, '11881.50');
      expect(
        find.text('الإجمالي غير مكتمل: توجد قطعة غير مسعرة'),
        findsNothing,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('sales-save-order')))
            .onPressed,
        isNotNull,
      );
    }, backend: backend);
  });

  testWidgets(
      'restored session and background catalog refresh reprice without reselecting piece type',
      (tester) async {
    final backend = SalesBackend()
      ..useKotAndShirtScenario = true
      ..snapshotVersion = 'kot-shirt-v1';
    FlutterSecureStorage.setMockInitialValues({
      sessionKey: jsonEncode({
        'schemaVersion': 2,
        'number': 1,
        'customerId': 1,
        'customerFound': true,
        'customerName': 'Customer A',
        'customerCode': 'A',
        'phone': '111',
        'referrer': '',
        'relationship': '',
        'total': '0.00',
        'paid': '0.00',
        'discount': '0.00',
        'remaining': '0.00',
        'deliveryDate': '',
        'pieceTypes': ['كوت', 'قميص'],
        'quantities': ['1', '1'],
        'fabricCodes': ['FA0001', 'FA0003'],
        'fabricTypes': ['اسود هندي', 'ابيض'],
        'fabricColors': ['أسود', 'سكري'],
        'catalogNumbers': ['CAT0001', 'CAT0003'],
        'availableInches': ['100', '100'],
        'notes1': ['', ''],
        'notes2': ['', ''],
        'specialRequests': ['', ''],
        'measurements': {
          'piece_0': {
            'الطول': '18',
            'الكتف': '13',
            'اليد': '16',
            'وسع الصدر': '28',
            'وسع البطن': '27',
            'فتحة اليد': '4',
            'وسع المرفق': '4.5',
          },
          'piece_1': {
            'الطول': '18',
            'الكتف': '13',
            'اليد': '15',
            'وسع الصدر': '28',
            'وسع البطن': '26',
            'الرقبة': '11',
          },
        },
      }),
    });

    await withSalesScreen(tester, (state) async {
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(state.totalAmountController.text, '11881.50');
      expect(
        find.text('الإجمالي غير مكتمل: توجد قطعة غير مسعرة'),
        findsNothing,
      );

      backend.snapshotVersion = 'kot-shirt-v2';
      final delayedQuote = Completer<http.Response>();
      backend.nextQuoteResponse = delayedQuote;
      late Future<void> stalePricing;
      await tester.runAsync(() async {
        stalePricing = state.loadMeasurementPreview(pieceIndex: 0);
      });
      await tester.pump(const Duration(milliseconds: 350));

      backend.nextQuoteResponse = null;
      await tester.enterText(
          find.byKey(const ValueKey('sales-piece-0-fabricCode')), 'FA0001');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(state.totalAmountController.text, '11881.50');

      await tester.runAsync(() async {
        delayedQuote.complete(jsonResponse({
          'isReady': false,
          'reasons': ['القياس الرسمي المطلوب للمجموعة 2 مفقود أو غير صالح أو مكرر.'],
        }));
        await stalePricing;
      });
      await tester.pumpAndSettle();
      expect(state.totalAmountController.text, '11881.50');
    }, backend: backend);
  });
}

final sessionKey =
    EnvironmentConfig.storageKey('sales_active_session_v1');

void expectKeyFocused(WidgetTester tester, Key key) {
  final widget = tester.widget(find.byKey(key));
  if (widget is DropdownMenu || widget is TextFormField) {
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        (key as ValueKey<String>).value);
    return;
  }
  final dynamic focusableWidget = widget;
  final FocusNode? focusNode = focusableWidget.focusNode as FocusNode?;
  if (focusNode != null) {
    expect(focusNode.hasFocus, isTrue,
        reason: 'Expected primary focus on $key, got ${FocusManager.instance.primaryFocus?.debugLabel}.');
    return;
  }
  var matched = false;
  final primaryContext = FocusManager.instance.primaryFocus?.context;
  if (primaryContext is Element) {
    primaryContext.visitAncestorElements((element) {
      if (element.widget.key == key) {
        matched = true;
        return false;
      }
      return true;
    });
  }
  expect(matched, isTrue,
      reason: 'Expected primary focus below $key, got ${FocusManager.instance.primaryFocus?.debugLabel}.');
}

Future<void> save(WidgetTester tester, dynamic state) async {
  await finishSave(tester, state.saveOrder());
}

Future<void> finishSave(WidgetTester tester, Future<void> saving) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
  final receiptPrompt = find.text('تم حفظ الطلب بنجاح. هل تريد طباعة إيصال الطلب الآن؟');
  if (receiptPrompt.evaluate().isNotEmpty) {
    Navigator.of(tester.element(receiptPrompt)).pop(false);
    await tester.pumpAndSettle();
  }
  await saving;
}

Future<void> select(WidgetTester tester, dynamic state, String term) async {
  await tester.runAsync(() async => await state.searchCustomerByTerm(term));
  await tester.pumpAndSettle();
}

Future<void> prepareOrder(WidgetTester tester, dynamic state, {String customerTerm = 'A'}) async {
  await select(tester, state, customerTerm);
  state.pieceTypes[0] = 'ثوب';
  state.fabricCodeControllers[0].text = 'FAB';
  await tester.runAsync(() async => await state.loadMeasurementPreview());
  await tester.pumpAndSettle();
}

Future<void> confirmSwitch(WidgetTester tester, dynamic state) async {
  late Future<dynamic> selection;
  await tester.runAsync(() async {
    selection = state.searchCustomerByTerm('B');
    await Future<void>.delayed(Duration.zero);
  });
  await tester.pumpAndSettle();
  expect(find.text('تغيير العميل'), findsOneWidget);
  await tester.tap(find.text('متابعة'));
  await tester.pumpAndSettle();
  await tester.runAsync(() async => await selection);
}

Future<dynamic> reopen(WidgetTester tester, {int? editOrderId}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.runAsync(() async => await Future<void>.delayed(Duration.zero));
  await tester.pumpWidget(MaterialApp(home: SalesScreen(editOrderId: editOrderId, connectivityChanges: const Stream.empty())));
  await tester.pumpAndSettle();
  return tester.state(find.byType(SalesScreen));
}

Future<Map<String, dynamic>> readStoredSession(WidgetTester tester) async {
  final stored = await tester.runAsync(() => const FlutterSecureStorage().read(key: sessionKey));
  return jsonDecode(stored!) as Map<String, dynamic>;
}

Future<void> finishVerification(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 650));
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}

Map<String, dynamic> customer(bool second) => {
  'customerId': second ? 2 : 1,
  'customerCode': second ? 'B' : 'A',
  'customerName': second ? 'Customer B' : 'Customer A',
  'phoneNumber': second ? '222' : '111',
};

List<Map<String, dynamic>> measurements(String value) => [
  {'pieceType': 'ثوب', 'measurementName': 'الطول', 'measurementValue': value},
];

http.Response jsonResponse(Object data, [int status = 200]) =>
  http.Response.bytes(utf8.encode(jsonEncode(data)), status,
        headers: {'content-type': 'application/json; charset=utf-8'});

const _pantsMissingWaist = 'القياس الرسمي المطلوب للمجموعة 2 مفقود أو غير صالح أو مكرر.';

const _pantsFields = [
  (54, 'length', 'الطول'),
  (55, 'waist', 'الحزام'),
  (56, 'hips', 'الأرداف'),
  (58, 'knee', 'الركبة'),
  (59, 'opening', 'الفتحة'),
];

class SalesBackend {
  String fabricPrefix = 'FA';
  final orders = <Map<String, dynamic>>[];
  final committedOrders = <String, Map<String, dynamic>>{};
  final statusReferences = <String>[];
  final requests = <String>[];
  final quotes = <Map<String, dynamic>>[];
  final consumptionRequests = <Map<String, dynamic>>[];
  bool useOfficialPricingField = false;
  bool usePantsPricing = false;
  bool useKotAndShirtScenario = false;
  bool useQatariConsumption = false;
  bool missingCostRule = false;
  String? pricingFieldsError;
  String snapshotVersion = 'test';
  Completer<http.Response>? nextQuoteResponse;
  Completer<http.Response>? nextPricingFields;
  bool rejectNextQuote = false;
  Completer<http.Response>? nextMeasurement;
  Completer<http.Response>? nextSearch;
  Completer<http.Response>? cashLookup;
  bool failNextOrder = false;
  bool loseResponse = false;
  bool rejectNextCreate = false;
  bool commitThenLoseResponse = false;
  bool statusOffline = false;
  int statusMisses = 0;
  Completer<http.Response>? statistics;
  int editStatusCode = 200;
  Completer<http.Response>? editResponse;
  bool failNextEdit = false;
  bool editCanEditDetails = true;
  bool editCanEditMeasurements = true;
  bool editCanCancel = true;
  final editWrites = <Map<String, dynamic>>[];

  Future<http.Response> respond(http.Request request) async {
    final path = request.url.path;
    requests.add('${request.method} $path');
    if (path == '/settings/code-prefixes/FabricCodePrefix') {
      return jsonResponse({'key': 'FabricCodePrefix', 'currentValue': fabricPrefix});
    }
    if (path == '/inventory/fabrics') {
      return jsonResponse([
        {'fabricCode': '${fabricPrefix}00012', 'fabricType': 'قطن',
          'fabricColor': 'أبيض', 'catalogNumber': 'CAT-12', 'availableInches': 100},
      ]);
    }
    if (path == '/orders/81' && request.method == 'GET') {
      return jsonResponse({
        'orderId': 81,
        'orderNumber': 'ORD-81',
        'customerId': 1,
        'orderDate': '2027-01-01T00:00:00Z',
        'deliveryDate': '2027-01-10T00:00:00Z',
        'totalAmount': 36.0,
        'discountAmount': 0.0,
        'paidAmount': 5.0,
        'remainingAmount': 31.0,
        'urgencyStatus': 'Normal',
        'orderStatus': 'New',
        'notes': null,
        'createdDate': '2027-01-01T00:00:00Z',
        'updatedDate': null,
        'cancellationReason': null,
        'cancelledAt': null,
        'cancelledBy': null,
        'saleCategory': 'TailoringOrder',
        'revenueRecognized': false,
        'revenueRecognizedAt': null,
        'revenueReversalCreated': false,
        'revenueReversalCreatedAt': null,
      });
    }
    if (path == '/customers/1' && request.method == 'GET') {
      return jsonResponse({
        'customerId': 1,
        'customerCode': 'A',
        'customerName': 'Customer A',
        'phoneNumber': '111',
      });
    }
    if (path == '/orders/81/items' ||
        path == '/orders/81/pieces' ||
        path == '/orders/81/fabrics' ||
        path == '/orders/81/payments' ||
        path == '/finance/transactions' ||
        path == '/customers/1/ledger') {
      return jsonResponse(const []);
    }
    if (path == '/orders/81/tailoring-edit') {
      if (request.method == 'GET') {
        return jsonResponse(editSnapshot(
          canEditDetails: editCanEditDetails,
          canEditMeasurements: editCanEditMeasurements,
          canCancel: editCanCancel,
        ));
      }
      editWrites.add(jsonDecode(request.body) as Map<String, dynamic>);
      if (rejectNextQuote) return rejectStaleQuote();
      if (failNextEdit) {
        failNextEdit = false;
        throw http.ClientException('Response lost');
      }
      final delayed = editResponse;
      editResponse = null;
      if (delayed != null) return delayed.future;
      if (editStatusCode != 200) {
        return jsonResponse({'message': 'Version conflict'}, editStatusCode);
      }
      return jsonResponse(editSnapshot(version: 'version-2'));
    }
    if (path == '/orders/create-status' && request.method == 'GET') {
      final reference = request.url.queryParameters['requestReference']!;
      statusReferences.add(reference);
      if (statusOffline) throw http.ClientException('Offline');
      if (statusMisses > 0) {
        statusMisses--;
        return jsonResponse({}, 404);
      }
      final stored = committedOrders[reference];
      return stored == null ? jsonResponse({}, 404) : jsonResponse({...stored, 'status': 'Found'});
    }
    if (path == '/orders' && request.method == 'GET') {
      final response = statistics;
      return response == null ? jsonResponse([]) : await response.future;
    }
    if (path == '/orders' && request.method == 'POST') {
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      orders.add(payload);
      if (rejectNextQuote) return rejectStaleQuote();
      if (rejectNextCreate) {
        rejectNextCreate = false;
        return jsonResponse({'code': 'OrderCreateRejected', 'message': 'الطلب مرفوض قبل الحفظ.'}, 400);
      }
      if (failNextOrder) {
        failNextOrder = false;
        if (loseResponse) throw http.ClientException('Response lost');
        return jsonResponse({'message': 'تعذر الحفظ'}, 503);
      }
      final reference = payload['requestReference'] as String;
      final saved = committedOrders.putIfAbsent(reference, () => {
        'orderId': 81 + committedOrders.length,
        'orderNumber': 'ORD-${81 + committedOrders.length}',
        'customerId': payload['customerId'],
        'saleCategory': payload['saleCategory'],
        'requestReference': reference,
      });
      if (commitThenLoseResponse) {
        commitThenLoseResponse = false;
        throw http.ClientException('Response lost after commit');
      }
      return jsonResponse(saved, 201);
    }
    if (path == '/customers/search') {
      final delayed = nextSearch;
      nextSearch = null;
      if (delayed != null) return delayed.future;
      return jsonResponse([customer(request.url.queryParameters['term'] == 'B')]);
    }
    if (path.endsWith('/measurements')) {
      final delayed = nextMeasurement;
      nextMeasurement = null;
      if (delayed != null) return delayed.future;
      if (useKotAndShirtScenario) {
        return jsonResponse([
          {'pieceType': 'كوت', 'measurementName': 'الطول', 'measurementValue': '18'},
          {'pieceType': 'كوت', 'measurementName': 'الكتف', 'measurementValue': '13'},
          {'pieceType': 'كوت', 'measurementName': 'اليد', 'measurementValue': '16'},
          {'pieceType': 'كوت', 'measurementName': 'وسع الصدر', 'measurementValue': '28'},
          {'pieceType': 'كوت', 'measurementName': 'وسع البطن', 'measurementValue': '27'},
          {'pieceType': 'كوت', 'measurementName': 'فتحة اليد', 'measurementValue': '4'},
          {'pieceType': 'كوت', 'measurementName': 'وسع المرفق', 'measurementValue': '4.5'},
          {'pieceType': 'قميص', 'measurementName': 'الطول', 'measurementValue': '18'},
          {'pieceType': 'قميص', 'measurementName': 'الكتف', 'measurementValue': '13'},
          {'pieceType': 'قميص', 'measurementName': 'اليد', 'measurementValue': '15'},
          {'pieceType': 'قميص', 'measurementName': 'وسع الصدر', 'measurementValue': '28'},
          {'pieceType': 'قميص', 'measurementName': 'وسع البطن', 'measurementValue': '26'},
          {'pieceType': 'قميص', 'measurementName': 'الرقبة', 'measurementValue': '11'},
        ]);
      }
      return jsonResponse(measurements(path.contains('/2/') ? '20' : '10'));
    }
    if (path == '/consumption-rules/evaluate') {
      final input = jsonDecode(request.body) as Map<String, dynamic>;
      consumptionRequests.add(input);
      if (useQatariConsumption && input['productTypeId'] == 1) {
        final values = input['measurements'] as Map;
        if (!values.containsKey('chest')) {
          return jsonResponse({'message': 'القياسات المطلوبة ناقصة: chest.'}, 409);
        }
        if (!values.containsKey('length') || !values.containsKey('sleeve')) {
          return jsonResponse({'message': 'القياسات المطلوبة ناقصة للمعادلة.'}, 409);
        }
        return jsonResponse({
          'value': (values['length'] as num) + (values['sleeve'] as num) + 10,
          'unit': 'Inch',
        });
      }
      if (useKotAndShirtScenario) {
        final measurementsInput =
            Map<String, dynamic>.from(input['measurements'] as Map? ?? const {});
        final hasChest = measurementsInput.containsKey('chest');
        if (!hasChest) {
          return jsonResponse({'message': 'القياسات المطلوبة ناقصة: chest.'}, 400);
        }
        return jsonResponse({
          'value': input['productTypeId'] == 3 ? 44 : 37,
          'unit': 'Inch',
        });
      }
      if (usePantsPricing && input['productTypeId'] == 7) {
        return jsonResponse({'value': 29, 'unit': 'بوصة'});
      }
      return jsonResponse({'value': 36, 'unit': 'Inch'});
    }
    if (path.startsWith('/pricing-engine/tailoring-measurements/')) {
      final delayedFields = nextPricingFields;
      nextPricingFields = null;
      if (delayedFields != null) return delayedFields.future;
      if (pricingFieldsError != null) {
        return jsonResponse({'message': pricingFieldsError}, 400);
      }
      if (useKotAndShirtScenario && path.endsWith('/3')) {
        return jsonResponse([
          {'measurementProfileId': 11, 'measurementFieldId': 29, 'code': 'length', 'nameAr': 'الطول', 'unit': 'بوصة'},
          {'measurementProfileId': 11, 'measurementFieldId': 32, 'code': 'chest', 'nameAr': 'وسع الصدر', 'unit': 'بوصة'},
        ]);
      }
      if (useKotAndShirtScenario && path.endsWith('/4')) {
        return jsonResponse([
          {'measurementProfileId': 12, 'measurementFieldId': 36, 'code': 'length', 'nameAr': 'الطول', 'unit': 'بوصة'},
          {'measurementProfileId': 12, 'measurementFieldId': 39, 'code': 'chest', 'nameAr': 'وسع الصدر', 'unit': 'بوصة'},
        ]);
      }
      if (usePantsPricing && path.endsWith('/7')) {
        return jsonResponse(_pantsReferenceFields.take(2).toList());
      }
      final fieldId = path.endsWith('/11') ? 216 : 116;
      return jsonResponse(useOfficialPricingField ? [
        {'measurementFieldId': fieldId, 'nameAr': 'الطول', 'unit': 'Inch', 'code': 'length'},
      ] : []);
    }
    if (path == '/pricing-engine/calculate') {
      final delayedQuote = nextQuoteResponse;
      nextQuoteResponse = null;
      if (delayedQuote != null) return delayedQuote.future;
      final quote = jsonDecode(request.body) as Map<String, dynamic>;
      quotes.add(quote);
      if (missingCostRule) {
        return jsonResponse({
          'isReady': false,
          'reasons': ['إعداد قواعد التكلفة للمجموعة 1 غير صالح.'],
        });
      }
      final official = quote['officialMeasurements'] as List;
      if (useKotAndShirtScenario) {
        final isKot = quote['productTypeId'] == 3;
        final expectedLengthId = isKot ? 29 : 36;
        final expectedChestId = isKot ? 32 : 39;
        final hasLength = official.any((item) => item['measurementFieldId'] == expectedLengthId);
        final hasChest = official.any((item) => item['measurementFieldId'] == expectedChestId);
        if (!hasLength || !hasChest) {
          return jsonResponse({
            'isReady': false,
            'reasons': ['القياس الرسمي المطلوب للمجموعة 2 مفقود أو غير صالح أو مكرر.'],
          });
        }
        return jsonResponse({
          'isReady': true,
          'inchPrice': isKot ? 30.5555555 : 16.6666666,
          'finalPriceTotal': isKot ? 9240.0 : 2641.5,
          'pieceProfitValuePerPiece': 0,
          'globalProfitValuePerPiece': isKot ? 2395.56 : 684.83,
          'measurementCostQuoteVersion': isKot ? 'kot-quote' : 'shirt-quote',
        });
      }
      if (usePantsPricing && quote['productTypeId'] == 7) {
        final isReady = official.any((field) => field['measurementFieldId'] == 55);
        return jsonResponse({
          'isReady': isReady,
          'inchPrice': 30.5555555,
          if (isReady) ...{
            'operationalCostPerPiece': 1115,
            'fabricCostPerPiece': 886.1111095,
            'finalPriceTotal': 2401.3333314,
            'measurementCostQuoteVersion': 'pants-quote',
          } else
            'reasons': [_pantsMissingWaist],
        });
      }
      final value = official.isEmpty ? null : official.single['value'];
      return jsonResponse({
        'isReady': true, 'inchPrice': 1, 'finalPriceTotal': value == 71 ? 40 : 36,
        if (value != null) 'measurementCostQuoteVersion': 'quote-$value',
      });
    }
    if (path == '/settings/general-cash-account') {
      return cashLookup?.future ?? Future.value(jsonResponse({'cashAccountId': 7}));
    }
    if (path == '/finance/cash-accounts') {
      return jsonResponse([{'cashAccountId': 7, 'accountName': 'صندوق',
        'isActive': true, 'isReceiptEnabled': true, 'currencyCode': 'YER',
        'derivedBalance': 0, 'historicalSnapshotBalance': 0,
        'createdAt': '2026-01-01T00:00:00Z'}]);
    }
    if (path == '/sales-reference/version') {
      return jsonResponse({
        'schemaVersion': 1,
        'version': useOfficialPricingField
            ? 'official-pricing-test'
          : useQatariConsumption
            ? 'qatari-consumption-test'
            : useKotAndShirtScenario
                ? snapshotVersion
                : 'test',
      });
    }
    return jsonResponse({
      'schemaVersion': 1,
      'version': useOfficialPricingField
          ? 'official-pricing-test'
          : useQatariConsumption
            ? 'qatari-consumption-test'
          : useKotAndShirtScenario
              ? snapshotVersion
              : 'test',
      'productTypes': [
        {'productTypeId': 10, 'code': 'THOBE', 'nameAr': useOfficialPricingField ? 'ثوب قطري' : 'ثوب', 'isActive': true},
        if (useQatariConsumption)
          {'productTypeId': 1, 'code': 'THOBE_QATARI', 'nameAr': 'ثوب قطري', 'isActive': true},
        if (useOfficialPricingField)
          {'productTypeId': 11, 'code': 'THOBE_HIJAZI', 'nameAr': 'ثوب حجازي', 'isActive': true},
        if (usePantsPricing)
          {'productTypeId': 7, 'code': 'PANTS', 'nameAr': 'بنطلون', 'isActive': true},
        if (useKotAndShirtScenario) ...[
          {'productTypeId': 3, 'code': 'KOT', 'nameAr': 'كوت', 'isActive': true},
          {'productTypeId': 4, 'code': 'SHIRT', 'nameAr': 'قميص', 'isActive': true},
        ],
      ],
      'measurementFields': [
        {'productTypeId': 10, 'code': 'length', 'nameAr': 'الطول'},
        if (useQatariConsumption) ...[
          {'productTypeId': 1, 'measurementFieldId': 9, 'code': 'length', 'nameAr': 'الطول', 'isRequired': false},
          {'productTypeId': 1, 'measurementFieldId': 116, 'code': 'الط013', 'nameAr': 'الطول', 'isRequired': true},
          {'productTypeId': 1, 'measurementFieldId': 11, 'code': 'sleeve', 'nameAr': 'اليد', 'isRequired': false},
          {'productTypeId': 1, 'measurementFieldId': 118, 'code': 'الي033', 'nameAr': 'اليد', 'isRequired': true},
          {'productTypeId': 1, 'measurementFieldId': 12, 'code': 'chest', 'nameAr': 'وسع الصدر', 'isRequired': false},
          {'productTypeId': 1, 'measurementFieldId': 119, 'code': 'وسع043', 'nameAr': 'وسع الصدر', 'isRequired': true},
        ],
        if (useOfficialPricingField)
          {'productTypeId': 11, 'code': 'length', 'nameAr': 'الطول'},
        if (usePantsPricing) ..._pantsReferenceFields,
        if (useKotAndShirtScenario) ...[
          {'productTypeId': 3, 'measurementProfileId': 11, 'measurementFieldId': 129, 'code': 'length_old', 'nameAr': 'الطول', 'unit': 'بوصة', 'isRequired': false, 'sequence': 0},
          {'productTypeId': 3, 'measurementProfileId': 11, 'measurementFieldId': 132, 'code': 'chest_old', 'nameAr': 'وسع الصدر', 'unit': 'بوصة', 'isRequired': false, 'sequence': 3},
          {'productTypeId': 3, 'measurementProfileId': 11, 'measurementFieldId': 29, 'code': 'length', 'nameAr': 'الطول', 'unit': 'بوصة', 'isRequired': true, 'sequence': 0},
          {'productTypeId': 3, 'measurementProfileId': 11, 'measurementFieldId': 30, 'code': 'shoulder', 'nameAr': 'الكتف', 'unit': 'بوصة', 'isRequired': true, 'sequence': 1},
          {'productTypeId': 3, 'measurementProfileId': 11, 'measurementFieldId': 31, 'code': 'sleeve', 'nameAr': 'اليد', 'unit': 'بوصة', 'isRequired': true, 'sequence': 2},
          {'productTypeId': 3, 'measurementProfileId': 11, 'measurementFieldId': 32, 'code': 'chest', 'nameAr': 'وسع الصدر', 'unit': 'بوصة', 'isRequired': true, 'sequence': 3},
          {'productTypeId': 3, 'measurementProfileId': 11, 'measurementFieldId': 33, 'code': 'waist', 'nameAr': 'وسع البطن', 'unit': 'بوصة', 'isRequired': true, 'sequence': 4},
          {'productTypeId': 3, 'measurementProfileId': 11, 'measurementFieldId': 34, 'code': 'armhole', 'nameAr': 'فتحة اليد', 'unit': 'بوصة', 'isRequired': true, 'sequence': 5},
          {'productTypeId': 3, 'measurementProfileId': 11, 'measurementFieldId': 35, 'code': 'armOpening', 'nameAr': 'وسع المرفق', 'unit': 'بوصة', 'isRequired': true, 'sequence': 6},
          {'productTypeId': 4, 'measurementProfileId': 12, 'measurementFieldId': 36, 'code': 'length', 'nameAr': 'الطول', 'unit': 'بوصة', 'isRequired': true, 'sequence': 0},
          {'productTypeId': 4, 'measurementProfileId': 12, 'measurementFieldId': 37, 'code': 'shoulder', 'nameAr': 'الكتف', 'unit': 'بوصة', 'isRequired': true, 'sequence': 1},
          {'productTypeId': 4, 'measurementProfileId': 12, 'measurementFieldId': 38, 'code': 'sleeve', 'nameAr': 'اليد', 'unit': 'بوصة', 'isRequired': true, 'sequence': 2},
          {'productTypeId': 4, 'measurementProfileId': 12, 'measurementFieldId': 39, 'code': 'chest', 'nameAr': 'وسع الصدر', 'unit': 'بوصة', 'isRequired': true, 'sequence': 3},
          {'productTypeId': 4, 'measurementProfileId': 12, 'measurementFieldId': 40, 'code': 'waist', 'nameAr': 'وسع البطن', 'unit': 'بوصة', 'isRequired': true, 'sequence': 4},
          {'productTypeId': 4, 'measurementProfileId': 12, 'measurementFieldId': 41, 'code': 'neck', 'nameAr': 'الرقبة', 'unit': 'بوصة', 'isRequired': true, 'sequence': 5},
        ],
      ],
    });
  }

  List<Map<String, dynamic>> get _pantsReferenceFields => [
        for (final (id, code, name) in _pantsFields)
          {
            'productTypeId': 7,
            'measurementProfileId': 15,
            'measurementFieldId': id,
            'code': code,
            'nameAr': name,
            'unit': 'بوصة',
            'isRequired': true,
          },
      ];

  http.Response rejectStaleQuote() {
    rejectNextQuote = false;
    return jsonResponse({
      'code': 'MeasurementCostQuoteStale',
      'message': 'حدّث السعر واعتمده مجددًا قبل الحفظ.',
    }, 400);
  }
}

Map<String, dynamic> editSnapshot({
  String version = 'version-1',
  bool canEditDetails = true,
  bool canEditMeasurements = true,
  bool canCancel = true,
}) => {
  'order': {
    'orderId': 81,
    'orderNumber': 'ORD-81',
    'customerId': 1,
    'customerName': 'Customer A',
    'phoneNumber': '111',
    'deliveryDate': '2027-01-01T00:00:00Z',
    'totalAmount': 36.0,
    'discountAmount': 0.0,
    'paidAmount': 5.0,
    'remainingAmount': 31.0,
  },
  'version': version,
  'canEdit': true,
  'canAddPiece': true,
  'pieces': [
    {
      'pieceId': 901,
      'orderItemId': 801,
      'productTypeId': 10,
      'pieceType': 'ثوب',
      'pieceStatus': 'New',
      'fabricCode': 'FAB',
      'fabricType': 'قطن',
      'fabricColor': 'أبيض',
      'catalogNumber': null,
      'request1': '',
      'request2': '',
      'specialRequest': '',
      'notes1': '',
      'notes2': '',
      'measurements': {'الطول': '20'},
      'canEditDetails': canEditDetails,
      'canEditMeasurements': canEditMeasurements,
      'canCancel': canCancel,
    },
  ],
  'addedPieceIds': <String, int>{},
};

Future<void> withSalesScreen(
  WidgetTester tester,
  Future<void> Function(dynamic state) body,
  {SalesBackend? backend, int? editOrderId,
  Stream<List<ConnectivityResult>> connectivityChanges = const Stream.empty()}
) async {
  tester.view.physicalSize = const Size(1600, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final client = MockClient((backend ?? SalesBackend()).respond);
  await http.runWithClient(() async {
    await SalesReferenceCache().forceRefresh();
    await tester.pumpWidget(MaterialApp(home: SalesScreen(editOrderId: editOrderId, connectivityChanges: connectivityChanges)));
    await tester.pumpAndSettle();
    final dynamic state = tester.state(find.byType(SalesScreen));
    try {
      await body(state);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  }, () => client);
}