import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailoring_system/screens/printing_screen.dart';
import 'package:tailoring_system/services/auth_state.dart';

void main() {
  for (final initialIndex in [0, 4]) {
    testWidgets('printing priority $initialIndex, prefetch, retry and state', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(1440, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      if (initialIndex == 0) {
        const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
        final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(pathProviderChannel, (call) async => null);
        addTearDown(() => messenger.setMockMethodCallHandler(pathProviderChannel, null));
      }
      final paths = <String>[];
      final barrier = Completer<void>();
      Completer<void>? refreshBarrier;
      var failLabels = initialIndex == 0;
      Future<http.Response> respond(http.Request request) async {
        expect(request.method, 'GET');
        final path = request.url.path;
        paths.add(path);
        if (path == '/inventory/fabric-roll-labels') {
          if (initialIndex == 4) await barrier.future;
          if (refreshBarrier != null) await refreshBarrier!.future;
          if (failLabels) return http.Response('', 503);
        }
        if (path == '/printing/measurement-card-status-summary') {
          if (initialIndex == 0) await barrier.future;
          return http.Response('{}', 200);
        }
        if (path.startsWith('/settings/')) return http.Response('{}', 200);
        return http.Response('[]', 200);
      }
      Future<void> frames() async {
        for (var index = 0; index < 12; index++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }
      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(home: PrintingScreen(auth: AuthState.instance, initialTabIndex: initialIndex)));
        await frames();
        if (initialIndex == 4) {
          expect(paths, ['/inventory/fabric-roll-labels']);
        } else {
          expect(paths, contains('/printing/measurement-card-status-summary'));
          expect(paths, isNot(contains('/inventory/fabric-roll-labels')));
        }
        barrier.complete();
        await frames();
        for (final path in ['/customers','/orders','/inventory/fabric-roll-labels']) {
          expect(paths.where((entry) => entry == path), hasLength(1));
        }
        await tester.tap(find.text('ملصقات الأقمشة').first);
        await frames();
        if (failLabels) {
          failLabels = false;
          await tester.tap(find.textContaining('إعادة المحاولة').first);
          await frames();
        }
        final width = find.byWidgetPredicate((widget) => widget is TextField && widget.controller?.text == '70');
        await tester.enterText(width, '76');
        final count = paths.length;
        await tester.tap(find.text('الفواتير').first);
        await frames();
        await tester.tap(find.text('ملصقات الأقمشة').first);
        await frames();
        expect(find.byWidgetPredicate((widget) => widget is TextField && widget.controller?.text == '76'), findsOneWidget);
        expect(paths, hasLength(count));
        refreshBarrier = Completer<void>();
        final refresh = find.widgetWithIcon(IconButton, Icons.refresh_outlined);
        await tester.tap(refresh);
        await tester.tap(refresh);
        await frames();
        expect(paths, hasLength(count + 1));
        expect(find.byWidgetPredicate((widget) => widget is TextField && widget.controller?.text == '76'), findsOneWidget);
        refreshBarrier!.complete();
        await frames();
        await tester.pumpWidget(const SizedBox());
      }, () => MockClient(respond));
    });
  }
}