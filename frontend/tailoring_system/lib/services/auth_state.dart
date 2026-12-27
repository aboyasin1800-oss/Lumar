import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/environment_config.dart';

class AuthUser {
  const AuthUser({
    required this.userId,
    required this.username,
    required this.fullName,
    required this.isActive,
    this.role,
    this.lastLoginUtc,
    this.accountType,
    this.customerId,
    this.employeeId,
    this.supplierId,
  });
  factory AuthUser.fromJson(Map<String, dynamic> json) => AuthUser(
        userId: (json['userId'] as num?)?.toInt() ?? 0,
        username: (json['username'] as String?) ?? '',
        fullName: (json['fullName'] as String?) ?? '',
        role: json['role'] as String?,
        isActive: (json['isActive'] as bool?) ?? false,
        lastLoginUtc: json['lastLoginUtc'] as String?,
        accountType: json['accountType'] as String?,
        customerId: (json['customerId'] as num?)?.toInt(),
        employeeId: (json['employeeId'] as num?)?.toInt(),
        supplierId: (json['supplierId'] as num?)?.toInt(),
      );
  final int userId;
  final String username;
  final String fullName;
  final String? role;
  final bool isActive;
  final String? lastLoginUtc;
  final String? accountType;
  final int? customerId;
  final int? employeeId;
  final int? supplierId;
}

class AuthState extends ChangeNotifier {
  static final AuthState instance = AuthState();

  AuthState({String? baseUrl})
      : _baseUrl = baseUrl ?? EnvironmentConfig.apiBaseUrl;
  static final _tokenKey = EnvironmentConfig.storageKey('auth_token');
  static final _usernameKey =
      EnvironmentConfig.storageKey('remembered_username');
  final String _baseUrl;
  final _storage = const FlutterSecureStorage();
  AuthUser? user;
  String? _token;
  String? _protectedAreasGrant;
  DateTime? _protectedAreasGrantExpiresAtUtc;
  int _protectedAreasGrantGeneration = 0;
  String? protectedAreasVerificationError;
  bool initialized = false;
  bool _disposed = false;
  bool get signedIn => user != null;
  String? get token => _token;
  String? get protectedAreasGrant {
    final expires = _protectedAreasGrantExpiresAtUtc;
    if (expires == null || !expires.isAfter(DateTime.now().toUtc())) {
      clearProtectedAreasGrant();
      return null;
    }
    return _protectedAreasGrant;
  }

  DateTime? get protectedAreasGrantExpiresAtUtc =>
      protectedAreasGrant == null ? null : _protectedAreasGrantExpiresAtUtc;

  void clearProtectedAreasGrant() {
    _protectedAreasGrantGeneration++;
    _protectedAreasGrant = null;
    _protectedAreasGrantExpiresAtUtc = null;
  }

  String? get rememberedUsername => _rememberedUsername;
  String? _rememberedUsername;

  void _notifyIfActive() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> initialize() async {
    clearProtectedAreasGrant();
    try {
      _rememberedUsername = await _storage.read(key: _usernameKey);
      _token = await _storage.read(key: _tokenKey);
      if (_token != null) {
        final currentUser = await _me(_token!);
        if (currentUser == null ||
            (currentUser.accountType == 'Employee' &&
                currentUser.employeeId == null)) {
          await _storage.delete(key: _tokenKey);
          user = null;
        } else {
          user = currentUser;
        }
      }
      if (user == null) {
        await _storage.delete(key: _tokenKey);
      }
    } catch (_) {
      user = null;
      _token = null;
    } finally {
      if (!_disposed) {
        initialized = true;
        _notifyIfActive();
      }
    }
  }

  Future<String?> login(
      String username, String password, bool rememberMe) async {
    try {
      final response = await _request('POST', '/auth/login', body: {
        'username': username,
        'password': password,
        'rememberMe': rememberMe
      }).timeout(const Duration(seconds: 10));
      if (response.statusCode == 401) {
        return 'اسم المستخدم أو كلمة المرور غير صحيحة.';
      }
      if (response.statusCode >= 500) {
        return 'حدث خطأ في الخادم. أعد المحاولة لاحقًا.';
      }
      if (response.statusCode != 200) {
        return 'تعذر إكمال تسجيل الدخول. أعد المحاولة.';
      }
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      final token = json['token'] as String;
      final currentUser =
          AuthUser.fromJson(json['user'] as Map<String, dynamic>);
      if (currentUser.accountType == 'Employee' &&
          currentUser.employeeId == null) {
        return 'هذا الحساب غير مرتبط بموظف فعلي في النظام.';
      }
      if (rememberMe) {
        await _storage.write(key: _tokenKey, value: token);
        await _storage.write(key: _usernameKey, value: username.trim());
      } else {
        await _storage.delete(key: _tokenKey);
      }
      clearProtectedAreasGrant();
      _token = token;
      user = currentUser;
      _notifyIfActive();
      return null;
    } on TimeoutException {
      return 'انتهت مهلة تسجيل الدخول. تأكد من تشغيل الخادم ثم أعد المحاولة.';
    } on SocketException {
      return 'تعذر الاتصال بالخادم. تأكد من تشغيل الخادم ثم أعد المحاولة.';
    } on HttpException {
      return 'تعذر الاتصال بالخادم. تأكد من تشغيل الخادم ثم أعد المحاولة.';
    } catch (_) {
      return 'تعذر إكمال تسجيل الدخول. أعد المحاولة.';
    }
  }

  Future<({bool passwordConfigured, bool manualOnly, int durationMinutes})?>
      getProtectedAreasStatus() async {
    if (_token == null) return null;
    try {
      final response =
          await _request('GET', '/auth/protected-areas/status', token: _token)
              .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      return (
        passwordConfigured: json['passwordConfigured'] == true,
        manualOnly: json['durationMode'] == 'manual',
        durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 30,
      );
    } catch (_) {
      return null;
    }
  }

  Future<bool> verifyProtectedAreasPassword(String password) async {
    clearProtectedAreasGrant();
    protectedAreasVerificationError = null;
    final session = _token;
    final generation = _protectedAreasGrantGeneration;
    if (session == null) {
      protectedAreasVerificationError = 'جلسة الدخول مطلوبة. سجل الدخول مجددًا.';
      return false;
    }
    if (password.isEmpty) {
      protectedAreasVerificationError = 'أدخل كلمة مرور الحماية.';
      return false;
    }
    try {
      final response = await _request(
        'POST',
        '/auth/protected-areas/verify',
        token: session,
        body: {'password': password},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        protectedAreasVerificationError = response.statusCode == 401
            ? 'انتهت جلسة الدخول أو لم تعد صالحة.'
            : response.statusCode == 404 || response.statusCode == 405
                ? 'الخادم لا يدعم عقد المناطق المحمية المطلوب.'
                : 'تعذر التحقق من الحماية لدى الخادم.';
        return false;
      }
      final json = jsonDecode(response.body) as Map<String, dynamic>;
      if (_token != session || generation != _protectedAreasGrantGeneration) {
        protectedAreasVerificationError = 'تغيرت جلسة الحماية. أعد المحاولة.';
        return false;
      }
      if (json['verified'] == false) {
        protectedAreasVerificationError = 'كلمة مرور الحماية غير صحيحة.';
        return false;
      }
      final grant = json['grantToken'];
      final expires = DateTime.tryParse(json['expiresAtUtc'] as String? ?? '');
      if (json['verified'] != true ||
          grant is! String ||
          grant.isEmpty ||
          expires == null ||
          !expires.isAfter(DateTime.now().toUtc())) {
        protectedAreasVerificationError =
            'استجابة الخادم لا تتضمن تصريح حماية صالحًا.';
        return false;
      }
      _protectedAreasGrant = grant;
      _protectedAreasGrantExpiresAtUtc = expires.toUtc();
      return true;
    } on TimeoutException {
      protectedAreasVerificationError = 'انتهت مهلة الاتصال بالخادم.';
      return false;
    } on SocketException {
      protectedAreasVerificationError = 'تعذر الاتصال بالخادم.';
      return false;
    } on HttpException {
      protectedAreasVerificationError = 'تعذر الاتصال بالخادم.';
      return false;
    } catch (_) {
      protectedAreasVerificationError = 'استجابة الخادم للحماية غير صالحة.';
      return false;
    }
  }

  Future<bool> setProtectedAreasPassword({
    required String password,
    required String confirmPassword,
  }) async {
    if (_token == null) return false;
    try {
      final response = await _request(
        'POST',
        '/auth/protected-areas/password',
        token: _token,
        body: {
          'password': password,
          'confirmPassword': confirmPassword,
        },
      ).timeout(const Duration(seconds: 12));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateProtectedAreasDuration({
    required bool manualOnly,
    required int durationMinutes,
    required String currentProtectionPassword,
  }) async {
    if (_token == null) return false;
    try {
      final response = await _request(
        'PUT',
        '/auth/protected-areas/duration',
        token: _token,
        body: {
          'manualOnly': manualOnly,
          'durationMinutes': durationMinutes,
          'currentProtectionPassword': currentProtectionPassword,
        },
      ).timeout(const Duration(seconds: 12));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool> verifyAdministrativePassword(
      String username, String password) async {
    if (_token == null || username.trim().isEmpty || password.isEmpty) {
      return false;
    }
    try {
      final response = await _request(
        'POST',
        '/auth/admin/verify-password',
        token: _token,
        body: {
          'username': username.trim(),
          'password': password,
        },
      ).timeout(const Duration(seconds: 10));
      return response.statusCode == 200;
    } on TimeoutException {
      return false;
    } on SocketException {
      return false;
    } on HttpException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> registerCustomer({
    required String username,
    required String password,
    required String confirmPassword,
    required String fullName,
    required String customerName,
    required String phoneNumber,
    String? address,
    String? notes,
    int? referrerCustomerId,
    String? relationshipType,
    bool rememberMe = true,
  }) async {
    try {
      final response =
          await _request('POST', '/auth/mobile/customer/register', body: {
        'username': username.trim(),
        'password': password,
        'confirmPassword': confirmPassword,
        'fullName': fullName.trim(),
        'customerName': customerName.trim(),
        'phoneNumber': phoneNumber.trim(),
        'address': address?.trim(),
        'notes': notes?.trim(),
        'rememberMe': rememberMe,
        'referrerCustomerId': referrerCustomerId,
        'relationshipType': relationshipType?.trim(),
      }).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final token = json['token'] as String;
        final currentUser =
            AuthUser.fromJson(json['user'] as Map<String, dynamic>);
        if (rememberMe) {
          await _storage.write(key: _tokenKey, value: token);
          await _storage.write(key: _usernameKey, value: username.trim());
        }
        clearProtectedAreasGrant();
        _token = token;
        user = currentUser;
        _notifyIfActive();
        return null;
      }

      if (response.statusCode == 409) {
        return 'اسم المستخدم أو العميل موجود بالفعل.';
      }
      if (response.statusCode == 400) {
        return 'بيانات إنشاء حساب العميل غير صالحة.';
      }
      return 'تعذر إنشاء حساب العميل.';
    } on TimeoutException {
      return 'انتهت مهلة إنشاء حساب العميل.';
    } on SocketException {
      return 'تعذر الاتصال بالخادم أثناء إنشاء حساب العميل.';
    } on HttpException {
      return 'تعذر الاتصال بالخادم أثناء إنشاء حساب العميل.';
    } catch (_) {
      return 'تعذر إنشاء حساب العميل.';
    }
  }

  Future<Map<String, dynamic>?> provisionEmployeeAccount({
    required String employeeCode,
    required String fullName,
    String? phoneNumber,
    String? preferredUsername,
    bool rememberMe = true,
  }) async {
    try {
      final response =
          await _request('POST', '/auth/mobile/employee/provision', body: {
        'employeeCode': employeeCode.trim(),
        if ((phoneNumber ?? '').trim().isNotEmpty)
          'phoneNumber': phoneNumber!.trim(),
        'preferredUsername': preferredUsername?.trim(),
        'rememberMe': rememberMe,
      }).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        return json;
      }

      final statusCode = response.statusCode;
      final message = switch (statusCode) {
        400 => 'بيانات الموظف غير صالحة.',
        404 => 'لم يتم العثور على الموظف الرسمي.',
        409 => 'هذا الموظف أو حسابه موجود بالفعل.',
        _ => 'تعذر إنشاء حساب الموظف الرسمي.',
      };

      return {'statusCode': statusCode, 'message': message};
    } on TimeoutException {
      return {
        'statusCode': 500,
        'message': 'انتهت مهلة الاتصال بالخادم أثناء إنشاء حساب الموظف.'
      };
    } on SocketException {
      return {
        'statusCode': 500,
        'message': 'تعذر الاتصال بالخادم أثناء إنشاء حساب الموظف.'
      };
    } on HttpException {
      return {
        'statusCode': 500,
        'message': 'تعذر الاتصال بالخادم أثناء إنشاء حساب الموظف.'
      };
    } catch (_) {
      return {'statusCode': 500, 'message': 'تعذر إنشاء حساب الموظف الرسمي.'};
    }
  }

  Future<String?> completeEmployeePasswordSetup({
    required String setupToken,
    required String newPassword,
    required String confirmPassword,
  }) async {
    try {
      final response =
          await _request('POST', '/auth/mobile/employee/password-setup', body: {
        'setupToken': setupToken,
        'newPassword': newPassword,
        'confirmPassword': confirmPassword,
      }).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200 || response.statusCode == 204) {
        return null;
      }
      if (response.statusCode == 400) {
        return 'رمز إعداد كلمة المرور غير صالح أو كلمة المرور غير متطابقة.';
      }
      return 'تعذر إعداد كلمة المرور لهذا الموظف.';
    } on TimeoutException {
      return 'انتهت مهلة إعداد كلمة المرور.';
    } on SocketException {
      return 'تعذر الاتصال بالخادم أثناء إعداد كلمة المرور.';
    } on HttpException {
      return 'تعذر الاتصال بالخادم أثناء إعداد كلمة المرور.';
    } catch (_) {
      return 'تعذر إعداد كلمة المرور.';
    }
  }

  Future<void> logout() async {
    if (_disposed) return;
    clearProtectedAreasGrant();
    if (_token != null) {
      await _request('POST', '/auth/logout', token: _token);
    }
    await _storage.delete(key: _tokenKey);
    _token = null;
    user = null;
    _notifyIfActive();
  }

  Future<String?> changeUsername(String password, String username) async {
    if (_disposed) return null;
    final response = await _request('PUT', '/auth/username',
        token: _token,
        body: {'currentPassword': password, 'username': username});
    if (response.statusCode != 200) {
      return response.statusCode == 409
          ? 'اسم المستخدم مستخدم بالفعل.'
          : 'تعذر تغيير اسم المستخدم.';
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    clearProtectedAreasGrant();
    _token = json['token'] as String;
    user = AuthUser.fromJson(json['user'] as Map<String, dynamic>);
    await _storage.write(key: _tokenKey, value: _token);
    await _storage.write(key: _usernameKey, value: user!.username);
    _notifyIfActive();
    return null;
  }

  Future<String?> changePassword(String currentPassword, String newPassword,
      String confirmPassword) async {
    if (_disposed) return 'تعذر تغيير كلمة المرور.';
    final response =
        await _request('PUT', '/auth/password', token: _token, body: {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
      'confirmPassword': confirmPassword
    });
    if (response.statusCode == 204) {
      await logout();
      return null;
    }
    return 'تعذر تغيير كلمة المرور.';
  }

  Future<Map<String, dynamic>> beginAdministrativeRecovery(
    String username,
  ) async {
    if (_disposed || _token == null || username.trim().isEmpty) {
      return {'success': false, 'message': 'بيانات الاستعادة غير مكتملة.'};
    }

    try {
      final response = await _request(
        'POST',
        '/auth/admin/recovery/start',
        token: _token,
        body: {'username': username.trim()},
      ).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final resetToken = json['resetToken'] as String?;
        return {
          'success': true,
          'message': json['message'] as String? ?? 'تم تجهيز استعادة الحساب.',
          'resetToken': resetToken,
        };
      }

      final message = _extractErrorMessage(response.body);
      return {'success': false, 'message': message};
    } on TimeoutException {
      return {'success': false, 'message': 'انتهت مهلة طلب استعادة الحساب.'};
    } on SocketException {
      return {
        'success': false,
        'message': 'تعذر الاتصال بالخادم أثناء استعادة الحساب.'
      };
    } catch (_) {
      return {'success': false, 'message': 'تعذر بدء استعادة الحساب.'};
    }
  }

  Future<List<Map<String, dynamic>>> listAccountRecoveryRequests() async {
    if (_disposed || _token == null) return const [];
    final response = await _request(
      'GET',
      '/auth/admin/recovery/requests',
      token: _token,
    ).timeout(const Duration(seconds: 12));
    if (response.statusCode < 200 || response.statusCode >= 300)
      return const [];
    final decoded = jsonDecode(response.body);
    if (decoded is! List) return const [];
    return decoded.whereType<Map<String, dynamic>>().toList();
  }

  Future<List<Map<String, dynamic>>> searchOfficialRecoveryMatches({
    required String accountType,
    required String term,
  }) async {
    if (_disposed || _token == null || term.trim().isEmpty) return const [];

    if (accountType == 'Employee' || accountType == 'Supplier') {
      final response = await _request(
        'GET',
        '/auth/admin/recovery/matches?accountType=${Uri.encodeQueryComponent(accountType)}&term=${Uri.encodeQueryComponent(term.trim())}',
        token: _token,
      ).timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300)
        return const [];
      final decoded = jsonDecode(response.body);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map((match) => {
                ...match,
                'customerId': null,
              })
          .toList();
    }

    if (accountType != 'Customer') return const [];

    final searchResponse = await _request(
      'GET',
      '/customers/search?term=${Uri.encodeQueryComponent(term.trim())}',
      token: _token,
    ).timeout(const Duration(seconds: 12));
    if (searchResponse.statusCode < 200 || searchResponse.statusCode >= 300)
      return const [];

    final decoded = jsonDecode(searchResponse.body);
    if (decoded is! List) return const [];

    final matches = <Map<String, dynamic>>[];
    for (final item in decoded.whereType<Map<String, dynamic>>()) {
      final customerId = (item['customerId'] as num?)?.toInt() ?? 0;
      if (customerId <= 0) continue;
      final accessResponse = await _request(
        'GET',
        '/customers/$customerId/mobile-access',
        token: _token,
      ).timeout(const Duration(seconds: 12));
      final access =
          accessResponse.statusCode >= 200 && accessResponse.statusCode < 300
              ? (jsonDecode(accessResponse.body) as List?)
                      ?.whereType<Map<String, dynamic>>()
                      .toList() ??
                  const <Map<String, dynamic>>[]
              : const <Map<String, dynamic>>[];
      matches.add({...item, 'mobileAccess': access});
    }
    return matches;
  }

  Future<bool> approveAccountRecovery(
      int recoveryRequestId, int targetUserId) async {
    if (_disposed || _token == null) return false;
    final response = await _request(
      'POST',
      '/auth/admin/recovery/approve',
      token: _token,
      body: {
        'recoveryRequestId': recoveryRequestId,
        'targetUserId': targetUserId
      },
    ).timeout(const Duration(seconds: 12));
    return response.statusCode >= 200 && response.statusCode < 300;
  }

  Future<bool> rejectAccountRecovery(int recoveryRequestId,
      {String? reason}) async {
    if (_disposed || _token == null) return false;
    final response = await _request(
      'POST',
      '/auth/admin/recovery/reject',
      token: _token,
      body: {'recoveryRequestId': recoveryRequestId, 'reason': reason},
    ).timeout(const Duration(seconds: 12));
    return response.statusCode >= 200 && response.statusCode < 300;
  }

  Future<Map<String, dynamic>> completeAdministrativeRecovery({
    required String resetToken,
    required String newPassword,
    required String confirmPassword,
  }) async {
    if (_disposed || _token == null) {
      return {
        'success': false,
        'message': 'جلسة الإدارة مطلوبة لإكمال الاستعادة.'
      };
    }

    try {
      final response = await _request(
        'POST',
        '/auth/admin/recovery/complete',
        token: _token,
        body: {
          'resetToken': resetToken.trim(),
          'newPassword': newPassword,
          'confirmPassword': confirmPassword,
        },
      ).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200 || response.statusCode == 204) {
        return {'success': true, 'message': 'تمت استعادة كلمة المرور بنجاح.'};
      }

      final message = _extractErrorMessage(response.body);
      return {'success': false, 'message': message};
    } on TimeoutException {
      return {'success': false, 'message': 'انتهت مهلة إكمال استعادة الحساب.'};
    } on SocketException {
      return {
        'success': false,
        'message': 'تعذر الاتصال بالخادم أثناء إكمال الاستعادة.'
      };
    } catch (_) {
      return {'success': false, 'message': 'تعذر إكمال استعادة الحساب.'};
    }
  }

  String _extractErrorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'];
        if (message is String && message.trim().isNotEmpty) {
          return message;
        }
      }
      if (decoded is Map) {
        final message = decoded['message'];
        if (message is String && message.trim().isNotEmpty) {
          return message;
        }
      }
    } catch (_) {}
    return 'تعذر تنفيذ العملية.';
  }

  Future<AuthUser?> _me(String token) async {
    final response = await _request('GET', '/auth/me', token: token);
    return response.statusCode == 200
        ? AuthUser.fromJson(jsonDecode(response.body) as Map<String, dynamic>)
        : null;
  }

  Future<ApiResponse> _request(String method, String path,
      {String? token, Map<String, dynamic>? body}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.openUrl(method, Uri.parse('$_baseUrl$path'));
      if (token != null) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $token',
        );
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close();
      final text = await utf8.decoder.bind(response).join();
      return ApiResponse(response.statusCode, text);
    } finally {
      client.close();
    }
  }
}

class ApiResponse {
  const ApiResponse(this.statusCode, this.body);
  final int statusCode;
  final String body;
}
