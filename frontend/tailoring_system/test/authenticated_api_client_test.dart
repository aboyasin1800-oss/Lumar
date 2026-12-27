import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailoring_system/core/authenticated_api_client.dart';
import 'package:tailoring_system/models/finance_models.dart';
import 'package:tailoring_system/screens/financial/finance_views.dart';
import 'package:tailoring_system/screens/messages_screen.dart';
import 'package:tailoring_system/screens/settings/test_data_reset_screen.dart';
import 'package:tailoring_system/repositories/finance_repository.dart';
import 'package:tailoring_system/services/auth_state.dart';
import 'package:tailoring_system/services/protected_areas_key_controller.dart';

class _FakeAuth extends AuthState {
  _FakeAuth() : super(baseUrl: 'http://127.0.0.1');

  @override
  String? get token => 'demo-session-token';
}

class _ProtectedAuth extends _FakeAuth {
  @override
  String? get protectedAreasGrant => 'temporary-grant';
}

class _ExpiringAuth extends _ProtectedAuth {
  _ExpiringAuth(this.expiry);
  final DateTime expiry;
  bool cleared = false;

  @override
  DateTime? get protectedAreasGrantExpiresAtUtc => expiry;

  @override
  void clearProtectedAreasGrant() => cleared = true;

  @override
  Future<({bool passwordConfigured, bool manualOnly, int durationMinutes})?>
      getProtectedAreasStatus() async =>
          (passwordConfigured: true, manualOnly: true, durationMinutes: 30);
}

class _FinanceForScreen extends FinanceRepository {
  @override
  Future<List<CashAccount>> getCashAccounts() async => [];
  @override
  Future<List<CashMovement>> getCashMovements() async => [];
  @override
  Future<CashReconciliation> getCashReconciliation() async => CashReconciliation(
        cutoverUtc: DateTime.utc(2026), cashMovementsBalance: 0,
        generalLedgerCashBalance: 0, difference: 0,
        isReconciled: true, status: 'test',
      );
}

class _AuthHttpOverrides extends HttpOverrides {
  Completer<void>? verificationStarted;
  Completer<void>? releaseVerification;
  bool verified = true;
  bool includeGrant = true;
  bool failConnection = false;
  int verificationStatus = 200;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _AuthHttpClient(this);
}

class _AuthHttpClient implements HttpClient {
  _AuthHttpClient(this.owner);
  final _AuthHttpOverrides owner;

  @override
  set connectionTimeout(Duration? value) {}

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _AuthHttpRequest(owner, url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AuthHttpRequest implements HttpClientRequest {
  _AuthHttpRequest(this.owner, this.url);
  final _AuthHttpOverrides owner;
  final Uri url;
  @override
  final HttpHeaders headers = _AuthHttpHeaders();

  @override
  void write(Object? object) {}

  @override
  Future<HttpClientResponse> close() async {
    if (url.path.endsWith('/verify')) {
      if (owner.failConnection) throw const SocketException('offline');
      owner.verificationStarted?.complete();
      await owner.releaseVerification?.future;
      return _AuthHttpResponse({
        'verified': owner.verified,
        if (owner.verified && owner.includeGrant) 'grantToken': 'official-grant',
        if (owner.verified && owner.includeGrant)
          'expiresAtUtc': DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 5))
              .toIso8601String(),
      }, status: owner.verificationStatus);
    }
    if (url.path.endsWith('/login')) {
      return _AuthHttpResponse({
        'token': 'login-session',
        'user': {'userId': 7, 'username': 'employee', 'isActive': true},
      });
    }
    return _AuthHttpResponse({});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AuthHttpHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  set contentType(ContentType? value) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AuthHttpResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _AuthHttpResponse(this.body, {this.status = 200});
  final Map<String, dynamic> body;
  final int status;
  @override
  int get statusCode => status;
  @override
  StreamSubscription<List<int>> listen(void Function(List<int>)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(utf8.encode(jsonEncode(body))).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('official grant is discarded after closing or logout', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final server = _AuthHttpOverrides();
    await HttpOverrides.runZoned(() async {
      final auth = AuthState(baseUrl: 'http://example.test');
      expect(await auth.login('employee', 'password', false), isNull);
      server.verified = false;
      expect(await auth.verifyProtectedAreasPassword('wrong'), isFalse);
      expect(auth.protectedAreasGrant, isNull);
      server.verified = true;
      expect(await auth.verifyProtectedAreasPassword('correct'), isTrue);
      expect(auth.protectedAreasGrant, 'official-grant');
      server.verificationStarted = Completer<void>();
      server.releaseVerification = Completer<void>();
      final pending = auth.verifyProtectedAreasPassword('correct');
      await server.verificationStarted!.future;
      auth.clearProtectedAreasGrant();
      server.releaseVerification!.complete();
      expect(await pending, isFalse);
      expect(auth.protectedAreasGrant, isNull);
      server.verificationStarted = null;
      server.releaseVerification = null;
      expect(await auth.verifyProtectedAreasPassword('correct'), isTrue);
      await auth.logout();
      expect(auth.protectedAreasGrant, isNull);
      auth.dispose();
    }, createHttpClient: server.createHttpClient);
  });

  test('protected verification distinguishes password and contract failures',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final server = _AuthHttpOverrides();
    await HttpOverrides.runZoned(() async {
      final auth = AuthState(baseUrl: 'http://example.test');
      expect(await auth.login('employee', 'password', false), isNull);
      server.verified = false;
      expect(await auth.verifyProtectedAreasPassword('wrong'), isFalse);
      expect(auth.protectedAreasVerificationError,
          'كلمة مرور الحماية غير صحيحة.');
      server.verified = true;
      server.includeGrant = false;
      expect(await auth.verifyProtectedAreasPassword('correct'), isFalse);
      expect(auth.protectedAreasVerificationError,
          'استجابة الخادم لا تتضمن تصريح حماية صالحًا.');
      server.verificationStatus = 401;
      expect(await auth.verifyProtectedAreasPassword('correct'), isFalse);
      expect(auth.protectedAreasVerificationError,
          'انتهت جلسة الدخول أو لم تعد صالحة.');
      server.failConnection = true;
      expect(await auth.verifyProtectedAreasPassword('correct'), isFalse);
      expect(auth.protectedAreasVerificationError, 'تعذر الاتصال بالخادم.');
      auth.dispose();
    }, createHttpClient: server.createHttpClient);
  });

  test('funding and reversal send the protected grant only to finance',
      () async {
    final calls = <String>[];
    final repository = FinanceRepository(
      auth: _ProtectedAuth(),
      client: MockClient((request) async {
        calls.add(request.url.path);
        expect(request.headers['authorization'], 'Bearer demo-session-token');
        expect(request.headers['x-protected-areas-grant'], 'temporary-grant');
        expect(request.body, isNot(contains('password')));
        if (request.url.path.endsWith('/reverse')) {
          return http.Response('{}', 200);
        }
        return http.Response(
            jsonEncode({
              'capitalFundingTransactionId': 1,
              'accountingEventId': 2,
              'cashMovementId': 3,
              'cashAccountId': 4,
              'amount': 10,
              'fundingDate': '2026-12-26',
              'referenceNumber': 'TEST',
              'operationalCashBalanceAfter': 10,
              'isExisting': false,
            }),
            201);
      }),
    );
    await repository.fundCashCapital(
        cashAccountId: 4,
        amount: 10,
        fundingDate: DateTime(2026, 12, 26),
        referenceNumber: 'TEST',
        sourceOperationId: 'operation');
    await repository.reverseCashCapitalFunding(
        capitalFundingTransactionId: 1,
        sourceOperationId: 'reversal',
        reason: 'test');
    expect(calls, [
      '/finance/cash-capital-funding',
      '/finance/cash-capital-funding/reverse'
    ]);
  });

  test('ordinary requests do not receive the protected grant', () async {
    final client = AuthenticatedApiClient(
      auth: _ProtectedAuth(),
      client: MockClient((request) async {
        expect(request.headers['x-protected-areas-grant'], isNull);
        return http.Response('{}', 200);
      }),
    );
    await client.getObject('/ordinary');
  });

  test('funding without a grant fails before sending', () async {
    final client = AuthenticatedApiClient(
      auth: _FakeAuth(),
      client: MockClient((request) async => fail('unexpected request')),
    );
    await expectLater(
        client.postProtectedObject('/finance/cash-capital-funding', {}),
        throwsA(isA<ApiClientException>()));
  });

  testWidgets('manual protected area closes when the grant expires',
      (tester) async {
    final auth =
        _ExpiringAuth(DateTime.now().toUtc().add(const Duration(seconds: 1)));
    final key = ProtectedAreasKeyController(auth: auth);
    await key.unlock(requireGrant: true);
    expect(key.unlocked, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(key.unlocked, isFalse);
    expect(auth.cleared, isTrue);
    key.dispose();
  });

  testWidgets('employee can see the funding action without an admin role',
      (tester) async {
    final auth = _ProtectedAuth()
      ..user = const AuthUser(userId: 7, username: 'employee',
          fullName: 'Employee', isActive: true, role: 'Employee');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: CashAccountsScreen(
          embedded: true, auth: auth, repository: _FinanceForScreen())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('تمويل الصندوق'), findsOneWidget);
  });

  test('AuthenticatedApiClient adds the Bearer token when saving an order',
      () async {
    final auth = _FakeAuth();
    final api = AuthenticatedApiClient(
      auth: auth,
      client: MockClient((request) {
        expect(request.headers['authorization'], 'Bearer demo-session-token');
        expect(request.url.path, '/orders');

        return Future.value(http.Response(
          jsonEncode({'orderId': 77, 'orderNumber': 'ORD-77'}),
          201,
        ));
      }),
      baseUrl: 'http://127.0.0.1',
    );

    final result = await api.postObject('/orders', {
      'customerId': 7,
      'totalAmount': 1000,
      'discountAmount': 0,
      'advancePayment': 100,
      'paymentMethod': 'Cash',
      'cashAccountId': 42,
      'requestReference': 'ORD-TEST-001',
      'items': [
        {'productTypeId': 4, 'quantity': 1},
      ],
    });

    expect(result['orderNumber'], 'ORD-77');
  });

  test('AuthenticatedApiClient preserves the structured reset failure payload',
      () async {
    final auth = _FakeAuth();
    final api = AuthenticatedApiClient(
      auth: auth,
      client: MockClient((request) {
        expect(request.headers['authorization'], 'Bearer demo-session-token');
        expect(request.url.path, '/settings/test-data-reset');

        return Future.value(http.Response(
          jsonEncode({
            'success': false,
            'message':
                'تعذر إكمال تنظيف بيانات الاختبار. لم يتم اعتماد العملية كمكتملة.',
            'databaseName': 'LUMAR_ERP_ES_VALIDATION_R3',
            'details': 'Execute stage failed.',
            'verified': false,
            'failureStage': 'EXECUTE_GUARD',
            'failureCode': 'EXECUTE_STAGE_FAILED',
            'correlationId': 'abc-123',
            'timestampUtc': '2026-11-08T00:00:00Z',
          }),
          500,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ));
      }),
      baseUrl: 'http://127.0.0.1',
    );

    try {
      await api.postObject('/settings/test-data-reset', {});
      fail('Expected a failure to be thrown.');
    } on StructuredApiException catch (error) {
      expect(error.message, contains('المرحلة: EXECUTE_GUARD'));
      expect(error.message, contains('FailureCode: EXECUTE_STAGE_FAILED'));
      expect(error.message, contains('CorrelationId: abc-123'));
      expect(error.details, 'Execute stage failed.');
      expect(error.failureStage, 'EXECUTE_GUARD');
      expect(error.failureCode, 'EXECUTE_STAGE_FAILED');
      expect(error.correlationId, 'abc-123');
      expect(error.statusCode, 500);
      expect(error.responseBody, isNotNull);
    }
  });

  testWidgets('TestDataResetScreen posts through the authenticated API client',
      (tester) async {
    final auth = _FakeAuth();
    final api = AuthenticatedApiClient(
      auth: auth,
      client: MockClient((request) {
        expect(request.method, 'POST');
        expect(request.url.path, '/settings/test-data-reset');
        expect(request.headers['authorization'], 'Bearer demo-session-token');
        return Future.value(http.Response(
          jsonEncode({
            'success': true,
            'message': 'تم تنظيف بيانات الاختبار بنجاح.',
            'databaseName': 'LUMAR_ERP_ES_VALIDATION_R3',
            'verified': true,
            'correlationId': 'reset-001',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ));
      }),
      baseUrl: 'http://127.0.0.1',
    );

    await tester.pumpWidget(MaterialApp(
      home: TestDataResetScreen(
        apiClient: api,
        baseUrl: 'http://127.0.0.1',
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('reset_primary_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm_reset_button')));
    await tester.pumpAndSettle();

    expect(
        find.textContaining('تم تنظيف بيانات الاختبار بنجاح.'), findsWidgets);
  });

  test(
      'MessagesRepository adds the bearer token when reading customer messages',
      () async {
    final auth = _FakeAuth();
    final repository = MessagesRepository(
      auth: auth,
      client: MockClient((request) {
        expect(request.url.path, '/messages/customer-messages');
        expect(request.headers['authorization'], 'Bearer demo-session-token');
        return Future.value(http.Response.bytes(
          utf8.encode(jsonEncode([
            {
              'id': 1,
              'title': 'مرحبا',
              'body': 'نص',
              'channel': 'LocalWhatsApp',
              'eventType': 'ManualCampaign',
              'deliveryStatus': 'Sent',
              'createdAtUtc': DateTime.now().toUtc().toIso8601String()
            },
          ])),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ));
      }),
    );

    final messages = await repository.getCustomerMessages();
    expect(messages, hasLength(1));
    expect(messages.first.title, 'مرحبا');
  });
}
