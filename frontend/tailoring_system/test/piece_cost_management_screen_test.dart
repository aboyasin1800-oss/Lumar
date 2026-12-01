import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tailoring_system/core/theme/app_theme.dart';
import 'package:tailoring_system/screens/settings/measurement_cost_rules_editor.dart';
import 'package:tailoring_system/screens/settings/piece_cost_management_screen.dart';
import 'package:tailoring_system/services/ui_scale_state.dart';
import 'package:tailoring_system/widgets/keyboard_policy.dart';

const _management = '/piece-cost-management';
const _kotRules = '$_management/3/measurement-costs';
const _pantsRules = '$_management/7/measurement-costs';
const _entryTitle = 'إدارة قواعد التكاليف حسب القياسات';
const _minimum = 'من (يشمل)';
const _maximum = 'إلى (لا يشمل)';
const _reason = 'سبب التغيير';
const _consumables = 'تكلفة الأدوات والمستهلكات';
const _ironing = 'تكاليف الأدوات المستخدمة';
const _fixed = 'تكلفة التشغيل الثابتة';
const _editGroup = 'تعديل المجموعة';
const _publishGroup = 'نشر المجموعة';
const _cancelEdit = 'إلغاء التعديل';
const _disableGroup = 'تعطيل المجموعة';

void main() {
  testWidgets('the main entry opens the selected piece and keeps legacy save',
      (tester) async {
    final api = _CostApi();
    final uiScale = UiScaleState();
    await tester.binding.setSurfaceSize(const Size(560, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(uiScale.dispose);

    await http.runWithClient(() async {
      await tester.pumpWidget(_app(
        const PieceCostManagementScreen(),
        uiScale,
        mode: ThemeMode.dark,
      ));
      await tester.pumpAndSettle();

      final entry = find.text(_entryTitle);
      final summary = find.text('ملخص تكاليف القطعة');
      expect(entry, findsOneWidget);
      expect(tester.getTopLeft(entry).dy,
          greaterThan(tester.getBottomLeft(summary).dy));
      expect(find.byTooltip('قواعد تكاليف القياسات'), findsNothing);

      final picker = find.byType(DropdownButtonFormField<int>);
      await _tap(tester, picker);
      await _tap(tester, find.text('كوت (KOT)').last);
      await _tap(tester, entry);

      final editor = tester.widget<MeasurementCostRulesEditor>(
        find.byType(MeasurementCostRulesEditor),
      );
      expect(editor.productTypeId, 3);
      expect(find.text('قواعد تكاليف كوت'), findsOneWidget);
      expect(api.reads.where((path) => path.endsWith('/measurement-costs')),
          [_kotRules]);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.state<FormFieldState<int>>(picker).value, 3);
      final sewing = _input('أجور الخياطة');
      await tester.ensureVisible(sewing);
      await tester.enterText(sewing, '1350');
      await _tap(tester, find.text('حفظ التكاليف'));
      expect(api.writes, hasLength(1));
      final saved = api.writes.single;
      expect(saved.url.path, '$_management/3');
      expect(jsonDecode(saved.body),
          containsPair('expectedVersion', 'legacy-kot'));
      expect(jsonDecode(saved.body), containsPair('sewingCost', 1350));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, api.client);
  });

  testWidgets('Enter advances through drafts; first publish locks the group',
      (tester) async {
    final api = _CostApi();
    final uiScale = UiScaleState();
    addTearDown(uiScale.dispose);

    await http.runWithClient(() async {
      await tester.pumpWidget(_app(
        const MeasurementCostRulesEditor(productTypeId: 3, pieceName: 'كوت'),
        uiScale,
      ));
      await tester.pumpAndSettle();

      await _typeAndSubmit(tester, _input('تكلفة خياطة القطعة'), '1200');
      await _chooseMeasurementAndAdd(tester, groupIndex: 0);
      _expectInputFocus(tester, _minimum);
      await _tap(tester, find.text('إضافة قاعدة (1)'));
      _expectInputFocus(tester, _minimum, index: 1);
      await tester.ensureVisible(_input(_minimum));
      await tester.tap(_input(_minimum));
      await tester.pumpAndSettle();

      for (final (label, index, value) in [
        (_minimum, 0, '30'),
        (_maximum, 0, '40'),
        (_consumables, 0, '100'),
        (_minimum, 1, '40'),
        (_maximum, 1, '50'),
        (_consumables, 1, '150'),
        (_reason, 0, 'مستهلكات كوت'),
      ]) {
        _expectInputFocus(tester, label, index: index);
        await _typeAndSubmit(tester, _input(label, index: index), value);
      }

      await _chooseMeasurementAndAdd(tester, groupIndex: 1);
      _expectInputFocus(tester, _minimum, index: 2);
      for (final (label, index, value) in [
        (_minimum, 2, '30'),
        (_maximum, 2, '40'),
        (_ironing, 0, '300'),
        (_fixed, 0, '400'),
      ]) {
        _expectInputFocus(tester, label, index: index);
        await _typeAndSubmit(tester, _input(label, index: index), value);
      }
      _expectInputFocus(tester, _reason, index: 1);
      await _typeAndSubmit(tester, _input(_reason, index: 1), 'تشغيل كوت',
          action: TextInputAction.done);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(api.writes, isEmpty);
      expect(find.text('المجموعة 1 · غير مفعلة'), findsOneWidget);
      expect(find.text('المجموعة 2 · غير مفعلة'), findsOneWidget);

      await _tap(tester, find.text(_publishGroup).last);
      expect(api.writes.single.url.path, '$_kotRules/groups/2');
      expect(find.text('المجموعة 2 · منشورة'), findsOneWidget);
      expect(find.text(_publishGroup), findsOneWidget);
      expect(find.text(_editGroup), findsOneWidget);
      expect(tester.widget<TextField>(_input(_fixed)).enabled, isFalse);

      final disable = find.widgetWithText(OutlinedButton, _disableGroup);
      final confirm = find.widgetWithText(FilledButton, _disableGroup);
      await _tap(tester, disable);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await _tap(tester, find.widgetWithText(TextButton, 'إلغاء'));
      expect(api.writes, hasLength(1));
      expect(find.text('المجموعة 2 · منشورة'), findsOneWidget);
      await _tap(tester, disable);
      final disableReason = find.descendant(
        of: find.byType(AlertDialog),
        matching: _inputs(_reason),
      );
      await tester.enterText(disableReason, 'تعطيل مؤقت');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      await _tap(tester, confirm);
      expect(api.writes, hasLength(2));
      final disabled = api.writes.last;
      expect(disabled.url.path, '$_kotRules/groups/2');
      expect(jsonDecode(disabled.body), {
        'expectedVersion': 'rules-kot-1',
        'measurementFieldId': 116,
        'enabled': false,
        'reason': 'تعطيل مؤقت',
        'bands': [],
      });
      expect(find.text('المجموعة 2 · غير مفعلة'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, api.client);
  });

  testWidgets('pants rules reopen locked and only change on explicit publish',
      (tester) async {
    final api = _CostApi();
    final uiScale = UiScaleState();
    addTearDown(uiScale.dispose);

    await http.runWithClient(() async {
      await tester.pumpWidget(_app(const PieceCostManagementScreen(), uiScale));
      await tester.pumpAndSettle();
      await _tap(tester, find.byType(DropdownButtonFormField<int>));
      await _tap(tester, find.text('بنطلون (PANTS)').last);
      final entry = find.text(_entryTitle);
      await _tap(tester, entry);
      _expectPublishedPants(tester, firstCost: 280);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, entry);
      _expectPublishedPants(tester, firstCost: 280);
      await _tap(tester, _input(_consumables));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await _pressEnterOn(tester, find.text(_editGroup).first);
      _expectPublishedPants(tester, firstCost: 280);
      expect(api.writes, isEmpty);

      await _tap(tester, find.text(_editGroup).first);
      final pickers = find.byType(DropdownButton<int>);
      expect(tester.widget<DropdownButton<int>>(pickers.first).onChanged,
          isNotNull);
      expect(
          tester.widget<DropdownButton<int>>(pickers.last).onChanged, isNull);
      expect(tester.widget<TextField>(_input(_consumables)).controller!.text,
          '280');
      await _typeAndSubmit(tester, _input(_consumables), '875');
      _expectInputFocus(tester, _minimum, index: 1);
      await _tap(tester, find.text('إضافة قاعدة (6)'));
      expect(_inputs(_consumables), findsNWidgets(7));
      await _tap(tester, find.byTooltip('حذف النطاق').last);
      expect(_inputs(_consumables), findsNWidgets(6));

      final readsBeforeCancel =
          api.reads.where((path) => path == _pantsRules).length;
      await _tap(tester, find.text(_cancelEdit));
      _expectPublishedPants(tester, firstCost: 280);
      expect(api.reads.where((path) => path == _pantsRules),
          hasLength(readsBeforeCancel + 1));
      expect(api.writes, isEmpty);

      await _tap(tester, find.text(_editGroup).first);
      await _typeAndSubmit(tester, _input(_consumables), '310');
      await _typeAndSubmit(tester, _input(_reason), 'تحديث تكلفة البنطلون');
      await _pressEnterOn(tester, find.text(_publishGroup),
          key: LogicalKeyboardKey.numpadEnter);
      expect(api.writes, isEmpty);
      await _tap(tester, find.text(_publishGroup));
      final published = api.writes.single;
      expect(published.url.path, '$_pantsRules/groups/1');
      final values = jsonDecode(published.body) as Map<String, dynamic>;
      expect(values, containsPair('expectedVersion', 'pants-2'));
      expect(values, containsPair('measurementFieldId', 171));
      expect(values, containsPair('reason', 'تحديث تكلفة البنطلون'));
      expect(values['bands'], hasLength(6));
      expect((values['bands'] as List).first,
          containsPair('consumablesCost', 310));
      _expectPublishedPants(tester, firstCost: 310);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, entry);
      _expectPublishedPants(tester, firstCost: 310);
      expect(api.writes, hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, api.client);
  });
}

Widget _app(Widget screen, UiScaleState uiScale,
        {ThemeMode mode = ThemeMode.light}) =>
    MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: mode,
      builder: (context, child) => KeyboardPolicy(
        uiScale: uiScale,
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
      home: screen,
    );

Finder _inputs(String label) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label);

Finder _input(String label, {int index = 0}) => _inputs(label).at(index);

void _expectPublishedPants(WidgetTester tester, {required int firstCost}) {
  final pickers = find.byType(DropdownButtonFormField<int>);
  expect(tester.state<FormFieldState<int>>(pickers.first).value, 171);
  expect(tester.state<FormFieldState<int>>(pickers.last).value, 172);
  expect(
      tester
          .widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>))
          .map((picker) => picker.onChanged),
      everyElement(isNull));
  for (final (label, values) in [
    (
      _minimum,
      [
        ...List.generate(6, (index) => 30 + index * 2),
        ...List.generate(7, (index) => 20 + index * 2)
      ]
    ),
    (
      _maximum,
      [
        ...List.generate(6, (index) => 32 + index * 2),
        ...List.generate(7, (index) => 22 + index * 2)
      ]
    ),
    (_consumables, [firstCost, 290, 300, 310, 320, 330]),
    (_ironing, List.generate(7, (index) => 300 + index * 10)),
    (_fixed, List.generate(7, (index) => 400 + index * 10)),
  ]) {
    final inputs = tester.widgetList<TextField>(_inputs(label));
    expect(inputs.map((field) => field.controller!.text),
        values.map((value) => '$value'));
    expect(inputs.map((field) => field.enabled), everyElement(isFalse));
  }
  expect(find.text('المجموعة 1 · منشورة'), findsOneWidget);
  expect(find.text('المجموعة 2 · منشورة'), findsOneWidget);
  expect(find.text(_editGroup), findsNWidgets(2));
  expect(find.text(_disableGroup), findsNWidgets(2));
  expect(find.text(_publishGroup), findsNothing);
  expect(find.textContaining('إضافة قاعدة'), findsNothing);
  expect(find.byTooltip('حذف النطاق'), findsNothing);
}

void _expectInputFocus(WidgetTester tester, String label, {int index = 0}) {
  expect(
      tester
          .widget<TextField>(_input(label, index: index))
          .focusNode!
          .hasPrimaryFocus,
      isTrue,
      reason: '$label at index $index');
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _pressEnterOn(WidgetTester tester, Finder label,
    {LogicalKeyboardKey key = LogicalKeyboardKey.enter}) async {
  final focus = Focus.of(tester.element(label));
  focus.requestFocus();
  await tester.pumpAndSettle();
  expect(focus.hasPrimaryFocus, isTrue);
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _typeAndSubmit(WidgetTester tester, Finder input, String text,
    {TextInputAction action = TextInputAction.next}) async {
  expect(tester.widget<TextField>(input).textInputAction, action);
  await tester.enterText(input, text);
  await tester.testTextInput.receiveAction(action);
  await tester.pumpAndSettle();
}

Future<void> _chooseMeasurementAndAdd(WidgetTester tester,
    {required int groupIndex}) async {
  final picker = find.byType(DropdownButton<int>).at(groupIndex);
  expect(tester.widget<DropdownButton<int>>(picker).focusNode!.hasPrimaryFocus,
      isTrue);
  for (final key in [
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
  ]) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }
}

class _CostApi {
  final reads = <String>[];
  final writes = <http.Request>[];
  int _kotVersion = 0;
  Map<String, dynamic>? _kotGroup;
  int _pantsVersion = 2;
  List<Map<String, dynamic>> _pantsConsumables = [
    for (var index = 0; index < 6; index++)
      {
        'minimum': 30 + index * 2,
        'maximum': 32 + index * 2,
        'consumablesCost': 280 + index * 10
      },
  ];

  http.Client client() => MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET') {
          reads.add(path);
          return switch (path) {
            _management => _json([
                {'productTypeId': 1, 'code': 'TH', 'pieceName': 'ثوب'},
                {
                  'productTypeId': 3,
                  'code': 'KOT',
                  'pieceName': 'كوت',
                  'version': 'legacy-kot',
                  'sewingCost': 1200
                },
                {'productTypeId': 7, 'code': 'PANTS', 'pieceName': 'بنطلون'},
              ]),
            _kotRules => _json(_kotSettings()),
            _pantsRules => _json(_pantsSettings()),
            '/settings/by-key/Currency' => _json({'settingValue': 'ريال'}),
            '/settings/by-key/PreferredCurrency' =>
              _json({'settingValue': 'YER'}),
            _ => throw StateError('Unexpected GET $path'),
          };
        }
        writes.add(request);
        if (request.method == 'PUT' && path == '$_kotRules/groups/2') {
          final values = jsonDecode(request.body) as Map<String, dynamic>;
          _kotVersion++;
          _kotGroup = values['enabled'] == true
              ? {
                  'groupNumber': 2,
                  'groupVersionId': _kotVersion,
                  'measurementFieldId': values['measurementFieldId'],
                  'isCurrentField': true,
                  'bands': values['bands'],
                }
              : null;
          return _json(_kotSettings());
        }
        if (request.method == 'PUT' && path == '$_pantsRules/groups/1') {
          final values = jsonDecode(request.body) as Map<String, dynamic>;
          _pantsConsumables =
              (values['bands'] as List).cast<Map<String, dynamic>>();
          _pantsVersion++;
          return _json(_pantsSettings());
        }
        if (request.method == 'PUT' && path == '$_management/3') {
          return _json({
            'productTypeId': 3,
            'code': 'KOT',
            'pieceName': 'كوت',
            'version': 'legacy-kot-saved',
            'sewingCost': 1350
          });
        }
        throw StateError('Unexpected ${request.method} $path');
      });

  Map<String, dynamic> _kotSettings() => {
        'version': 'rules-kot-$_kotVersion',
        'sewingCost': 1200,
        'requiredGroups': _kotGroup == null ? 0 : 2,
        'groups': [if (_kotGroup != null) _kotGroup],
        'fields': [
          {
            'measurementFieldId': 116,
            'nameAr': 'الطول',
            'unit': 'in',
            'code': 'LENGTH'
          },
        ],
      };

  Map<String, dynamic> _pantsSettings() => {
        'version': 'pants-$_pantsVersion',
        'sewingCost': 1200,
        'requiredGroups': 3,
        'fields': [
          {
            'measurementFieldId': 171,
            'nameAr': 'الطول',
            'unit': 'in',
            'code': 'LENGTH'
          },
          {
            'measurementFieldId': 172,
            'nameAr': 'الخصر',
            'unit': 'in',
            'code': 'WAIST'
          },
        ],
        'groups': [
          {
            'groupNumber': 1,
            'measurementFieldId': 171,
            'groupVersionId': 10 + _pantsVersion,
            'isCurrentField': true,
            'bands': _pantsConsumables
          },
          {
            'groupNumber': 2,
            'measurementFieldId': 172,
            'groupVersionId': 21,
            'isCurrentField': true,
            'bands': [
              for (var index = 0; index < 7; index++)
                {
                  'minimum': 20 + index * 2,
                  'maximum': 22 + index * 2,
                  'ironingAndPackagingCost': 300 + index * 10,
                  'fixedOperatingCost': 400 + index * 10
                },
            ]
          },
        ],
      };

  http.Response _json(Object body) =>
      http.Response(jsonEncode(body), 200, headers: const {
        'content-type': 'application/json; charset=utf-8',
      });
}
