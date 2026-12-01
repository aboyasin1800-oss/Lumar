import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/authenticated_api_client.dart';
import '../../services/auth_state.dart';

class MeasurementCostRulesEditor extends StatefulWidget {
  const MeasurementCostRulesEditor({
    super.key,
    required this.productTypeId,
    required this.pieceName,
  });

  final int productTypeId;
  final String pieceName;

  @override
  State<MeasurementCostRulesEditor> createState() =>
      _MeasurementCostRulesEditorState();
}

class _MeasurementCostRulesEditorState
    extends State<MeasurementCostRulesEditor> {
  late final _api = AuthenticatedApiClient(auth: AuthState.instance);
  final _sewing = TextEditingController();
  final _measurementFocus = [FocusNode(), FocusNode()];
  Map<String, dynamic>? _settings;
  String? _error;
  bool _busy = false;

  String get _path =>
      '/piece-cost-management/${widget.productTypeId}/measurement-costs';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _sewing.dispose();
    for (final node in _measurementFocus) {
      node.dispose();
    }
    super.dispose();
  }

  Future<void> _perform(Future<Map<String, dynamic>> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await action();
      if (!mounted) return;
      setState(() {
        _settings = result;
        _sewing.text = '${result['sewingCost']}';
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reload() => _perform(() => _api.getObject(_path));

  Future<void> _saveSewing() async {
    final value = _currency(_sewing.text);
    if (value == null || value <= 0) {
      setState(() => _error = 'أدخل تكلفة خياطة موجبة بدقة أربع منازل عشرية.');
      return;
    }
    await _perform(() => _api.putObject('$_path/sewing', {
          'expectedVersion': _settings!['version'],
          'sewingCost': value,
        }));
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    return Scaffold(
      appBar: AppBar(
        title: Text('قواعد تكاليف ${widget.pieceName}'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _busy ? null : _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_error case final error?)
              Text(error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (settings != null) ...[
              _numberField(
                _sewing,
                'تكلفة خياطة القطعة',
                enabled: !_busy,
                nextFocus: _measurementFocus.first,
                fallbackFocus: _measurementFocus.last,
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton(
                  onPressed: _busy ? null : _saveSewing,
                  child: const Text('حفظ تكلفة الخياطة'),
                ),
              ),
              for (final (index, focus) in _measurementFocus.indexed) ...[
                const Divider(),
                _RuleGroupEditor(
                  key: ValueKey('${settings['version']}:${index + 1}'),
                  group: index + 1,
                  settings: settings,
                  busy: _busy,
                  measurementFocus: focus,
                  nextMeasurementFocus:
                      index == 0 ? _measurementFocus.last : null,
                  reload: _reload,
                  publish: (values) => _perform(() =>
                      _api.putObject('$_path/groups/${index + 1}', values)),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _RuleGroupEditor extends StatefulWidget {
  const _RuleGroupEditor({
    super.key,
    required this.group,
    required this.settings,
    required this.busy,
    required this.measurementFocus,
    required this.nextMeasurementFocus,
    required this.reload,
    required this.publish,
  });

  final int group;
  final Map<String, dynamic> settings;
  final bool busy;
  final FocusNode measurementFocus;
  final FocusNode? nextMeasurementFocus;
  final Future<void> Function() reload;
  final Future<void> Function(Map<String, dynamic>) publish;

  @override
  State<_RuleGroupEditor> createState() => _RuleGroupEditorState();
}

class _RuleGroupEditorState extends State<_RuleGroupEditor> {
  final _reason = TextEditingController();
  final _reasonFocus = FocusNode();
  final _addRuleFocus = FocusNode();
  final _rows = <_BandEditors>[];
  int? _field;
  String? _error;
  bool _editing = false;

  Iterable<Map<String, dynamic>> get _fields =>
      (widget.settings['fields'] as List).cast<Map<String, dynamic>>();

  bool get _published =>
      (widget.settings['requiredGroups'] as int) & (1 << (widget.group - 1)) !=
      0;

  bool get _editable => !_published || _editing;
  bool get _canEdit => _editable && !widget.busy;

  bool get _hasOfficialField =>
      _fields.any((field) => field['measurementFieldId'] == _field);

  @override
  void initState() {
    super.initState();
    _restorePublished();
  }

  void _restorePublished() {
    _reason.clear();
    _error = null;
    _field = null;
    _clearRows();
    for (final entry in widget.settings['groups'] as List) {
      if (entry['groupNumber'] != widget.group) continue;
      _field = entry['measurementFieldId'] as int;
      for (final band in entry['bands'] as List) {
        _rows.add(_BandEditors(widget.group, band as Map<String, dynamic>));
      }
      break;
    }
  }

  @override
  void dispose() {
    _reason.dispose();
    _reasonFocus.dispose();
    _addRuleFocus.dispose();
    _clearRows();
    super.dispose();
  }

  void _clearRows() {
    for (final row in _rows) {
      row.dispose();
    }
    _rows.clear();
  }

  void _startEdit() {
    setState(() => _editing = true);
    _focusAfterBuild(widget.measurementFocus);
  }

  Future<void> _cancelEdit() {
    setState(() {
      _editing = false;
      _restorePublished();
    });
    return widget.reload();
  }

  void _selectMeasurement(int? id) {
    if (id != _field) {
      setState(() {
        _field = id;
        _clearRows();
      });
    }
    if (id != null) {
      _focusAfterBuild(
        _rows.isEmpty ? _addRuleFocus : _rows.first.fields.values.first.focus,
      );
    }
  }

  void _addRule() {
    final rule = _BandEditors(widget.group);
    setState(() => _rows.add(rule));
    _focusAfterBuild(rule.fields.values.first.focus);
  }

  void _focusAfterBuild(FocusNode node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.context != null) _focusNext(node);
    });
  }

  FocusNode _nextBandFocus(int rowIndex, int fieldIndex) {
    final fields = _rows[rowIndex].fields.values;
    if (fieldIndex + 1 < fields.length) {
      return fields.elementAt(fieldIndex + 1).focus;
    }
    return rowIndex + 1 < _rows.length
        ? _rows[rowIndex + 1].fields.values.first.focus
        : _reasonFocus;
  }

  Future<void> _confirmDisable() async {
    var reason = '';
    final confirmedReason = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('تعطيل المجموعة'),
          content: TextField(
            autofocus: true,
            maxLength: 400,
            textInputAction: TextInputAction.done,
            onChanged: (value) => setDialogState(() => reason = value.trim()),
            decoration: const InputDecoration(labelText: 'سبب التغيير'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('إلغاء'),
            ),
            _explicitGroupActions(FilledButton(
              onPressed:
                  reason.isEmpty ? null : () => Navigator.pop(context, reason),
              child: const Text('تعطيل المجموعة'),
            )),
          ],
        ),
      ),
    );
    if (mounted && confirmedReason != null) {
      await _publish(enabled: false, reason: confirmedReason);
    }
  }

  Future<void> _publish({required bool enabled, required String reason}) async {
    if (widget.busy || (enabled ? !_editable : !_published || _editing)) return;
    final trimmedReason = reason.trim();
    final values = enabled ? _rows.map((row) => row.toJson()).toList() : [];
    if (trimmedReason.isEmpty ||
        (enabled &&
            (!_hasOfficialField || values.isEmpty || values.contains(null)))) {
      setState(() => _error = 'أكمل القياس والنطاقات والتكاليف وسبب التغيير.');
      return;
    }
    setState(() => _error = null);
    await widget.publish({
      'expectedVersion': widget.settings['version'],
      'measurementFieldId': _field ?? 0,
      'enabled': enabled,
      'reason': trimmedReason,
      'bands': values,
    });
  }

  @override
  Widget build(BuildContext context) {
    final status =
        _editing ? 'مسودة تعديل' : (_published ? 'منشورة' : 'غير مفعلة');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('المجموعة ${widget.group} · $status',
            style: Theme.of(context).textTheme.titleMedium),
        DropdownButtonFormField<int>(
          initialValue: _field,
          focusNode: widget.measurementFocus,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'القياس المؤثر'),
          items: [
            if (_field != null && !_hasOfficialField)
              DropdownMenuItem(
                value: _field,
                enabled: false,
                child: Text('القياس المنشور رقم $_field · غير متاح للاختيار',
                    overflow: TextOverflow.ellipsis),
              ),
            for (final field in _fields)
              DropdownMenuItem(
                value: field['measurementFieldId'] as int,
                child: Text(
                    '${field['nameAr']} (${field['unit']}) · ${field['code']}',
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: _canEdit ? _selectMeasurement : null,
        ),
        for (final (index, row) in _rows.indexed)
          Padding(
            key: ObjectKey(row),
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: Text('النطاق ${index + 1}')),
                  if (_editable)
                    IconButton(
                      tooltip: 'حذف النطاق',
                      onPressed: _canEdit
                          ? () =>
                              setState(() => _rows.removeAt(index).dispose())
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                ]),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    for (final (fieldIndex, entry)
                        in row.fields.entries.indexed)
                      SizedBox(
                        width: 220,
                        child: _numberField(
                          entry.value.controller,
                          entry.key,
                          enabled: _canEdit,
                          focusNode: entry.value.focus,
                          nextFocus: _nextBandFocus(index, fieldIndex),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        if (_editable) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              focusNode: _addRuleFocus,
              onPressed: _canEdit && _hasOfficialField ? _addRule : null,
              icon: const Icon(Icons.add),
              label: Text('إضافة قاعدة (${_rows.length})'),
            ),
          ),
          TextField(
            controller: _reason,
            focusNode: _reasonFocus,
            enabled: _canEdit,
            textInputAction: widget.nextMeasurementFocus == null
                ? TextInputAction.done
                : TextInputAction.next,
            onEditingComplete: widget.nextMeasurementFocus == null
                ? null
                : () => _focusNext(widget.nextMeasurementFocus!),
            maxLength: 400,
            decoration: const InputDecoration(labelText: 'سبب التغيير'),
          ),
        ],
        if (_error case final error?)
          Text(error,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        _explicitGroupActions(Wrap(spacing: 8, runSpacing: 8, children: [
          if (_editable)
            FilledButton(
              onPressed: _canEdit
                  ? () => _publish(enabled: true, reason: _reason.text)
                  : null,
              child: const Text('نشر المجموعة'),
            ),
          if (_editing)
            TextButton(
              onPressed: _canEdit ? _cancelEdit : null,
              child: const Text('إلغاء التعديل'),
            ),
          if (!_editable) ...[
            FilledButton.tonalIcon(
              onPressed: widget.busy ? null : _startEdit,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('تعديل المجموعة'),
            ),
            OutlinedButton(
              onPressed: widget.busy ? null : _confirmDisable,
              child: const Text('تعطيل المجموعة'),
            ),
          ],
        ])),
      ],
    );
  }
}

class _BandEditors {
  _BandEditors(int group, [Map<String, dynamic> values = const {}])
      : keys = {
          'من (يشمل)': 'minimum',
          'إلى (لا يشمل)': 'maximum',
          if (group == 1) 'تكلفة الأدوات والمستهلكات': 'consumablesCost',
          if (group == 2) 'تكاليف الأدوات المستخدمة': 'ironingAndPackagingCost',
          if (group == 2) 'تكلفة التشغيل الثابتة': 'fixedOperatingCost',
        } {
    fields = keys.map((label, key) => MapEntry(label, (
          controller: TextEditingController(text: values[key]?.toString()),
          focus: FocusNode(),
        )));
  }

  final Map<String, String> keys;
  late final Map<String, ({TextEditingController controller, FocusNode focus})>
      fields;

  Map<String, dynamic>? toJson() {
    final values = <String, dynamic>{'bandId': 0};
    for (final entry in fields.entries) {
      final number = _currency(entry.value.controller.text);
      if (number == null) return null;
      values[keys[entry.key]!] = number;
    }
    return values;
  }

  void dispose() {
    for (final field in fields.values) {
      field.controller.dispose();
      field.focus.dispose();
    }
  }
}

num? _currency(String value) {
  final normalized = value.trim().replaceAll(',', '.');
  return RegExp(r'^\d+(\.\d{1,4})?$').hasMatch(normalized)
      ? num.tryParse(normalized)
      : null;
}

void _focusNext(FocusNode node, {FocusNode? fallback}) {
  final target = node.context != null && node.canRequestFocus ? node : fallback;
  if (target == null || target.context == null || !target.canRequestFocus) {
    FocusManager.instance.primaryFocus?.unfocus();
    return;
  }
  FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
    target,
    alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
  );
}

Widget _numberField(
  TextEditingController controller,
  String label, {
  required bool enabled,
  FocusNode? focusNode,
  required FocusNode nextFocus,
  FocusNode? fallbackFocus,
}) =>
    TextField(
      controller: controller,
      enabled: enabled,
      focusNode: focusNode,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      onEditingComplete: () => _focusNext(nextFocus, fallback: fallbackFocus),
      decoration: InputDecoration(labelText: label),
    );

Widget _explicitGroupActions(Widget child) => Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter):
            DoNothingAndStopPropagationIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter):
            DoNothingAndStopPropagationIntent(),
      },
      child: child,
    );
