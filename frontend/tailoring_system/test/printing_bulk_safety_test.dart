import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailoring_system/screens/printing_screen.dart';
import 'package:tailoring_system/services/auth_state.dart';

void main() {
  for (final scenario in [
    'missing font',
    'missing card',
    'invalid reservation data',
    'cancelled dialog',
    'cancel rejected',
    'unknown outcome',
    'in-flight guard',
    'storage write failure',
    'storage and cancellation failure',
  ]) {
    testWidgets('bulk printing: $scenario', (tester) async {
      final storage = _TestStorage(
        failPendingWrites: scenario.startsWith('storage '),
      );
      FlutterSecureStorage.setMockInitialValues(storage);
      final messenger = tester.binding.defaultBinaryMessenger;
      final originalErrorHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains(
            'ListTile background color or ink splashes may be invisible')) {
          return;
        }
        originalErrorHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalErrorHandler);
      await tester.binding.setSurfaceSize(const Size(1440, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(pathChannel, (call) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(pathChannel, null));
      final fontBytes = await tester
          .runAsync(() => File('assets/fonts/Tahoma.ttf').readAsBytes());
      messenger.setMockMessageHandler('flutter/assets', (message) async {
        if (scenario == 'missing font') return null;
        return ByteData.sublistView(fontBytes!);
      });
      addTearDown(
          () => messenger.setMockMessageHandler('flutter/assets', null));

      final requests = <http.Request>[];
      var printCalls = 0;
      var rejectCancellation = scenario == 'storage and cancellation failure';
      final dialogBarrier = Completer<void>();
      const printingChannel = MethodChannel('net.nfet.printing');
      messenger.setMockMethodCallHandler(printingChannel, (call) async {
        if (call.method != 'printPdf') return null;
        printCalls++;
        if (scenario == 'unknown outcome') {
          throw PlatformException(code: 'unknown');
        }
        if (scenario == 'in-flight guard') await dialogBarrier.future;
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

      Future<http.Response> respond(http.Request request) async {
        requests.add(request);
        final path = request.url.path;
        if (path == '/printing/measurement-card-status-summary') {
          return http.Response('{"unprintedTotal":2}', 200);
        }
        if (path == '/printing/bulk/prepare') {
          final batchId = (jsonDecode(request.body) as Map)['batchRequestId'];
          return http.Response(
              jsonEncode({
                'batchRequestId': batchId,
                'reservedItems': [
                  for (final id in [801, 802])
                    {
                      'pieceId': id,
                      'isReadyMade': false,
                      'printHistoryId': id + 100,
                        'copyNumber': scenario == 'invalid reservation data' && id == 802
                          ? 'invalid'
                          : 1
                    },
                ],
                'cards': [
                  for (final id
                      in scenario == 'missing card' ? [801] : [801, 802])
                    {
                      'pieceId': id,
                      'isReadyMade': false,
                      'trackingCode': 'TEST-$id',
                      'pieceType': 'Thobe'
                    },
                ],
              }),
              200);
        }
        if (path == '/printing/bulk/cancel') {
          if (scenario == 'cancel rejected' || rejectCancellation) {
            return http.Response('', 503);
          }
          final body = jsonDecode(request.body) as Map;
          return http.Response(
              jsonEncode({
                'batchRequestId': body['batchRequestId'],
                'confirmed': [
                  for (final id in body['printHistoryIds'] as List)
                    {'printHistoryId': id, 'printStatus': 'Failed'},
                ],
              }),
              200);
        }
        if (path == '/printing/bulk/reconcile') {
          final body = jsonDecode(request.body) as Map;
          return http.Response(
              jsonEncode({
                'batchRequestId': body['batchRequestId'],
                'items': [
                  for (final id in body['printHistoryIds'] as List)
                    {
                      'printHistoryId': id,
                      'classification': 'Reserved',
                      'belongsToBatch': true
                    },
                ],
              }),
              200);
        }
        if (path.startsWith('/settings/')) return http.Response('{}', 200);
        return http.Response('[]', 200);
      }

      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          home: PrintingScreen(auth: AuthState.instance),
        ));
        for (var index = 0; index < 20; index++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester
            .tap(find.textContaining('طباعة جميع البطاقات غير المطبوعة'));
        for (var index = 0; index < 40; index++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        if (scenario == 'in-flight guard') {
          final resume = find.ancestor(
              of: find.textContaining('استئناف دفعة غير محسومة'),
              matching: find.byType(OutlinedButton));
          expect(tester.widget<OutlinedButton>(resume).onPressed, isNull);
          expect(requests.where((request) =>
              request.url.path == '/printing/bulk/cancel'), isEmpty);
          dialogBarrier.complete();
          for (var index = 0; index < 20; index++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
        }

        final cancellations = requests
            .where((request) => request.url.path == '/printing/bulk/cancel')
            .toList();
        expect(
            requests.where(
                (request) => request.url.path == '/printing/bulk/prepare'),
            hasLength(1),
            reason:
                'paths: ${requests.map((request) => request.url.path).toList()}');
        expect(
            requests.where(
                (request) => request.url.path == '/printing/bulk/confirm'),
            isEmpty);
        if (scenario == 'unknown outcome') {
          expect(printCalls, 1);
          expect(cancellations, isEmpty);
          expect(
              find.textContaining('استئناف دفعة غير محسومة'), findsOneWidget);
          await tester.tap(find.textContaining('استئناف دفعة غير محسومة'));
          for (var index = 0; index < 20; index++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          expect(find.text('تأكيد نتيجة الطباعة الجماعية'), findsOneWidget);
          expect(printCalls, 1);
          await tester.tap(find.text('النتيجة غير معروفة'));
          for (var index = 0; index < 10; index++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
        } else {
          expect(cancellations, hasLength(1),
              reason:
                  'paths: ${requests.map((request) => request.url.path).toList()}; '
                  'messages: ${tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).whereType<String>().where((text) => text.contains('تعذر')).toList()}');
          final ids =
              (jsonDecode(cancellations.single.body) as Map)['printHistoryIds'];
          expect(ids, unorderedEquals([901, 902]));
            if (scenario == 'missing font' || scenario == 'missing card' ||
              scenario == 'invalid reservation data' ||
              scenario.startsWith('storage ')) {
            expect(printCalls, 0);
          } else {
            expect(printCalls, 1);
          }
          if (scenario == 'cancel rejected') {
            expect(
                find.textContaining('استئناف دفعة غير محسومة'), findsOneWidget);
          }
          if (scenario == 'storage and cancellation failure') {
            expect(find.textContaining('الحجوزات المعلقة 901, 902'), findsOneWidget);
            expect(find.textContaining('تعذر الحفظ المحلي'), findsOneWidget);
            expect(find.textContaining('استئناف دفعة غير محسومة'), findsOneWidget);
            storage.failPendingWrites = false;
            rejectCancellation = false;
            await tester.tap(find.textContaining('استئناف دفعة غير محسومة'));
            for (var index = 0; index < 20; index++) {
              await tester.pump(const Duration(milliseconds: 50));
            }
            expect(requests.where((request) =>
                request.url.path == '/printing/bulk/cancel'), hasLength(2));
            expect(find.textContaining('استئناف دفعة غير محسومة'), findsNothing);
            expect(printCalls, 0);
          }
        }
        await tester.pumpWidget(const SizedBox());
      }, () => MockClient(respond));
    });
  }

  for (final scenario in ['cancel', 'cancel rejected', 'unknown']) {
    testWidgets('single measurement card: $scenario', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final messenger = tester.binding.defaultBinaryMessenger;
      final originalErrorHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains(
            'ListTile background color or ink splashes may be invisible')) {
          return;
        }
        originalErrorHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = originalErrorHandler);
      await tester.binding.setSurfaceSize(const Size(1440, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(pathChannel, (call) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(pathChannel, null));
      final fontBytes = await tester
          .runAsync(() => File('assets/fonts/Tahoma.ttf').readAsBytes());
      messenger.setMockMessageHandler('flutter/assets',
          (message) async => ByteData.sublistView(fontBytes!));
      addTearDown(
          () => messenger.setMockMessageHandler('flutter/assets', null));
      const printingChannel = MethodChannel('net.nfet.printing');
      messenger.setMockMethodCallHandler(printingChannel, (call) async {
        if (call.method != 'printPdf') return null;
        if (scenario == 'unknown') throw PlatformException(code: 'unknown');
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

      final requests = <http.Request>[];
      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          home: PrintingScreen(auth: AuthState.instance),
        ));
        for (var index = 0; index < 20; index++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.tap(find.text('ORD-22').first);
        for (var index = 0; index < 20; index++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.tap(find.text('طباعة'));
        for (var index = 0; index < 40; index++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(
            requests.where((request) =>
                request.url.path == '/printing/history/901/complete'),
            isEmpty);
        expect(
            requests.where(
                (request) => request.url.path == '/printing/history/901/fail'),
            hasLength(scenario == 'unknown' ? 0 : 1));
        if (scenario == 'cancel rejected') {
          expect(find.textContaining('تعذر تحرير الحجز 901'), findsOneWidget);
        }
        if (scenario == 'unknown') {
          expect(find.textContaining('نتيجة الطباعة أو الاعتماد غير محسومة'),
              findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
      },
          () => MockClient((request) async {
                requests.add(request);
                final path = request.url.path;
                if (path == '/orders') {
                  return http.Response(
                      '[{"orderId":22,"orderNumber":"ORD-22","customerId":1}]',
                      200);
                }
                if (path == '/customers') return http.Response('[]', 200);
                if (path == '/orders/22/pieces') {
                  return http.Response('[{"pieceId":801}]', 200);
                }
                if (path == '/production/pieces/801/work-card') {
                  return http.Response(
                      '{"pieceId":801,"orderNumber":"ORD-22","pieceType":"Thobe","trackingCode":"TEST-801"}',
                      200);
                }
                if (path == '/printing/pieces/801/prepare') {
                  return http.Response(
                      '{"printHistoryId":901,"printStatus":"Reserved","copyNumber":1}',
                      200);
                }
                if (path == '/printing/history/901/fail') {
                  return http.Response(
                      '{}', scenario == 'cancel rejected' ? 503 : 200);
                }
                if (path == '/printing/measurement-card-status-summary' ||
                    path.startsWith('/settings/')) {
                  return http.Response('{}', 200);
                }
                return http.Response('[]', 200);
              }));
    });
  }
}

class _TestStorage extends MapBase<String, String> {
  _TestStorage({required this.failPendingWrites});

  final Map<String, String> _values = {};
  bool failPendingWrites;

  @override
  String? operator [](Object? key) => _values[key];

  @override
  void operator []=(String key, String value) {
    if (failPendingWrites && key.contains('pending_measurement_card_bulk')) {
      throw StateError('Storage unavailable');
    }
    _values[key] = value;
  }

  @override
  void clear() => _values.clear();

  @override
  Iterable<String> get keys => _values.keys;

  @override
  String? remove(Object? key) => _values.remove(key);
}
