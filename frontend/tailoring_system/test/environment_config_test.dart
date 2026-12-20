import 'package:flutter_test/flutter_test.dart';

import 'package:tailoring_system/core/environment_config.dart';

void main() {
  test('development uses localhost and a development storage namespace', () {
    if (EnvironmentConfig.isProduction) return;

    expect(EnvironmentConfig.isDevelopment, isTrue);
    expect(EnvironmentConfig.apiBaseUrl,
        'http://127.0.0.1:5093');
    expect(EnvironmentConfig.storageKey('auth_token'),
        'lumar_auth_token');
  });

  test('production contract validates the exact Hetzner URL', () {
    if (!EnvironmentConfig.isProduction) return;

    expect(EnvironmentConfig.storageKey('auth_token'),
        'lumar_production_auth_token');
    if (EnvironmentConfig.configuredApiUrl ==
        'https://2.29.192.5') {
      expect(EnvironmentConfig.apiBaseUrl, 'https://2.29.192.5');
      expect(EnvironmentConfig.validate, returnsNormally);
    } else {
      expect(EnvironmentConfig.validate, throwsStateError);
    }
  });
}
