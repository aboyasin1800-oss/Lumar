import 'dart:async';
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
  for (final missingFont in [true, false]) {
    testWidgets(
        'fabric labels: ${missingFont ? 'missing font' : 'cancelled dialog'}',
        (tester) async {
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
      final fontBytes = await tester
          .runAsync(() => File('assets/fonts/Tahoma.ttf').readAsBytes());
      messenger.setMockMessageHandler(
          'flutter/assets',
          (message) async =>
              missingFont ? null : ByteData.sublistView(fontBytes!));
      addTearDown(
          () => messenger.setMockMessageHandler('flutter/assets', null));
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(pathChannel, (call) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(pathChannel, null));

      var printCalls = 0;
      Uint8List? printedPdf;
      const codec = StandardMethodCodec();
      const printingChannel = MethodChannel('net.nfet.printing');
      messenger.setMockMethodCallHandler(printingChannel, (call) async {
        if (call.method != 'printPdf') return null;
        printCalls++;
        final job = (call.arguments as Map)['job'];
        final layoutResult = Completer<ByteData?>();
        await messenger.handlePlatformMessage(
          'net.nfet.printing',
          codec.encodeMethodCall(MethodCall('onLayout', {
            'job': job,
            'width': 595.0,
            'height': 842.0,
            'marginLeft': 0.0,
            'marginRight': 0.0,
            'marginTop': 0.0,
            'marginBottom': 0.0,
          })),
          layoutResult.complete,
        );
        printedPdf =
            codec.decodeEnvelope((await layoutResult.future)!) as Uint8List;
        await messenger.handlePlatformMessage(
          'net.nfet.printing',
          codec.encodeMethodCall(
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
          home: PrintingScreen(auth: AuthState.instance, initialTabIndex: 4),
        ));
        for (var index = 0; index < 20; index++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.tap(find.text('طباعة جميع رولات المخزن'));
        for (var index = 0; index < 40; index++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(
            requests.where((request) =>
                request.url.path == '/inventory/fabric-roll-labels/prints'),
            isEmpty);
        expect(printCalls, missingFont ? 0 : 1);
        if (!missingFont) {
          final pdf = latin1.decode(printedPdf!);
          expect(
              RegExp(r'/MediaBox\s*\[\s*0\s+0\s+198\.4\d*\s+141\.7\d*\s*\]')
                  .allMatches(pdf),
              hasLength(2));
        }
        await tester.pumpWidget(const SizedBox());
      },
          () => MockClient((request) async {
                requests.add(request);
                if (request.url.path == '/inventory/fabric-roll-labels') {
                  return http.Response(
                      jsonEncode([
                        {
                          'fabricRollId': 31,
                          'goodsReceiptItemId': 41,
                          'catalogNumber': 'CAT-1',
                          'fabricCode': 'FAB-123',
                          'fabricType': 'Cotton',
                          'quantity': 1,
                        }
                      ]),
                      200);
                }
                if (request.url.path ==
                        '/printing/measurement-card-status-summary' ||
                    request.url.path.startsWith('/settings/')) {
                  return http.Response('{}', 200);
                }
                return http.Response('[]', 200);
              }));
    });
  }
}
