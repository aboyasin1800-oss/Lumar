import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../../core/document_printing.dart';
import '../../core/ui_palette.dart';

class PrintSettingsScreen extends StatefulWidget {
  const PrintSettingsScreen({super.key});

  @override
  State<PrintSettingsScreen> createState() => _PrintSettingsScreenState();
}

class _PrintSettingsScreenState extends State<PrintSettingsScreen> {
  static const _baseUrl = String.fromEnvironment(
    'LUMAR_API_URL',
    defaultValue: 'http://127.0.0.1:5093',
  );

  bool _loading = true;
  bool _saving = false;
  String? _error;
  final Map<String, TextEditingController> _controllers = {};
  bool _useImage = false;
  File? _selectedImageFile;
  Uint8List? _previewBytes;
  String? _selectedImageName;
  String _headerImageValue = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final header = await DocumentPrintSupport.loadHeaderSettings(_baseUrl);

      for (final controller in _controllers.values) {
        controller.dispose();
      }
      _controllers.clear();

      final controllerMap = {
        'MeasurementCardHeaderImage': TextEditingController(
          text: header.imageValue,
        ),
        'MeasurementCardHeaderName': TextEditingController(
          text: header.name,
        ),
        'MeasurementCardLocation': TextEditingController(
          text: header.location,
        ),
        'MeasurementCardPhone1': TextEditingController(
          text: header.phone1,
        ),
        'MeasurementCardPhone2': TextEditingController(
          text: header.phone2,
        ),
        DocumentPrintHeader.receiptTermsSettingKey: TextEditingController(
          text: header.receiptTerms,
        ),
        DocumentPrintHeader.invoiceTermsSettingKey: TextEditingController(
          text: header.invoiceTerms,
        ),
      };

      for (final entry in controllerMap.entries) {
        _controllers[entry.key] = entry.value;
      }

      _useImage = header.useImage;
      _headerImageValue = header.imageValue;
      _selectedImageFile = null;
      _selectedImageName = null;
      _previewBytes = header.useImage
          ? await DocumentPrintSupport.loadCachedHeaderImageBytes(
              header.imageValue,
            )
          : null;
      if (!mounted) return;
      setState(() => _loading = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _pickHeaderImage() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2000,
        imageQuality: 90,
      );
      if (picked == null) return;

      final file = File(picked.path);
      if (!await file.exists()) {
        throw Exception('الملف المختار غير موجود.');
      }

      final extension = picked.name.toLowerCase().split('.').last;
      if (!const {'png', 'jpg', 'jpeg'}.contains(extension)) {
        throw Exception('اختر صورة PNG أو JPG/JPEG فقط.');
      }

      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _selectedImageFile = file;
        _selectedImageName = picked.name;
        _previewBytes = bytes;
        _useImage = true;
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  void _removeHeaderImage() {
    setState(() {
      _selectedImageFile = null;
      _selectedImageName = null;
      _previewBytes = null;
      _headerImageValue = '';
      _useImage = false;
    });
  }

  Future<void> _save() async {
    final payload = <String, String>{};

    setState(() => _saving = true);

    try {
      if (_selectedImageFile != null) {
        final request = http.MultipartRequest(
          'POST',
          Uri.parse('$_baseUrl/settings/header-image-upload'),
        );
        request.files.add(
          await http.MultipartFile.fromPath(
            'file',
            _selectedImageFile!.path,
            filename: _selectedImageName,
          ),
        );

        final streamed = await request.send();
        final response = await http.Response.fromStream(streamed);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw Exception('تعذر رفع صورة الرأس: ${response.body.trim()}');
        }

        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) {
          throw Exception('استجابة رفع صورة الرأس غير صالحة.');
        }
        final uploadedUrl = (decoded['url'] ??
                decoded['relativeUrl'] ??
                decoded['documentAssetUrl'])
            ?.toString()
            .trim();
        if (uploadedUrl == null || uploadedUrl.isEmpty) {
          throw Exception('لم يتم إرجاع مرجع صورة الرأس بعد الرفع.');
        }
        _headerImageValue = uploadedUrl;
      }

      payload['MeasurementCardHeaderUseImage'] = _useImage ? 'true' : 'false';
      payload['MeasurementCardHeaderImage'] = _headerImageValue;
      payload['MeasurementCardHeaderName'] =
          _controllers['MeasurementCardHeaderName']?.text.trim() ?? '';
      payload['MeasurementCardLocation'] =
          _controllers['MeasurementCardLocation']?.text.trim() ?? '';
      payload['MeasurementCardPhone1'] =
          _controllers['MeasurementCardPhone1']?.text.trim() ?? '';
      payload['MeasurementCardPhone2'] =
          _controllers['MeasurementCardPhone2']?.text.trim() ?? '';
      payload[DocumentPrintHeader.receiptTermsSettingKey] =
          _controllers[DocumentPrintHeader.receiptTermsSettingKey]?.text.trim() ??
              '';
      payload[DocumentPrintHeader.invoiceTermsSettingKey] =
          _controllers[DocumentPrintHeader.invoiceTermsSettingKey]?.text.trim() ??
              '';

      final response = await http.put(
        Uri.parse('$_baseUrl/settings/print-config'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('تعذر حفظ إعدادات الطباعة: ${response.statusCode}');
      }

      await DocumentPrintSupport.updateHeaderSettingsCache(_baseUrl, payload);
      _selectedImageFile = null;
      _selectedImageName = null;
      _previewBytes = _useImage
          ? await DocumentPrintSupport.loadCachedHeaderImageBytes(
              _headerImageValue,
            )
          : null;

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حفظ إعدادات الطباعة بنجاح.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر حفظ إعدادات الطباعة: $error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: UiPalette.screenBackground,
        appBar: AppBar(
          title: const Text('إعدادات الطباعة'),
          backgroundColor: UiPalette.surfaceCard,
          foregroundColor: UiPalette.adaptiveTextColor(UiPalette.surfaceCard),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? _ErrorState(message: _error!, onRetry: _load)
                : _PrintSettingsContent(
                    useImage: _useImage,
                    controllers: _controllers,
                    saving: _saving,
                    previewBytes: _previewBytes,
                    selectedImageName: _selectedImageName,
                    onUseImageChanged: (value) =>
                        setState(() => _useImage = value),
                    onPickImage: _pickHeaderImage,
                    onRemoveImage: _removeHeaderImage,
                    onSave: _save,
                  ),
      ),
    );
  }
}

class _PrintSettingsContent extends StatelessWidget {
  const _PrintSettingsContent({
    required this.useImage,
    required this.controllers,
    required this.saving,
    required this.previewBytes,
    required this.selectedImageName,
    required this.onUseImageChanged,
    required this.onPickImage,
    required this.onRemoveImage,
    required this.onSave,
  });

  final bool useImage;
  final Map<String, TextEditingController> controllers;
  final bool saving;
  final Uint8List? previewBytes;
  final String? selectedImageName;
  final ValueChanged<bool> onUseImageChanged;
  final VoidCallback onPickImage;
  final VoidCallback onRemoveImage;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Card(
          color: UiPalette.surfaceCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: UiPalette.borderSoft),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'رأس المستندات المطبوعة',
                  style: UiPalette.adaptiveTextStyle(
                    context,
                    backgroundColor: UiPalette.surfaceCard,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 18),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: useImage,
                  onChanged: onUseImageChanged,
                  title: const Text('استخدام صورة رأس المستند'),
                  subtitle: const Text(
                      'عند التفعيل تظهر الصورة في المستندات، وإلا يستخدم النظام الرأس النصي.'),
                ),
                const SizedBox(height: 12),
                Container(
                  height: 180,
                  decoration: BoxDecoration(
                    color: UiPalette.screenBackground,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: UiPalette.borderSoft),
                  ),
                  alignment: Alignment.center,
                  child: previewBytes == null
                      ? const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.image_outlined, size: 42),
                            SizedBox(height: 8),
                            Text('لا توجد صورة لرأس المستند'),
                          ],
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: Image.memory(
                            previewBytes!,
                            height: 178,
                            fit: BoxFit.contain,
                          ),
                        ),
                ),
                if (selectedImageName != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    selectedImageName!,
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: onPickImage,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(previewBytes == null
                          ? 'اختيار صورة'
                          : 'تغيير الصورة'),
                    ),
                    if (previewBytes != null)
                      TextButton.icon(
                        onPressed: onRemoveImage,
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('إزالة الصورة'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: controllers['MeasurementCardHeaderName'],
                  decoration: const InputDecoration(
                    labelText: 'اسم الشركة / المؤسسة',
                    prefixIcon: Icon(Icons.business_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: controllers['MeasurementCardLocation'],
                  decoration: const InputDecoration(
                    labelText: 'الموقع',
                    prefixIcon: Icon(Icons.location_on_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: controllers['MeasurementCardPhone1'],
                  decoration: const InputDecoration(
                    labelText: 'الهاتف الأول',
                    prefixIcon: Icon(Icons.phone_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: controllers['MeasurementCardPhone2'],
                  decoration: const InputDecoration(
                    labelText: 'الهاتف الثاني',
                    prefixIcon: Icon(Icons.phone_android_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'شروط مستندات الطباعة',
                  style: UiPalette.adaptiveTextStyle(
                    context,
                    backgroundColor: UiPalette.surfaceCard,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller:
                      controllers[DocumentPrintHeader.receiptTermsSettingKey],
                  minLines: 5,
                  maxLines: 10,
                  textAlign: TextAlign.right,
                  textDirection: TextDirection.rtl,
                  decoration: const InputDecoration(
                    labelText: ' إيصال طلب التفصيل',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller:
                      controllers[DocumentPrintHeader.invoiceTermsSettingKey],
                  minLines: 5,
                  maxLines: 10,
                  textAlign: TextAlign.right,
                  textDirection: TextDirection.rtl,
                  decoration: const InputDecoration(
                    labelText: 'شروط الفاتورة',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: saving ? null : onSave,
                  icon: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(saving ? 'جارٍ الحفظ...' : 'حفظ إعدادات الطباعة'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Card(
          color: UiPalette.softBlue,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'تتعلق هذه الإعدادات برأس بطاقة المقاسات التي تظهر عند الطباعة فقط، ولا تُنشئ أي جدول أو عمود جديد في قاعدة البيانات.',
              style: UiPalette.adaptiveTextStyle(
                context,
                backgroundColor: UiPalette.softBlue,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 42),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: UiPalette.adaptiveTextStyle(
                context,
                backgroundColor: UiPalette.screenBackground,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_outlined),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}
