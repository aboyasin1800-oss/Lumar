class EnvironmentConfig {
  static const String environment =
      String.fromEnvironment('LUMAR_ENVIRONMENT', defaultValue: 'development');
  static const String configuredApiUrl =
      String.fromEnvironment('LUMAR_API_URL', defaultValue: '');

  static const String developmentApiUrl = 'http://127.0.0.1:5093';
  static const String productionApiUrl = 'https://2.29.192.5';

  static bool get isProduction => environment == 'production';
  static bool get isDevelopment => environment == 'development';

  static String get apiBaseUrl {
    if (isProduction) {
      if (configuredApiUrl != productionApiUrl) {
        throw StateError(
          'LUMAR_PRODUCTION_CONFIG_INVALID: expected '
          '$productionApiUrl but LUMAR_API_URL was '
          '${configuredApiUrl.isEmpty ? 'not provided' : configuredApiUrl}',
        );
      }
      return productionApiUrl;
    }

    if (isDevelopment) {
      return configuredApiUrl.isEmpty
          ? developmentApiUrl
          : configuredApiUrl;
    }

    throw StateError(
      'LUMAR_ENVIRONMENT_CONFIG_INVALID: unsupported environment "$environment"',
    );
  }

  static String get displayName =>
      isProduction ? 'لومار — الإنتاج' : 'لومار لإدارة الأعمال';

  static String storageKey(String key) {
    if (isProduction) {
      return switch (key) {
        'auth_token' => 'lumar_production_auth_token',
        'remembered_username' => 'lumar_production_remembered_username',
        'sidebar_visible' => 'lumar_production_sidebar_visible',
        'theme_preference' => 'lumar_production_theme_preference',
        'ui_scale' => 'lumar_production_ui_scale',
        'sales_reference_snapshot_v1' =>
          'lumar_production_sales_reference_snapshot_v1',
        'workspace_pinned_route_ids' =>
          'lumar_production_workspace_pinned_route_ids',
        'workspace_taskbar_size' =>
          'lumar_production_workspace_taskbar_size',
        'sales_active_session_v1' =>
          'lumar_production_sales_active_session_v1',
        'supplier_purchasing_screen_dark_mode' =>
          'lumar_production_supplier_purchasing_screen_dark_mode',
        'pending_measurement_card_bulk' =>
          'lumar_production_pending_measurement_card_bulk',
        _ => 'lumar_production_$key',
      };
    }

    return switch (key) {
      'auth_token' => 'lumar_auth_token',
      'remembered_username' => 'lumar_remembered_username',
      'sidebar_visible' => 'lumar_sidebar_visible',
      'theme_preference' => 'lumar_theme_preference',
      'ui_scale' => 'lumar_ui_scale',
      'sales_reference_snapshot_v1' => 'lumar_sales_reference_snapshot_v1',
      'workspace_pinned_route_ids' => 'lumar_workspace_pinned_route_ids',
      'workspace_taskbar_size' => 'lumar_workspace_taskbar_size',
      'sales_active_session_v1' => 'lumar_sales_active_session_v1',
      'supplier_purchasing_screen_dark_mode' =>
        'supplier_purchasing_screen_dark_mode',
      'pending_measurement_card_bulk' =>
        'lumar_pending_measurement_card_bulk',
      _ => key,
    };
  }

  static String localCacheFileName(String fileName) =>
      isProduction ? 'lumar_production_$fileName' : 'lumar_$fileName';

  static void validate() {
    apiBaseUrl;
  }
}
