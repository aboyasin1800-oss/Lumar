import 'package:flutter_test/flutter_test.dart';

import 'package:tailoring_system/screens/module_screens.dart';
import 'package:tailoring_system/screens/financial/finance_views.dart';
import 'package:tailoring_system/services/auth_state.dart';
import 'package:tailoring_system/services/theme_state.dart';
import 'package:tailoring_system/services/ui_scale_state.dart';

void main() {
  test('dashboard module mapping resolves by typed module index', () {
    expect(
      resolveWorkspaceRouteForModule(12)?.routeId,
      '/finance',
    );
    expect(resolveWorkspaceRouteForModule(12)?.title, 'المالية');

    expect(
      resolveWorkspaceRouteForModule(41)?.routeId,
      '/expenses',
    );
    expect(resolveWorkspaceRouteForModule(41)?.title, 'المصروفات');

    expect(
      resolveWorkspaceRouteForModule(13)?.routeId,
      '/pricing',
    );
    expect(resolveWorkspaceRouteForModule(13)?.title, 'التسعير');

    expect(
      resolveWorkspaceRouteForModule(18)?.routeId,
      '/settings',
    );
    expect(resolveWorkspaceRouteForModule(18)?.title, 'الإعدادات');

    expect(
      resolveWorkspaceRouteForModule(19)?.routeId,
      '/ready-made-production',
    );
    expect(
      resolveWorkspaceRouteForModule(19)?.title,
      'الإنتاج الجاهز من منتجاتنا',
    );

    expect(
      resolveWorkspaceRouteForModule(-18)?.routeId,
      '/settings/account-recovery',
    );
  });

  test('all dashboard module IDs resolve with title route and icon', () {
    expect(
      dashboardModuleIndices.toSet().length,
      dashboardModuleIndices.length,
      reason: 'duplicate module ID in dashboard list',
    );

    for (final moduleIndex in dashboardModuleIndices) {
      final destination = resolveWorkspaceRouteForModule(moduleIndex);
      expect(destination, isNotNull,
          reason: 'missing mapping for $moduleIndex');
      expect(destination!.routeId, isNotEmpty);
      expect(destination.title, isNotEmpty);
      expect(destination.icon.codePoint, greaterThan(0));
    }
  });

  test('workspace registry has no duplicate module or route IDs', () {
    final moduleIds = workspaceRegistry
        .where((destination) => destination.moduleIndex != null)
        .map((destination) => destination.moduleIndex!)
        .toList();
    expect(moduleIds.toSet().length, moduleIds.length,
        reason: 'duplicate module index in workspace registry');

    final routeIds =
        workspaceRegistry.map((destination) => destination.routeId).toList();
    expect(routeIds.toSet().length, routeIds.length,
        reason: 'duplicate route ID in workspace registry');
  });

  test('expense route opens the existing operating expenses screen', () {
    final screen = screenForIndex(
      41,
      AuthState.instance,
      ThemeState(),
      UiScaleState(),
    );
    expect(screen, isA<OperatingExpensesScreen>());
  });
}
