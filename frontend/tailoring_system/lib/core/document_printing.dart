import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'environment_config.dart';

class DocumentPrintHeader {
  const DocumentPrintHeader({
    required this.useImage,
    required this.imageValue,
    required this.name,
    required this.location,
    required this.phone1,
    required this.phone2,
    this.receiptTerms = '',
    this.invoiceTerms = '',
  });

  static const receiptTermsSettingKey = 'TailoringReceiptTerms';
  static const invoiceTermsSettingKey = 'TailoringFinalInvoiceTerms';

  factory DocumentPrintHeader.fromSettings(Map<String, String> entries) =>
      DocumentPrintHeader(
        useImage: _toBool(entries['MeasurementCardHeaderUseImage']),
        imageValue: entries['MeasurementCardHeaderImage'] ?? '',
        name: entries['MeasurementCardHeaderName']?.trim().isNotEmpty == true
            ? entries['MeasurementCardHeaderName']!.trim()
            : 'LUMAR',
        location: entries['MeasurementCardLocation']?.trim() ?? '',
        phone1: entries['MeasurementCardPhone1']?.trim() ?? '',
        phone2: entries['MeasurementCardPhone2']?.trim() ?? '',
        receiptTerms: entries[receiptTermsSettingKey]?.trim() ?? '',
        invoiceTerms: entries[invoiceTermsSettingKey]?.trim() ?? '',
      );

  final bool useImage;
  final String imageValue;
  final String name;
  final String location;
  final String phone1;
  final String phone2;
  final String receiptTerms;
  final String invoiceTerms;
}

class MeasurementCardLayoutConfig {
  const MeasurementCardLayoutConfig({
    this.pageWidthInches = 3,
    this.pageHeightInches = 6,
    this.pageMarginMm = 4,
    this.headerImageHeight = 38,
    this.headerTitleSize = 13,
    this.headerMetaSize = 8,
    this.customerTextSize = 12,
    this.metaTextSize = 11,
    this.requestTextSize = 11.2,
    this.sectionTitleSize = 7,
    this.sectionPadding = 6,
    this.sectionSpacing = 4,
    this.outerBorderWidth = 1.3,
    this.innerBorderWidth = 0.8,
    this.dividerHeight = 0.7,
    this.qrSize = 60,
    this.barcodeWidth = 140,
    this.barcodeHeight = 30,
    this.measurementLabelSize = 6.5,
    this.measurementValueSize = 11.5,
    this.measurementCellPaddingY = 1,
    this.measurementCellPaddingX = 2,
    this.measurementTableBorderWidth = 0.3,
  });

  final double pageWidthInches;
  final double pageHeightInches;
  final double pageMarginMm;
  final double headerImageHeight;
  final double headerTitleSize;
  final double headerMetaSize;
  final double customerTextSize;
  final double metaTextSize;
  final double requestTextSize;
  final double sectionTitleSize;
  final double sectionPadding;
  final double sectionSpacing;
  final double outerBorderWidth;
  final double innerBorderWidth;
  final double dividerHeight;
  final double qrSize;
  final double barcodeWidth;
  final double barcodeHeight;
  final double measurementLabelSize;
  final double measurementValueSize;
  final double measurementCellPaddingY;
  final double measurementCellPaddingX;
  final double measurementTableBorderWidth;

  MeasurementCardLayoutConfig scaledFontSizes(double scale) {
    final safeScale = scale.clamp(0.8, 1.2).toDouble();
    return MeasurementCardLayoutConfig(
      pageWidthInches: pageWidthInches,
      pageHeightInches: pageHeightInches,
      pageMarginMm: pageMarginMm,
      headerImageHeight: headerImageHeight,
      headerTitleSize: headerTitleSize * safeScale,
      headerMetaSize: headerMetaSize * safeScale,
      customerTextSize: customerTextSize * safeScale,
      metaTextSize: metaTextSize * safeScale,
      requestTextSize: requestTextSize * safeScale,
      sectionTitleSize: sectionTitleSize * safeScale,
      sectionPadding: sectionPadding,
      sectionSpacing: sectionSpacing,
      outerBorderWidth: outerBorderWidth,
      innerBorderWidth: innerBorderWidth,
      dividerHeight: dividerHeight,
      qrSize: qrSize,
      barcodeWidth: barcodeWidth,
      barcodeHeight: barcodeHeight,
      measurementLabelSize: measurementLabelSize * safeScale,
      measurementValueSize: measurementValueSize * safeScale,
      measurementCellPaddingY: measurementCellPaddingY,
      measurementCellPaddingX: measurementCellPaddingX,
      measurementTableBorderWidth: measurementTableBorderWidth,
    );
  }
}

enum MeasurementCardFontWeight { regular, medium, bold }

class MeasurementCardSettings {
  const MeasurementCardSettings({
    this.widthInches = 3,
    this.heightInches = 6,
    this.fontScale = 1,
    this.fontWeight = MeasurementCardFontWeight.regular,
  });

  static const defaults = MeasurementCardSettings();
  static const minWidthInches = 2.0;
  static const maxWidthInches = 6.0;
  static const minHeightInches = 4.0;
  static const maxHeightInches = 12.0;
  static const minFontScale = 0.8;
  static const maxFontScale = 1.2;

  final double widthInches;
  final double heightInches;
  final double fontScale;
  final MeasurementCardFontWeight fontWeight;

  bool get isValid => validationError == null;

  String? get validationError {
    if (!widthInches.isFinite ||
        widthInches < minWidthInches ||
        widthInches > maxWidthInches) {
      return 'عرض بطاقة القياسات يجب أن يكون من $minWidthInches إلى $maxWidthInches بوصة.';
    }
    if (!heightInches.isFinite ||
        heightInches < minHeightInches ||
        heightInches > maxHeightInches) {
      return 'طول بطاقة القياسات يجب أن يكون من $minHeightInches إلى $maxHeightInches بوصة.';
    }
    if (!fontScale.isFinite ||
        fontScale < minFontScale ||
        fontScale > maxFontScale) {
      return 'حجم الخط يجب أن يكون من 80٪ إلى 120٪.';
    }
    return null;
  }

  double fontSize(double baseSize) => baseSize * fontScale;

  bool shouldTextBeBold({
    required bool currentlyBold,
    bool mediumElevates = false,
    bool boldElevates = false,
  }) {
    if (fontWeight == MeasurementCardFontWeight.regular) {
      return currentlyBold;
    }
    if (fontWeight == MeasurementCardFontWeight.medium) {
      return currentlyBold || mediumElevates;
    }
    return currentlyBold || boldElevates;
  }

  Map<String, dynamic> toJson() => {
        'widthInches': widthInches,
        'heightInches': heightInches,
        'fontScale': fontScale,
        'fontWeight': fontWeight.name,
      };

  static MeasurementCardSettings? tryParseJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final width = (decoded['widthInches'] as num?)?.toDouble();
      final height = (decoded['heightInches'] as num?)?.toDouble();
      final scale = (decoded['fontScale'] as num?)?.toDouble();
      final weightName = decoded['fontWeight']?.toString();
      if (width == null ||
          height == null ||
          scale == null ||
          weightName == null) {
        return null;
      }
      final weight = MeasurementCardFontWeight.values
          .where((value) => value.name == weightName)
          .firstOrNull;
      if (weight == null) return null;
      final settings = MeasurementCardSettings(
        widthInches: width,
        heightInches: height,
        fontScale: scale,
        fontWeight: weight,
      );
      return settings.isValid ? settings : null;
    } catch (_) {
      return null;
    }
  }

  PdfPageFormat toPageFormat() => PdfPageFormat(
        widthInches * PdfPageFormat.inch,
        heightInches * PdfPageFormat.inch,
        marginAll:
            MeasurementCardLayoutConfig().pageMarginMm * PdfPageFormat.mm,
      );
}

class DocumentPrintSupport {
  static const MeasurementCardLayoutConfig layout =
      MeasurementCardLayoutConfig();

  static double a5WidthMm = 148;
  static double a5HeightMm = 250;
  static double a5MarginMm = 8;

  static const _measurementCardSettingsStorageName =
      'measurement_card_layout_settings';
  static const FlutterSecureStorage _measurementCardSettingsStorage =
      FlutterSecureStorage();
  static MeasurementCardSettings _measurementCardSettings =
      MeasurementCardSettings.defaults;

  static String get measurementCardSettingsStorageKey =>
      EnvironmentConfig.storageKey(_measurementCardSettingsStorageName);

  static MeasurementCardSettings get measurementCardSettings =>
      _measurementCardSettings;

  static double get measurementCardWidthInches =>
      _measurementCardSettings.widthInches;

  static double get measurementCardHeightInches =>
      _measurementCardSettings.heightInches;

  static double get measurementCardMarginMm => layout.pageMarginMm;

  static Future<MeasurementCardSettings> loadMeasurementCardSettings() async {
    try {
      final raw = await _measurementCardSettingsStorage.read(
        key: measurementCardSettingsStorageKey,
      );
      if (raw != null) {
        final saved = MeasurementCardSettings.tryParseJson(raw);
        if (saved != null) _measurementCardSettings = saved;
      }
    } catch (_) {
      // Invalid or unavailable local storage leaves the last valid settings in memory.
    }
    return _measurementCardSettings;
  }

  static Future<MeasurementCardSettings> saveMeasurementCardSettings(
    MeasurementCardSettings settings,
  ) async {
    final validationError = settings.validationError;
    if (validationError != null) throw ArgumentError(validationError);

    final payload = jsonEncode(settings.toJson());
    await _measurementCardSettingsStorage.write(
      key: measurementCardSettingsStorageKey,
      value: payload,
    );
    final verified = await _measurementCardSettingsStorage.read(
      key: measurementCardSettingsStorageKey,
    );
    if (verified != payload) {
      throw Exception('تعذر التحقق من حفظ إعدادات بطاقة القياسات.');
    }
    final parsed = MeasurementCardSettings.tryParseJson(verified!);
    if (parsed == null) {
      throw Exception('بيانات إعدادات بطاقة القياسات المحفوظة غير صالحة.');
    }
    _measurementCardSettings = parsed;
    return parsed;
  }

  @visibleForTesting
  static void resetMeasurementCardSettingsForTest() {
    _measurementCardSettings = MeasurementCardSettings.defaults;
  }

  static PdfPageFormat get a5Portrait => PdfPageFormat(
        a5WidthMm * PdfPageFormat.mm,
        a5HeightMm * PdfPageFormat.mm,
        marginAll: a5MarginMm * PdfPageFormat.mm,
      );

  static PdfPageFormat get measurementCardPortrait => PdfPageFormat(
        measurementCardWidthInches * PdfPageFormat.inch,
        measurementCardHeightInches * PdfPageFormat.inch,
        marginAll: measurementCardMarginMm * PdfPageFormat.mm,
      );

  static const PdfPageFormat tailoringDocumentPortrait = PdfPageFormat(
    148 * PdfPageFormat.mm,
    210 * PdfPageFormat.mm,
    marginAll: 8 * PdfPageFormat.mm,
  );

  static double printableWidthFor(PdfPageFormat pageFormat) =>
      pageFormat.availableWidth;

  static double headerImageWidthFor(PdfPageFormat pageFormat) {
    return printableWidthFor(pageFormat);
  }

  static double measurementCustomerNameSize(
    String name, {
    double fontScale = 1,
  }) {
    final length = name.trim().length;
    final baseSize = length <= 20
        ? 12.0
        : length <= 32
            ? 10.0
            : length <= 48
                ? 8.5
                : 7.5;
    return baseSize * fontScale;
  }

  static String firstAvailableString(Iterable<dynamic> values) {
    for (final value in values) {
      final text = value?.toString().trim();
      if (text != null && text.isNotEmpty) {
        return text;
      }
    }
    return '';
  }

  static String buildPrintPdfFileName(
    Iterable<Object?> parts, {
    String fallbackTitle = 'مستند',
  }) {
    final unavailableParts = const {
      '-',
      'غير محدد',
      'غير معروف',
      'غير متاح',
    };
    final values = parts
        .map((value) => value?.toString().trim() ?? '')
        .where((value) => value.isNotEmpty && !unavailableParts.contains(value))
        .toList();

    var baseName = values.isEmpty ? fallbackTitle.trim() : values.join(' - ');
    baseName = baseName
        .replaceAll(RegExp(r'[<>:"/\\|?*\u0000-\u001F]'), '')
        .replaceAll(RegExp(r'[. ]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (baseName.isEmpty) {
      baseName = fallbackTitle.trim();
    }
    if (baseName.isEmpty) {
      baseName = 'مستند';
    }

    baseName = baseName.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    if (baseName.length > 240) {
      baseName = baseName.substring(0, 240).trimRight();
    }

    return '$baseName.pdf';
  }

  static List<List<MapEntry<String, dynamic>>> buildMeasurementGridRows(
    Map<String, dynamic> measurements,
  ) {
    final entries = measurements.entries
        .where((entry) =>
            entry.value != null && entry.value.toString().trim().isNotEmpty)
        .toList();

    final rows = <List<MapEntry<String, dynamic>>>[];
    for (var index = 0; index < entries.length; index += 6) {
      final end = index + 6;
      rows.add(
          entries.sublist(index, end > entries.length ? entries.length : end));
    }
    return rows;
  }

  static pw.Font? _arabicFontCache;
  static Future<pw.Font>? _arabicFontFuture;
  static final Map<String, DocumentPrintHeader> _headerSettingsCache = {};
  static final Map<String, Future<DocumentPrintHeader>> _headerSettingsFutures =
      {};
  static final Map<String, Future<Uint8List?>> _headerImageFutures = {};

  static Future<pw.Font> loadArabicFont() {
    final cached = _arabicFontCache;
    if (cached != null) return Future.value(cached);

    final existing = _arabicFontFuture;
    if (existing != null) return existing;

    final stopwatch = Stopwatch()..start();
    final future = rootBundle.load('assets/fonts/Tahoma.ttf').then((fontData) {
      final font = pw.Font.ttf(fontData);
      _arabicFontCache = font;
      if (kDebugMode) {
        debugPrint(
          '[PrintTiming] FONT_RESOLVE_MS=${stopwatch.elapsedMilliseconds}',
        );
      }
      return font;
    }).whenComplete(() => _arabicFontFuture = null);
    _arabicFontFuture = future;
    return future;
  }

  static Future<DocumentPrintHeader> loadHeaderSettings(String baseUrl) {
    final cached = _headerSettingsCache[baseUrl];
    if (cached != null) return Future.value(cached);

    final existing = _headerSettingsFutures[baseUrl];
    if (existing != null) return existing;

    final stopwatch = Stopwatch()..start();
    final future = _loadHeaderSettingsBestEffort(baseUrl).then((header) {
      _headerSettingsCache[baseUrl] = header;
      if (kDebugMode) {
        debugPrint(
          '[PrintTiming] PRINT_SETTINGS_RESOLVE_MS=${stopwatch.elapsedMilliseconds}',
        );
        debugPrint(
          '[PrintTiming] TERMS_RESOLVE_MS=${stopwatch.elapsedMilliseconds}',
        );
      }
      return header;
    });
    _headerSettingsFutures[baseUrl] = future;
    return future;
  }

  static Future<DocumentPrintHeader> _loadHeaderSettingsBestEffort(
    String baseUrl,
  ) async {
    final diskHeader = await _readCachedHeaderSettings();
    if (diskHeader != null) {
      unawaited(_refreshHeaderSettings(baseUrl));
      return diskHeader;
    }

    return _refreshHeaderSettings(baseUrl);
  }

  static Future<DocumentPrintHeader> _refreshHeaderSettings(
    String baseUrl,
  ) async {
    const keys = [
      'MeasurementCardHeaderImage',
      'MeasurementCardHeaderUseImage',
      'MeasurementCardHeaderName',
      'MeasurementCardLocation',
      'MeasurementCardPhone1',
      'MeasurementCardPhone2',
      DocumentPrintHeader.receiptTermsSettingKey,
      DocumentPrintHeader.invoiceTermsSettingKey,
    ];
    final entries = <String, String>{};
    await Future.wait(keys.map((key) async {
      try {
        final response = await http.get(
          Uri.parse('$baseUrl/settings/by-key/${Uri.encodeComponent(key)}'),
        );
        if (response.statusCode < 200 || response.statusCode >= 300) return;
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          entries[key] = (decoded['settingValue'] ?? '').toString();
        }
      } catch (_) {
        // Printing remains available with the text fallback when settings are unavailable.
      }
    }));

    final header = DocumentPrintHeader.fromSettings(entries);
    _headerSettingsCache[baseUrl] = header;
    await _writeCachedHeaderSettings(entries);
    return header;
  }

  static Future<DocumentPrintHeader?> _readCachedHeaderSettings() async {
    try {
      final directory = await getApplicationSupportDirectory();
      final file = File(
        '${directory.path}${Platform.pathSeparator}${EnvironmentConfig.localCacheFileName('print_header_settings.json')}',
      );
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final entries = decoded.map(
        (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
      );
      return DocumentPrintHeader.fromSettings(entries);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeCachedHeaderSettings(
    Map<String, String> entries,
  ) async {
    try {
      final directory = await getApplicationSupportDirectory();
      final file = File(
        '${directory.path}${Platform.pathSeparator}${EnvironmentConfig.localCacheFileName('print_header_settings.json')}',
      );
      await file.writeAsString(jsonEncode(entries), flush: true);
    } catch (_) {
      // Persistent caching is optional; in-memory printing remains available.
    }
  }

  static Future<void> warmPrintResources(String baseUrl) async {
    await Future.wait([
      loadArabicFont(),
      loadHeaderSettings(baseUrl),
      loadMeasurementCardSettings(),
    ]);
  }

  static Future<void> updateHeaderSettingsCache(
    String baseUrl,
    Map<String, String> entries,
  ) async {
    final header = DocumentPrintHeader.fromSettings(entries);
    _headerSettingsCache[baseUrl] = header;
    _headerSettingsFutures.remove(baseUrl);
    _headerImageFutures.clear();
    await _deleteCachedHeaderImage();
    await _writeCachedHeaderSettings(entries);

    if (header.useImage && header.imageValue.isNotEmpty) {
      final bytes = await _readImageBytes(header.imageValue);
      if (bytes != null && bytes.isNotEmpty) {
        await _writeCachedHeaderImage(header.imageValue, bytes);
      }
    }
  }

  static Future<Uint8List?> loadCachedHeaderImageBytes(
    String imageValue,
  ) async {
    final cached = await _readCachedHeaderImage(imageValue);
    if (cached != null) return cached;
    return _readImageBytes(imageValue);
  }

  static Future<void> invalidateHeaderSettingsCache(String baseUrl) async {
    _headerSettingsCache.remove(baseUrl);
    _headerSettingsFutures.remove(baseUrl);
    _headerImageFutures.clear();
    await _deleteCachedHeaderImage();
    try {
      final directory = await getApplicationSupportDirectory();
      final file = File(
        '${directory.path}${Platform.pathSeparator}${EnvironmentConfig.localCacheFileName('print_header_settings.json')}',
      );
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Cache invalidation should not block printing settings changes.
    }
  }

  static Future<pw.Widget> buildHeader(
    DocumentPrintHeader header,
    pw.Font font, {
    required PdfPageFormat pageFormat,
    MeasurementCardSettings? measurementCardSettings,
  }) async {
    if (header.useImage) {
      final bytes = await _readImageBytes(header.imageValue);
      if (bytes != null && bytes.isNotEmpty) {
        final maxWidth = headerImageWidthFor(pageFormat);
        return pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Container(
            width: maxWidth,
            alignment: pw.Alignment.center,
            child: pw.Image(
              pw.MemoryImage(bytes),
              width: maxWidth,
              fit: pw.BoxFit.contain,
            ),
          ),
        );
      }
    }

    final phones = [header.phone1, header.phone2]
        .where((phone) => phone.trim().isNotEmpty)
        .join(' • ');
    return pw.Directionality(
      textDirection: pw.TextDirection.rtl,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Text(
            header.name,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              font: font,
              fontSize:
                  (measurementCardSettings?.fontSize(13) ?? 13).toDouble(),
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          if (header.location.isNotEmpty)
            pw.Text(
              header.location,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                font: font,
                fontSize:
                    (measurementCardSettings?.fontSize(8) ?? 8).toDouble(),
                fontWeight: (measurementCardSettings?.shouldTextBeBold(
                          currentlyBold: false,
                          mediumElevates: true,
                          boldElevates: true,
                        ) ??
                        false)
                    ? pw.FontWeight.bold
                    : pw.FontWeight.normal,
              ),
            ),
          if (phones.isNotEmpty)
            pw.Text(
              phones,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                font: font,
                fontSize:
                    (measurementCardSettings?.fontSize(8) ?? 8).toDouble(),
                fontWeight: (measurementCardSettings?.shouldTextBeBold(
                          currentlyBold: false,
                          mediumElevates: true,
                          boldElevates: true,
                        ) ??
                        false)
                    ? pw.FontWeight.bold
                    : pw.FontWeight.normal,
              ),
            ),
        ],
      ),
    );
  }

  static String paymentTypeLabel(Object? value) {
    final normalized = value?.toString().trim().toLowerCase() ?? '';
    return switch (normalized) {
      'cash' || 'نقداً' || 'نقدا' => 'نقداً',
      'credit' || 'onaccount' || 'آجل' => 'آجل',
      'donation' || 'تبرعاً' || 'تبرعا' => 'تبرعاً',
      _ when normalized.isNotEmpty => value.toString(),
      _ => 'غير محدد',
    };
  }

  static Future<Uint8List?> _readImageBytes(String imageValue) {
    final safe = imageValue.trim();
    if (safe.isEmpty) return Future.value(null);

    final existing = _headerImageFutures[safe];
    if (existing != null) return existing;

    final stopwatch = Stopwatch()..start();
    final future = _resolveHeaderImageBytes(safe).then((bytes) {
      if (kDebugMode) {
        debugPrint(
          '[PrintTiming] HEADER_IMAGE_RESOLVE_MS=${stopwatch.elapsedMilliseconds} bytes=${bytes?.length ?? 0}',
        );
      }
      return bytes;
    });
    _headerImageFutures[safe] = future;
    return future;
  }

  static Future<Uint8List?> _resolveHeaderImageBytes(String safe) async {
    try {
      if (safe.startsWith('data:image')) {
        return base64Decode(safe.split(',').last);
      }
      if (safe.startsWith('assets/')) {
        final data = await rootBundle.load(safe);
        return data.buffer.asUint8List();
      }
      if (safe.startsWith('/') || safe.startsWith('document-assets/')) {
        final cached = await _readCachedHeaderImage(safe);
        if (cached != null) return cached;

        final baseUrl = EnvironmentConfig.apiBaseUrl;
        final normalized = safe.startsWith('/') ? safe : '/$safe';
        final response = await http.get(Uri.parse('$baseUrl$normalized'));
        if (response.statusCode >= 200 && response.statusCode < 300) {
          await _writeCachedHeaderImage(safe, response.bodyBytes);
          return response.bodyBytes;
        }
        return null;
      }
      if (safe.startsWith('http')) {
        final cached = await _readCachedHeaderImage(safe);
        if (cached != null) return cached;

        final response = await http.get(Uri.parse(safe));
        if (response.statusCode >= 200 && response.statusCode < 300) {
          await _writeCachedHeaderImage(safe, response.bodyBytes);
          return response.bodyBytes;
        }
        return null;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static Future<Uint8List?> _readCachedHeaderImage(String imageValue) async {
    try {
      final directory = await getApplicationSupportDirectory();
      final keyFile = File(
        '${directory.path}${Platform.pathSeparator}${EnvironmentConfig.localCacheFileName('print_header_image.key')}',
      );
      if (!await keyFile.exists()) return null;
      if ((await keyFile.readAsString()).trim() != imageValue) return null;

      final imageFile = File(
        '${directory.path}${Platform.pathSeparator}${EnvironmentConfig.localCacheFileName('print_header_image.bin')}',
      );
      if (!await imageFile.exists()) return null;
      return await imageFile.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  static Future<void> _deleteCachedHeaderImage() async {
    try {
      final directory = await getApplicationSupportDirectory();
      for (final name in [
        EnvironmentConfig.localCacheFileName('print_header_image.bin'),
        EnvironmentConfig.localCacheFileName('print_header_image.key'),
      ]) {
        final file = File('${directory.path}${Platform.pathSeparator}$name');
        if (await file.exists()) await file.delete();
      }
    } catch (_) {
      // Cache invalidation is best-effort.
    }
  }

  static Future<void> _writeCachedHeaderImage(
    String imageValue,
    Uint8List bytes,
  ) async {
    try {
      final directory = await getApplicationSupportDirectory();
      await File(
        '${directory.path}${Platform.pathSeparator}${EnvironmentConfig.localCacheFileName('print_header_image.bin')}',
      ).writeAsBytes(bytes, flush: true);
      await File(
        '${directory.path}${Platform.pathSeparator}${EnvironmentConfig.localCacheFileName('print_header_image.key')}',
      ).writeAsString(imageValue, flush: true);
    } catch (_) {
      // Persistent image caching is optional.
    }
  }
}

bool _toBool(String? value) {
  final normalized = (value ?? '').trim().toLowerCase();
  return normalized == 'true' || normalized == '1' || normalized == 'yes';
}
