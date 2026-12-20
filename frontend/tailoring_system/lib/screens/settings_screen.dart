import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../core/app_navigation.dart';
import '../core/customer_phone_privacy.dart';
import '../core/environment_config.dart';
import '../core/ui_palette.dart';
import '../services/auth_state.dart';
import '../services/theme_state.dart';
import '../services/ui_scale_state.dart';
import '../widgets/structure_placeholder.dart';
import 'settings/code_prefix_settings_screen.dart';
import 'settings/consumption_rules_settings_screen.dart';
import 'settings/currency_settings_screen.dart';
import 'settings/general_cash_account_settings_screen.dart';
import 'settings/points_settings_screen.dart';
import 'settings/message_settings_screen.dart';
import 'settings/print_settings_screen.dart';
import 'settings/production_routes_screen.dart';
import 'settings/piece_cost_management_screen.dart';
import 'settings/scanner_management_screen.dart';
import 'settings/test_data_reset_screen.dart';
import 'settings/whatsapp_provider_management_screen.dart';
import 'settings/protected_areas_settings_screen.dart';

const Color _settingsAccent = UiPalette.primaryBorder;

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    required this.auth,
    required this.themeState,
    required this.uiScale,
    super.key,
  });

  final AuthState auth;
  final ThemeState themeState;
  final UiScaleState uiScale;

  @override
  Widget build(BuildContext context) => SettingsHomeScreen(
        auth: auth,
        themeState: themeState,
        uiScale: uiScale,
      );
}

class SettingsHomeScreen extends StatefulWidget {
  const SettingsHomeScreen({
    required this.auth,
    required this.themeState,
    required this.uiScale,
    super.key,
  });

  final AuthState auth;
  final ThemeState themeState;
  final UiScaleState uiScale;

  @override
  State<SettingsHomeScreen> createState() => _SettingsHomeScreenState();
}

class _SettingsHomeScreenState extends State<SettingsHomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchTimer;
  Future<List<_SettingsSearchSuggestion>>? _suggestionsFuture;
  String _searchText = '';
  int _searchVersion = 0;

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<_SettingsSection> get _sections => [
        _SettingsSection(
          title: 'حماية المناطق الحساسة',
          description: 'كلمة حماية المناطق\nمدة الفتح والإغلاق',
          keywords: const [
            'حماية المناطق الحساسة',
            'المناطق المحمية',
            'المفتاح المركزي',
            'مدة فتح المناطق'
          ],
          icon: Icons.key_outlined,
          builder: (_) => ProtectedAreasSettingsScreen(auth: widget.auth),
        ),
        _SettingsSection(
          title: 'الحساب والمستخدم',
          description: 'اسم المستخدم\nكلمة المرور\nالبيانات الشخصية',
          keywords: const [
            'الاسم الكامل',
            'الدور',
            'حالة الحساب',
            'آخر تسجيل دخول'
          ],
          icon: Icons.person_outline_rounded,
          builder: (_) => AccountSettingsScreen(
            auth: widget.auth,
          ),
        ),
        _SettingsSection(
          title: 'إعدادات المظهر',
          description: 'الوضع الداكن\nالوضع الفاتح\nحجم المحتوى',
          keywords: const [
            'المظهر',
            'اتباع إعدادات النظام',
            'حجم المحتوى',
            'إعادة الافتراضي'
          ],
          icon: Icons.palette_outlined,
          builder: (_) => AppearanceSettingsScreen(
            themeState: widget.themeState,
            uiScale: widget.uiScale,
          ),
        ),
        _SettingsSection(
          title: 'إدارة الأكواد',
          description: 'الأكواد التسلسلية\nالبادئات\nالتوليد التلقائي',
          keywords: const [
            'القيمة الحالية',
            'رمز العميل',
            'رقم الطلب',
            'كود التتبع'
          ],
          icon: Icons.code_outlined,
          builder: (_) => const CodePrefixSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات المبيعات',
          description:
              'كل ما يخص المبيعات\nحتى إذا كانت الشاشة مؤقتاً Placeholder',
          keywords: const ['المبيعات', 'الطلبات', 'العملاء', 'الأسعار'],
          icon: Icons.shopping_cart_outlined,
          builder: (_) => const SalesSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات المخزون',
          description: 'إعدادات إدارة المخزون',
          keywords: const ['المخزون', 'الأصناف', 'الكميات', 'المستودع'],
          icon: Icons.inventory_2_outlined,
          builder: (_) => const InventorySettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات الإنتاج',
          description: 'إعدادات الإنتاج',
          keywords: const [
            'مسارات الإنتاج',
            'نوع القطعة',
            'المراحل',
            'حفظ التغييرات'
          ],
          icon: Icons.factory_outlined,
          builder: (_) => const ProductionSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات القياسات',
          description: 'ملفات القياسات',
          keywords: const [
            'أنواع القطع',
            'حقول القياسات',
            'إضافة قطعة',
            'عدد الحقول',
            'حذف القطعة'
          ],
          icon: Icons.straighten_rounded,
          builder: (_) => const MeasurementsSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات أنواع القطع',
          description: 'أنواع القطع',
          keywords: const ['إضافة نوع', 'تعديل النوع', 'القطعة'],
          icon: Icons.cut_outlined,
          builder: (_) => const PieceTypesSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات قواعد الاستهلاك',
          description: 'قواعد استهلاك القماش',
          keywords: const [
            'عرض القماش',
            'القياس الأول',
            'القياس الثاني',
            'المعامل',
            'القياس الشرطي',
            'من',
            'إلى',
            'الزيادة الثابتة',
            'وحدة النتيجة',
            'حالة القاعدة',
            'تعطيل'
          ],
          icon: Icons.texture_outlined,
          builder: (_) => const ConsumptionRulesSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إدارة تكاليف القطع',
          description: 'التكاليف التشغيلية والثابتة',
          keywords: const ['نوع القطعة', 'التكلفة', 'أجور', 'حفظ التكاليف'],
          icon: Icons.request_quote_outlined,
          builder: (_) => const PieceCostManagementScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات العملة',
          description: 'العملة الأساسية\nمعاينة العرض والحفظ',
          keywords: const ['عملة العرض', 'رمز العملة', 'حفظ إعدادات العملة'],
          icon: Icons.payments_outlined,
          builder: (_) => const CurrencySettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات التسعير',
          description: 'قواعد التسعير',
          keywords: const ['قواعد التسعير', 'السعر', 'التكلفة'],
          icon: Icons.price_change_outlined,
          builder: (_) => const PricingSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات الأقمشة',
          description: 'تصنيفات الأقمشة',
          keywords: const ['تصنيف القماش', 'نوع القماش', 'الأقمشة'],
          icon: Icons.checkroom_outlined,
          builder: (_) => const FabricSettingsScreen(),
        ),
        _SettingsSection(
          title: 'الصندوق النقدي العام الافتراضي',
          description: 'اختيار الحساب الرئيسي\nللاستخدام كصندوق عام افتراضي',
          keywords: const [
            'الصندوق النقدي',
            'الحساب العام',
            'الصندوق الافتراضي',
            'YER',
            'الإيرادات',
            'المصروفات'
          ],
          icon: Icons.account_balance_wallet_outlined,
          builder: (_) => const GeneralCashAccountSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات الرسائل',
          description: 'تفعيل النظام\nالتحية الأسبوعية\nالحملات الترويجية',
          keywords: const [
            'الرسائل',
            'الترويج',
            'التحية',
            'الجمعة',
            'الحملات',
            'الإحالات',
            'التنبيهات'
          ],
          icon: Icons.message_outlined,
          builder: (_) => const MessageSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات واتساب',
          description: 'مزود الإرسال\nالربط والاتصال\nإدارة الرقم',
          keywords: const [
            'واتساب',
            'whatsapp',
            'رقم الهاتف',
            'access token',
            'verify token',
            'app secret',
            'الرسائل',
            'التفعيل'
          ],
          icon: Icons.chat_outlined,
          builder: (_) => const WhatsAppProviderManagementScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات الطباعة',
          description: 'رأس البطاقة\nالهوية والهواتف\nمعاينة الطباعة',
          keywords: const [
            'شعار الشركة',
            'رابط أو مسار الشعار',
            'اسم الشركة',
            'الموقع',
            'الهاتف الأول',
            'الهاتف الثاني'
          ],
          icon: Icons.print_outlined,
          builder: (_) => const PrintSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات النقاط',
          description:
              'إعدادات البرنامج\nنقاط منتجاتنا\nنقاط الأصناف المستوردة',
          keywords: const [
            'برنامج الولاء',
            'النقاط لكل قطعة',
            'قيمة النقطة',
            'السماح بالاستبدال',
            'الحد الأدنى للاستبدال',
            'الحد الأعلى للاستبدال',
            'تجميد حسابات الولاء',
            'فترة السماح',
            'فترة الإنذار'
          ],
          icon: Icons.stars_outlined,
          builder: (_) => const PointsSettingsScreen(),
        ),
        _SettingsSection(
          title: 'إدارة أجهزة المسح',
          description: 'إضافة\nتعديل\nتفعيل وإيقاف الأجهزة',
          keywords: const [
            'إضافة ماسح',
            'رمز الماسح',
            'اسم الماسح',
            'الوصف',
            'نشط في النظام'
          ],
          icon: Icons.qr_code_scanner_outlined,
          builder: (_) => const ScannerManagementScreen(),
        ),
        _SettingsSection(
          title: 'تنظيف بيانات الاختبار',
          description:
              'إعادة بيانات الاختبار التشغيلية إلى الحالة النظيفة المعتمدة مع الحفاظ على إعدادات وتعريفات النظام.',
          keywords: const [
            'تنظيف بيانات الاختبار',
            'بيانات الاختبار',
            'أدوات التطوير'
          ],
          icon: Icons.cleaning_services_outlined,
          builder: (_) => const TestDataResetScreen(),
        ),
        _SettingsSection(
          title: 'إعدادات النظام',
          description: 'الإعدادات العامة\nالمتقدمة',
          keywords: const ['الإعدادات العامة', 'الإعدادات المتقدمة'],
          icon: Icons.settings_applications_outlined,
          builder: (_) => const SystemSettingsScreen(),
        ),
      ];

  void _onSearchChanged(String value) {
    final version = ++_searchVersion;
    _searchTimer?.cancel();
    final query = value.trim();
    setState(() {
      _searchText = query;
      _suggestionsFuture = null;
    });

    if (query.isEmpty) return;

    _searchTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || version != _searchVersion) return;
      setState(() {
        _suggestionsFuture = Future<List<_SettingsSearchSuggestion>>.value(
          _buildSearchSuggestions(query),
        );
      });
    });
  }

  List<_SettingsSearchSuggestion> _buildSearchSuggestions(String query) {
    final normalizedQuery = query.toLowerCase();
    final suggestions = <_SettingsSearchSuggestion>[];
    for (final section in _sections) {
      final terms = [section.title, section.description, ...section.keywords];
      final matchedTerm = terms.firstWhere(
        (term) => term.toLowerCase().contains(normalizedQuery),
        orElse: () => '',
      );
      if (matchedTerm.isNotEmpty) {
        suggestions.add(
          _SettingsSearchSuggestion(
            section: section,
            matchedTerm: matchedTerm,
          ),
        );
      }
      if (suggestions.length == 6) break;
    }
    return suggestions;
  }

  void _openSearchSuggestion(_SettingsSearchSuggestion suggestion) {
    _searchTimer?.cancel();
    ++_searchVersion;
    setState(() => _suggestionsFuture = null);
    AppNavigation.push(context, suggestion.section.builder);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLightMode = theme.brightness == Brightness.light;
    final sections = _sections;
    final visibleSections = _searchText.isEmpty
        ? sections
        : sections
            .where((section) => [
                  section.title,
                  section.description,
                  ...section.keywords,
                ].any((value) =>
                    value.toLowerCase().contains(_searchText.toLowerCase())))
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('الإعدادات'),
        centerTitle: false,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Theme(
              data: theme,
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                textDirection: TextDirection.rtl,
                onChanged: _onSearchChanged,
                decoration: InputDecoration(
                  labelText: 'ابحث عن قسم أو إعداد أو عداد',
                  labelStyle: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    color: theme.iconTheme.color?.withValues(alpha: 0.6),
                    size: 20,
                  ),
                  suffixIcon: _searchText.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'مسح البحث',
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                          icon: const Icon(Icons.clear),
                        ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: theme.colorScheme.outlineVariant,
                      width: 1.5,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: theme.colorScheme.outlineVariant,
                      width: 1.5,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: theme.colorScheme.primary,
                      width: 2,
                    ),
                  ),
                  filled: true,
                  fillColor: isLightMode
                      ? Colors.white.withValues(alpha: 0.9)
                      : theme.colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.3),
                  hintStyle: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant
                        .withValues(alpha: 0.6),
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ),
          if (_suggestionsFuture != null)
            _SettingsSearchSuggestions(
              future: _suggestionsFuture!,
              onSelected: _openSearchSuggestion,
            ),
          Expanded(
            child: visibleSections.isEmpty
                ? const Center(child: Text('لا يوجد قسم أو إعداد مطابق.'))
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 280,
                      mainAxisExtent: 220,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                    ),
                    itemCount: visibleSections.length,
                    itemBuilder: (context, index) => _SettingsSectionCard(
                      section: visibleSections[index],
                      theme: theme,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSectionCard extends StatefulWidget {
  const _SettingsSectionCard({required this.section, required this.theme});

  final _SettingsSection section;
  final ThemeData theme;

  @override
  State<_SettingsSectionCard> createState() => _SettingsSectionCardState();
}

class _SettingsSearchSuggestion {
  const _SettingsSearchSuggestion({
    required this.section,
    required this.matchedTerm,
  });

  final _SettingsSection section;
  final String matchedTerm;
}

class _SettingsSearchSuggestions extends StatelessWidget {
  const _SettingsSearchSuggestions({
    required this.future,
    required this.onSelected,
  });

  final Future<List<_SettingsSearchSuggestion>> future;
  final ValueChanged<_SettingsSearchSuggestion> onSelected;

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<_SettingsSearchSuggestion>>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: LinearProgressIndicator(),
            );
          }
          if (snapshot.hasError) {
            return const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text('تعذر تحميل اقتراحات الإعدادات.'),
            );
          }
          final results = snapshot.data ?? const <_SettingsSearchSuggestion>[];
          if (results.isEmpty) {
            return const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text('لا يوجد قسم أو إعداد مطابق.'),
            );
          }
          return Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            decoration: BoxDecoration(
              color: UiPalette.softBlue,
              border: Border.all(color: UiPalette.borderSoft),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Column(
              children: results
                  .map(
                    (suggestion) => ListTile(
                      dense: true,
                      leading: Icon(
                        suggestion.section.icon,
                        color: UiPalette.primaryBlue,
                      ),
                      title: Text(suggestion.section.title),
                      subtitle: Text(suggestion.matchedTerm),
                      onTap: () => onSelected(suggestion),
                    ),
                  )
                  .toList(),
            ),
          );
        },
      );
}

class _SettingsSectionCardState extends State<_SettingsSectionCard> {
  bool _isHovered = false;
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isLightMode = theme.brightness == Brightness.light;
    final cardSurface =
        isLightMode ? UiPalette.lightCard : UiPalette.darkSurface;
    final isInset = _isHovered || _isPressed;
    final border = _settingsAccent.withValues(alpha: 0.7);
    final recessEdge = (isLightMode ? Colors.white : const Color(0xFF52647D))
        .withValues(alpha: isLightMode ? 0.16 : 0.2);
    final recessHighlight =
        (isLightMode ? Colors.white : const Color(0xFF8EA4C2))
            .withValues(alpha: isLightMode ? 0.42 : 0.18);
    final recessShadow = const Color.fromARGB(255, 35, 34, 59).withValues(
      alpha: isLightMode ? (isInset ? 0.26 : 0.18) : (isInset ? 0.54 : 0.42),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: Column(
        children: [
          Expanded(
            child: RepaintBoundary(
              child: Container(
                decoration: BoxDecoration(
                  color: cardSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border, width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: const Color.fromARGB(255, 35, 34, 33).withValues(
                        alpha: isLightMode
                            ? (isInset ? 0.1 : 0.16)
                            : (isInset ? 0.38 : 0.3),
                      ),
                      blurRadius: isInset ? 9 : 12,
                      spreadRadius: -1,
                      offset: isInset ? const Offset(2, 3) : const Offset(0, 5),
                    ),
                    BoxShadow(
                      color: isLightMode
                          ? Colors.white.withValues(alpha: isInset ? 0.1 : 0.08)
                          : Colors.black
                              .withValues(alpha: isInset ? 0.2 : 0.15),
                      blurRadius: isInset ? 5 : 4,
                      spreadRadius: -1,
                      offset:
                          isInset ? const Offset(-1, -1) : const Offset(-1, -1),
                    ),
                    BoxShadow(
                      color:
                          (isLightMode ? Colors.white : const Color(0xFF52647D))
                              .withValues(alpha: isInset ? 0.1 : 0.2),
                      blurRadius: isInset ? 6 : 8,
                      offset:
                          isInset ? const Offset(-2, -2) : const Offset(-3, -3),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Container(
                    decoration: BoxDecoration(
                      color: cardSurface,
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: [
                        BoxShadow(
                          color:
                              const Color.fromARGB(255, 35, 34, 33).withValues(
                            alpha: isLightMode
                                ? (isInset ? 0.18 : 0.1)
                                : (isInset ? 0.42 : 0.2),
                          ),
                          blurRadius: isInset ? 7 : 5,
                          spreadRadius: -2,
                          offset:
                              isInset ? const Offset(2, 3) : const Offset(1, 1),
                        ),
                        BoxShadow(
                          color: (isLightMode
                                  ? Colors.white
                                  : const Color.fromARGB(255, 38, 40, 40))
                              .withValues(alpha: isInset ? 0.06 : 0.12),
                          blurRadius: isInset ? 7 : 5,
                          spreadRadius: -2,
                          offset: isInset
                              ? const Offset(-2, -2)
                              : const Offset(-1, -1),
                        ),
                      ],
                    ),
                    child: Material(
                      color: const Color.fromARGB(0, 83, 74, 74),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          IgnorePointer(
                            child: Container(
                              width: 140,
                              height: 120,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: cardSurface,
                                border: Border.all(color: recessEdge),
                                boxShadow: [
                                  BoxShadow(
                                    color: recessShadow,
                                    blurRadius: isInset ? 16 : 12,
                                    spreadRadius: isInset ? -2 : -3,
                                    offset: isInset
                                        ? const Offset(5, 6)
                                        : const Offset(4, 5),
                                  ),
                                  BoxShadow(
                                    color: recessHighlight,
                                    blurRadius: isInset ? 12 : 10,
                                    spreadRadius: isInset ? -3 : -2,
                                    offset: isInset
                                        ? const Offset(-3, -3)
                                        : const Offset(-3, -3),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () => AppNavigation.push(
                              context,
                              widget.section.builder,
                            ),
                            onHighlightChanged: (value) =>
                                setState(() => _isPressed = value),
                            borderRadius: BorderRadius.circular(13),
                            hoverColor: Colors.transparent,
                            highlightColor: Colors.transparent,
                            splashColor: Colors.transparent,
                            overlayColor: const WidgetStatePropertyAll(
                              Colors.transparent,
                            ),
                            child: Icon(
                              widget.section.icon,
                              color: UiPalette.primary,
                              size: 64,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.section.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            widget.section.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSection {
  const _SettingsSection({
    required this.title,
    required this.description,
    this.keywords = const [],
    required this.icon,
    required this.builder,
  });

  final String title;
  final String description;
  final List<String> keywords;
  final IconData icon;
  final WidgetBuilder builder;
}

class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({
    required this.auth,
    this.initialRecoveryRequests = false,
    super.key,
  });

  final AuthState auth;
  final bool initialRecoveryRequests;

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  final currentPassword = TextEditingController();
  final username = TextEditingController();
  final newPassword = TextEditingController();
  final confirmPassword = TextEditingController();
  final Map<int, TextEditingController> _recoveryUsernameControllers = {};
  final Map<int, TextEditingController> _recoveryReasonControllers = {};
  final Map<int, List<Map<String, dynamic>>> _recoveryMatches = {};
  final Map<int, Map<String, dynamic>?> _recoverySelectedMatches = {};
  List<Map<String, dynamic>> _recoveryRequests = const [];
  final currentPasswordFocus = FocusNode();
  final newPasswordFocus = FocusNode();
  final confirmPasswordFocus = FocusNode();
  String? message;

  bool get _isAdministrativeUser {
    final role = widget.auth.user?.role?.trim();
    if (role == null || role.isEmpty) return false;
    final normalized = role.toLowerCase();
    return normalized == 'admin' || normalized == 'system administrator';
  }

  @override
  void initState() {
    super.initState();
    username.text = widget.auth.user!.username;
    if (widget.initialRecoveryRequests) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshAccountRecoveryRequests();
      });
    }
  }

  @override
  void dispose() {
    currentPassword.dispose();
    username.dispose();
    newPassword.dispose();
    confirmPassword.dispose();
    for (final controller in _recoveryUsernameControllers.values) {
      controller.dispose();
    }
    for (final controller in _recoveryReasonControllers.values) {
      controller.dispose();
    }
    currentPasswordFocus.dispose();
    newPasswordFocus.dispose();
    confirmPasswordFocus.dispose();
    super.dispose();
  }

  Future<void> _changeUsername() async {
    final result =
        await widget.auth.changeUsername(currentPassword.text, username.text);
    if (!mounted) return;
    setState(() => message = result ?? 'تم تحديث اسم المستخدم.');
    if (result == null) currentPassword.clear();
  }

  Future<void> _changePassword() async {
    final result = await widget.auth.changePassword(
      currentPassword.text,
      newPassword.text,
      confirmPassword.text,
    );
    if (!mounted) return;
    setState(() =>
        message = result ?? 'تم تحديث كلمة المرور. يرجى تسجيل الدخول مجددًا.');
    if (result == null) {
      Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
    }
  }

  Future<void> _refreshAccountRecoveryRequests() async {
    final requests = await widget.auth.listAccountRecoveryRequests();
    if (!mounted) return;

    final sorted = List<Map<String, dynamic>>.of(requests);
    sorted.sort((left, right) {
      final leftStatus = (left['status'] ?? '').toString();
      final rightStatus = (right['status'] ?? '').toString();
      if (leftStatus == 'Pending' && rightStatus != 'Pending') return -1;
      if (rightStatus == 'Pending' && leftStatus != 'Pending') return 1;
      final leftDate =
          DateTime.tryParse((left['createdAtUtc'] ?? '').toString()) ??
              DateTime.fromMillisecondsSinceEpoch(0);
      final rightDate =
          DateTime.tryParse((right['createdAtUtc'] ?? '').toString()) ??
              DateTime.fromMillisecondsSinceEpoch(0);
      return rightDate.compareTo(leftDate);
    });

    setState(() {
      _recoveryRequests = sorted;
      message = sorted.isEmpty
          ? 'لا توجد طلبات استعادة معلنة.'
          : 'تم تحميل ${sorted.length} طلب استعادة للمراجعة.';
    });
  }

  Future<void> _approveRecoveryRequest(int recoveryRequestId) async {
    final selected = _recoverySelectedMatches[recoveryRequestId];
    if (selected != null) {
      final employeeOrSupplierUserId =
          (selected['targetUserId'] as num?)?.toInt();
      if (employeeOrSupplierUserId != null && employeeOrSupplierUserId > 0) {
        final approved = await widget.auth.approveAccountRecovery(
            recoveryRequestId, employeeOrSupplierUserId);
        if (!mounted) return;
        setState(() => message = approved
            ? 'تمت الموافقة على طلب الاستعادة.'
            : 'تعذر الموافقة على طلب الاستعادة.');
        await _refreshAccountRecoveryRequests();
        return;
      }
    }
    final accessList =
        (selected?['mobileAccess'] as List<Map<String, dynamic>>?) ??
            const <Map<String, dynamic>>[];
    final primaryAccess = accessList
        .where((access) =>
            (access['accessRole'] ?? '').toString().toLowerCase() ==
                'primary' &&
            access['accessIsActive'] == true)
        .toList();
    final targetUserId = primaryAccess.isNotEmpty
        ? (primaryAccess.first['userId'] as num?)?.toInt()
        : null;
    if (targetUserId == null || targetUserId <= 0) {
      setState(() => message =
          'اختر حسابًا أوليًا نشطًا للسجل الرسمي، ولا يتم الموافقة على وصول مُدار كحساب مستقل.');
      return;
    }

    final approved = await widget.auth.approveAccountRecovery(
      recoveryRequestId,
      targetUserId,
    );
    if (!mounted) return;
    setState(() => message = approved
        ? 'تمت الموافقة على طلب الاستعادة.'
        : 'تعذر الموافقة على طلب الاستعادة.');
    await _refreshAccountRecoveryRequests();
  }

  Future<void> _searchRecoveryMatches(
      int recoveryRequestId,
      String accountType,
      String submittedUsername,
      String submittedFullName,
      String phoneNumber,
      String verificationInfo) async {
    final terms = [
      submittedFullName,
      submittedUsername,
      phoneNumber,
      verificationInfo
    ].where((value) => value.trim().isNotEmpty).toList();
    final matches = <int, Map<String, dynamic>>{};
    for (final term in terms) {
      final found = await widget.auth
          .searchOfficialRecoveryMatches(accountType: accountType, term: term);
      for (final match in found) {
        if (accountType == 'Customer') {
          final customerId = (match['customerId'] as num?)?.toInt();
          if (customerId != null) matches[customerId] = match;
        } else {
          final officialId =
              (match['officialId'] ?? match['targetUserId'] ?? '').toString();
          matches[officialId.hashCode] = match;
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _recoveryMatches[recoveryRequestId] = matches.values.toList();
      _recoverySelectedMatches[recoveryRequestId] = null;
      message = matches.isEmpty
          ? 'لا توجد نتائج مطابقة للسجل الرسمي.'
          : 'تم العثور على ${matches.length} نتيجة؛ اختر نتيجة واحدة بوضوح.';
    });
  }

  Future<void> _rejectRecoveryRequest(int recoveryRequestId) async {
    final reason = _recoveryReasonControllers[recoveryRequestId]?.text.trim();
    final rejected = await widget.auth.rejectAccountRecovery(
      recoveryRequestId,
      reason: reason?.isEmpty == true ? null : reason,
    );
    if (!mounted) return;
    setState(() => message =
        rejected ? 'تم رفض طلب الاستعادة.' : 'تعذر رفض طلب الاستعادة.');
    await _refreshAccountRecoveryRequests();
  }

  String _recoveryAccountTypeLabel(String value) => switch (value) {
        'Customer' => 'عميل',
        'Employee' => 'موظف',
        'Supplier' => 'مورد',
        _ => value.isEmpty ? '-' : value,
      };

  String _recoveryStatusLabel(String value) => switch (value) {
        'Pending' => 'بانتظار المراجعة',
        'MatchRequired' => 'تحتاج مطابقة',
        'Approved' => 'تمت الموافقة',
        'Rejected' => 'مرفوض',
        'Completed' => 'مكتمل',
        'Expired' => 'منتهي',
        _ => value.isEmpty ? '-' : value,
      };

  String _roleLabel(String? role) => switch (role?.toLowerCase()) {
        'admin' => 'مدير',
        'viewer' => 'مستعرض',
        _ => 'غير محدد',
      };

  String _lastLoginLabel(BuildContext context, String value) {
    final date = DateTime.tryParse(value)?.toLocal();
    return date == null
        ? 'غير محدد'
        : MaterialLocalizations.of(context).formatFullDate(date);
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.user!;
    return Scaffold(
      appBar: AppBar(title: const Text('الحساب والمستخدم')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('إعدادات الحساب', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          ListTile(
            title: const Text('اسم المستخدم'),
            subtitle: Text(user.username),
          ),
          ListTile(
            title: const Text('الاسم الكامل'),
            subtitle: Text(user.fullName),
          ),
          ListTile(
            title: const Text('الدور'),
            subtitle: Text(_roleLabel(user.role)),
          ),
          ListTile(
            title: const Text('حالة الحساب'),
            subtitle: Text(user.isActive ? 'نشط' : 'غير نشط'),
          ),
          if (user.lastLoginUtc != null)
            ListTile(
              title: const Text('آخر تسجيل دخول'),
              subtitle: Text(_lastLoginLabel(context, user.lastLoginUtc!)),
            ),
          const SizedBox(height: 20),
          Text('تغيير اسم المستخدم',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          TextField(
            controller: username,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => currentPasswordFocus.requestFocus(),
            decoration: const InputDecoration(
              labelText: 'اسم المستخدم الجديد',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: currentPassword,
            focusNode: currentPasswordFocus,
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _changeUsername(),
            decoration: const InputDecoration(
              labelText: 'كلمة المرور الحالية',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _changeUsername,
              child: const Text('تغيير اسم المستخدم'),
            ),
          ),
          const SizedBox(height: 24),
          Text('تغيير كلمة المرور',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          TextField(
            controller: newPassword,
            focusNode: newPasswordFocus,
            obscureText: true,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => confirmPasswordFocus.requestFocus(),
            decoration: const InputDecoration(
              labelText: 'كلمة المرور الجديدة',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: confirmPassword,
            focusNode: confirmPasswordFocus,
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _changePassword(),
            decoration: const InputDecoration(
              labelText: 'تأكيد كلمة المرور الجديدة',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _changePassword,
              child: const Text('تغيير كلمة المرور'),
            ),
          ),
          if (_isAdministrativeUser) ...[
            const SizedBox(height: 28),
            Text('طلبات استعادة الحساب',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'راجع السجل الرسمي يدويًا. الموافقة تحفظ هوية المستخدم والـUserId والـMobileAccountId دون إنشاء حساب جديد.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _refreshAccountRecoveryRequests,
              icon: const Icon(Icons.refresh),
              label: const Text('تحديث الطلبات'),
            ),
            const SizedBox(height: 12),
            for (final request in _recoveryRequests)
              Builder(builder: (cardContext) {
                final recoveryRequestId =
                    (request['recoveryRequestId'] as num?)?.toInt() ?? 0;
                final status = (request['status'] ?? '').toString();
                final accountType = (request['accountType'] ?? '').toString();
                final submittedFullName =
                    (request['submittedFullName'] ?? request['fullName'] ?? '')
                        .toString();
                final submittedUsername =
                    (request['submittedUsername'] ?? '').toString();
                final phoneNumber = (request['phoneNumber'] ?? '').toString();
                final customerCode = (request['customerCode'] ?? '').toString();
                final employeeCode = (request['employeeCode'] ?? '').toString();
                final supplierCode = (request['supplierCode'] ?? '').toString();
                final verificationInfo =
                    (request['verificationInfo'] ?? '').toString();
                final targetCustomerId =
                    (request['targetCustomerId'] as num?)?.toInt();
                final targetEmployeeId =
                    (request['targetEmployeeId'] as num?)?.toInt();
                final targetSupplierId =
                    (request['targetSupplierId'] as num?)?.toInt();
                final createdAtUtc = DateTime.tryParse(
                        (request['createdAtUtc'] ?? '').toString())
                    ?.toLocal();
                final reasonController = _recoveryReasonControllers.putIfAbsent(
                    recoveryRequestId, TextEditingController.new);
                final matches = _recoveryMatches[recoveryRequestId] ??
                    const <Map<String, dynamic>>[];
                final selectedMatch =
                    _recoverySelectedMatches[recoveryRequestId];

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('طلب استعادة #$recoveryRequestId',
                            style: Theme.of(cardContext).textTheme.titleMedium),
                        const SizedBox(height: 6),
                        Text('الحالة: ${_recoveryStatusLabel(status)}'),
                        Text(
                            'نوع الحساب: ${_recoveryAccountTypeLabel(accountType)}'),
                        Text(
                            'الاسم الكامل المرسل: ${submittedFullName.isEmpty ? '-' : submittedFullName}'),
                        Text(
                            'اسم المستخدم المرسل: ${submittedUsername.isEmpty ? 'غير مدخل' : submittedUsername}'),
                        Text(
                            'رقم الهاتف المرسل: ${phoneNumber.isEmpty ? '-' : phoneNumber}'),
                        if (customerCode.isNotEmpty)
                          Text('كود العميل: $customerCode'),
                        if (employeeCode.isNotEmpty)
                          Text('كود الموظف: $employeeCode'),
                        if (supplierCode.isNotEmpty)
                          Text('كود المورد: $supplierCode'),
                        Text(
                            'معلومة التحقق: ${verificationInfo.isEmpty ? '-' : verificationInfo}'),
                        if (targetCustomerId != null)
                          Text('السجل المطابق: عميل رقم $targetCustomerId'),
                        if (targetEmployeeId != null)
                          Text('السجل المطابق: موظف رقم $targetEmployeeId'),
                        if (targetSupplierId != null)
                          Text('السجل المطابق: مورد رقم $targetSupplierId'),
                        if (createdAtUtc != null)
                          Text('تاريخ الإرسال: ${createdAtUtc.toString()}'),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () => _searchRecoveryMatches(
                              recoveryRequestId,
                              accountType,
                              submittedUsername,
                              submittedFullName,
                              phoneNumber,
                              verificationInfo),
                          icon: const Icon(Icons.manage_search_outlined),
                          label: const Text('البحث عن السجل الرسمي'),
                        ),
                        if (matches.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final match in matches)
                            Builder(builder: (matchContext) {
                              final matchCustomerId =
                                  (match['customerId'] as num?)?.toInt() ?? 0;
                              final matchOfficialId =
                                  (match['officialId'] ?? '').toString();
                              final matchType =
                                  (match['accountType'] ?? accountType)
                                      .toString();
                              final accessList =
                                  (match['mobileAccess'] as List<dynamic>? ??
                                          const <dynamic>[])
                                      .whereType<Map<String, dynamic>>()
                                      .toList();
                              final selected = selectedMatch != null &&
                                  (accountType == 'Customer'
                                      ? (selectedMatch['customerId'] as num?)
                                              ?.toInt() ==
                                          matchCustomerId
                                      : (selectedMatch['targetUserId'] as num?)
                                              ?.toInt() ==
                                          (match['targetUserId'] as num?)
                                              ?.toInt());
                              final primary = accessList
                                  .where((access) =>
                                      (access['accessRole'] ?? '')
                                          .toString()
                                          .toLowerCase() ==
                                      'primary')
                                  .toList();
                              final managed = accessList
                                  .where((access) =>
                                      (access['accessRole'] ?? '')
                                          .toString()
                                          .toLowerCase() ==
                                      'managed')
                                  .toList();
                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: InkWell(
                                  onTap: () => setState(() =>
                                      _recoverySelectedMatches[
                                          recoveryRequestId] = match),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(children: [
                                      Icon(selected
                                          ? Icons.radio_button_checked
                                          : Icons.radio_button_unchecked),
                                      const SizedBox(width: 8),
                                      Expanded(
                                          child: Text(
                                        matchType == 'Customer'
                                            ? '${(match['customerName'] ?? 'عميل غير مسمى')}\nكود العميل: ${(match['customerCode'] ?? '-')}\nرقم الهاتف: ${CustomerPhonePrivacy.maskForDisplay(match['phoneNumber']?.toString())}\nالحساب الأساسي: ${primary.isEmpty ? 'لا' : 'نعم'}\nالعلاقات المُدارة: ${managed.length}'
                                            : '${(match['officialName'] ?? match['fullName'] ?? 'غير مسمى')}\n${matchType == 'Employee' ? 'كود الموظف' : 'كود المورد'}: ${matchOfficialId.isEmpty ? '-' : matchOfficialId}\nرقم الهاتف: ${(match['phoneNumber'] ?? '-')}\nاسم المستخدم: ${(match['username'] ?? '-')}\nحالة حساب الجوال: ${(match['mobileAccountIsActive'] == true ? 'نشط' : 'غير نشط')}',
                                      )),
                                    ]),
                                  ),
                                ),
                              );
                            }),
                        ],
                        const SizedBox(height: 8),
                        TextField(
                          controller: reasonController,
                          decoration: const InputDecoration(
                              labelText: 'سبب الرفض (اختياري)',
                              border: OutlineInputBorder()),
                        ),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(
                              child: FilledButton.icon(
                                  onPressed: status == 'Rejected' ||
                                          status == 'Completed' ||
                                          selectedMatch == null
                                      ? null
                                      : () => _approveRecoveryRequest(
                                          recoveryRequestId),
                                  icon: const Icon(Icons.check_circle_outline),
                                  label: const Text('موافقة'))),
                          const SizedBox(width: 8),
                          Expanded(
                              child: OutlinedButton.icon(
                                  onPressed: status == 'Approved' ||
                                          status == 'Rejected' ||
                                          status == 'Completed'
                                      ? null
                                      : () => _rejectRecoveryRequest(
                                          recoveryRequestId),
                                  icon: const Icon(Icons.cancel_outlined),
                                  label: const Text('رفض'))),
                        ]),
                      ],
                    ),
                  ),
                );
              }),
          ],
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(message!),
            ),
        ],
      ),
    );
  }
}

class AppearanceSettingsScreen extends StatelessWidget {
  const AppearanceSettingsScreen({
    required this.themeState,
    required this.uiScale,
    super.key,
  });

  final ThemeState themeState;
  final UiScaleState uiScale;

  String _themeLabel(AppThemePreference preference) => switch (preference) {
        AppThemePreference.light => 'الوضع الفاتح',
        AppThemePreference.dark => 'الوضع الداكن',
        AppThemePreference.system => 'اتباع إعدادات النظام',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات المظهر')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('المظهر', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          RadioGroup<AppThemePreference>(
            groupValue: themeState.preference,
            onChanged: (value) {
              if (value != null) themeState.setPreference(value);
            },
            child: Column(
              children: AppThemePreference.values
                  .map(
                    (preference) => RadioListTile<AppThemePreference>(
                      value: preference,
                      title: Text(_themeLabel(preference)),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 16),
          Text('حجم المحتوى', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          DropdownButtonFormField<double>(
            initialValue: uiScale.scale,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
            ),
            items: UiScaleState.levels
                .map(
                  (scale) => DropdownMenuItem(
                    value: scale,
                    child: Text('${(scale * 100).round()}%'),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) uiScale.setScale(value);
            },
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              onPressed: uiScale.reset,
              child: const Text('إعادة الافتراضي'),
            ),
          ),
        ],
      ),
    );
  }
}

class SalesSettingsScreen extends StatelessWidget {
  const SalesSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const StructurePlaceholder(
        title: 'إعدادات المبيعات',
        description:
            'كل ما يخص المبيعات\nالصفحة جاهزة للتنظيم لاحقاً دون تعديل قاعدة البيانات.',
      );
}

class InventorySettingsScreen extends StatelessWidget {
  const InventorySettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const StructurePlaceholder(
        title: 'إعدادات المخزون',
        description:
            'إعدادات إدارة المخزون\nالهيكل جاهز لاستقبال التعديلات المستقبلية.',
      );
}

class ProductionSettingsScreen extends StatelessWidget {
  const ProductionSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const ProductionRoutesScreen();
}

class MeasurementsSettingsScreen extends StatefulWidget {
  const MeasurementsSettingsScreen({super.key});

  @override
  State<MeasurementsSettingsScreen> createState() =>
      _MeasurementsSettingsScreenState();
}

class _MeasurementsSettingsScreenState
    extends State<MeasurementsSettingsScreen> {
  static final String _baseUrl = EnvironmentConfig.apiBaseUrl;

  bool _loading = true;
  bool _saving = false;
  List<_MeasurementTypeRow> _items = const [];
  final TextEditingController _newNameController = TextEditingController();
  final TextEditingController _newCountController =
      TextEditingController(text: '5');
  final List<TextEditingController> _newFieldControllers = [];
  final List<FocusNode> _newFieldFocusNodes = [];
  final FocusNode _newNameFocusNode = FocusNode();
  final FocusNode _newCountFocusNode = FocusNode();
  bool _isAddingNew = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _newNameFocusNode.dispose();
    _newCountFocusNode.dispose();
    _newNameController.dispose();
    _newCountController.dispose();
    for (final controller in _newFieldControllers) {
      controller.dispose();
    }
    for (final focusNode in _newFieldFocusNodes) {
      focusNode.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final response = await http.get(Uri.parse('$_baseUrl/consumption-rules'));
      if (!mounted) return;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final productTypes = ((decoded['productTypes'] as List?) ?? const [])
          .map((item) =>
              _MeasurementTypeRow.fromJson(item as Map<String, dynamic>))
          .toList();
      final fields = ((decoded['measurementFields'] as List?) ?? const []);
      final grouped = <int, List<String>>{};
      for (final item in fields) {
        final map = item as Map<String, dynamic>;
        final productTypeId = (map['productTypeId'] as int?) ?? 0;
        final name = (map['nameAr'] as String?) ?? '';
        if (productTypeId > 0 && name.trim().isNotEmpty) {
          grouped.putIfAbsent(productTypeId, () => <String>[]);
          grouped[productTypeId]!.add(name.trim());
        }
      }

      setState(() {
        _items = productTypes.map((row) {
          final names = grouped[row.productTypeId] ?? const <String>[];
          return row.copyWith(fieldNames: names);
        }).toList();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر تحميل البيانات: $error')),
      );
    }
  }

  String _extractServerErrorMessage(http.Response response,
      {String fallback = 'تعذر حفظ الإعدادات.'}) {
    if (response.body.trim().isEmpty) {
      return fallback;
    }

    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final message = (decoded['message'] ??
                decoded['title'] ??
                decoded['detail'] ??
                decoded['error'])
            .toString()
            .trim();
        if (message.isNotEmpty && message.toLowerCase() != 'null') {
          return message;
        }
      }
      if (decoded is String && decoded.trim().isNotEmpty) {
        return decoded.trim();
      }
    } catch (_) {}

    final raw = response.body.replaceAll(RegExp(r'\s+'), ' ').trim();
    return raw.isNotEmpty && raw.toLowerCase() != 'null' ? raw : fallback;
  }

  String _friendlyErrorMessage(Object error,
      {String fallback = 'حدث خطأ غير متوقع.'}) {
    final raw = error.toString();
    final normalized = raw
        .replaceFirst(
            RegExp(r'^(Exception|Error):\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final lower = normalized.toLowerCase();

    if (lower.contains('duplicate') ||
        lower.contains('مكرر') ||
        lower.contains('unique index') ||
        lower.contains('ix_') ||
        lower.contains('هذه القاعدة موجودة') ||
        lower.contains('القاعدة موجودة') ||
        lower.contains('already exists')) {
      return 'هذه القاعدة موجودة فعليًا لنفس القطعة بنفس المعطيات. استخدم اسمًا أو صيغة مختلفة.';
    }

    if (lower.contains('not found') || lower.contains('غير موجود')) {
      return 'القطعة غير موجودة أو تم حذفها.';
    }

    if (lower.contains('required') ||
        lower.contains('مطلوب') ||
        lower.contains('validation')) {
      return 'بيانات القطعة غير مكتملة. تحقق من الاسم وأسماء الحقول.';
    }

    if (normalized.isNotEmpty && normalized != 'null') {
      return normalized;
    }

    return fallback;
  }

  Future<void> _saveNewItem() async {
    final pieceName = _newNameController.text.trim();
    if (pieceName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يجب إدخال اسم القطعة.')),
      );
      return;
    }

    final count = int.tryParse(_newCountController.text.trim()) ?? 0;
    final list = _newFieldControllers
        .map((controller) => controller.text.trim())
        .where((value) => value.isNotEmpty)
        .toList();

    if (count <= 0 && list.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('يجب تحديد عدد الحقول أو إدخال أسماء الحقول.')),
      );
      return;
    }

    final payload = {
      'nameAr': pieceName,
      'fieldCount': count > 0 ? count : list.length,
      'fieldNames': list.isNotEmpty
          ? list
          : List.generate(count, (index) => 'حقل ${index + 1}'),
    };

    try {
      setState(() => _saving = true);
      final response = await http.post(
        Uri.parse('$_baseUrl/consumption-rules/measurement-types'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(response.body);
      }

      if (!mounted) return;
      _newNameController.clear();
      _newCountController.text = '5';
      for (final controller in _newFieldControllers) {
        controller.dispose();
      }
      for (final focusNode in _newFieldFocusNodes) {
        focusNode.dispose();
      }
      _newFieldControllers.clear();
      _newFieldFocusNodes.clear();
      setState(() => _isAddingNew = false);
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content:
                Text('تعذر إنشاء القطعة: ${_friendlyErrorMessage(error)}')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateRow(_MeasurementTypeRow row) async {
    final fieldNames = row.fieldNames
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toList();

    if (fieldNames.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يجب وجود حقل قياس واحد على الأقل.')),
      );
      return;
    }

    try {
      setState(() => _saving = true);
      final response = await http.put(
        Uri.parse(
            '$_baseUrl/consumption-rules/measurement-types/${row.productTypeId}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'nameAr': row.nameAr,
          'fieldNames': fieldNames,
        }),
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(_extractServerErrorMessage(response,
            fallback: 'تعذر تحديث قياسات القطعة.'));
      }

      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'تعذر تحديث قياسات القطعة: ${_friendlyErrorMessage(error)}')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteRow(_MeasurementTypeRow row) async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (_) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              FocusScope.of(context).nextFocus(),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              FocusScope.of(context).previousFocus(),
        },
        child: AlertDialog(
        title: const Text('تأكيد الحذف'),
        content: Text(
            'هل تريد حذف قطعة ${row.nameAr}؟\nإذا كانت مرتبطة بقواعد الاستهلاك سيتم منع الحذف.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context, true),
              child: const Text('حذف')),
        ],
      ),
      ),
    );

    if (proceed != true) return;

    try {
      final response = await http.delete(Uri.parse(
          '$_baseUrl/consumption-rules/measurement-types/${row.productTypeId}'));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(
            _extractServerErrorMessage(response, fallback: 'تعذر حذف القطعة.'));
      }
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('تعذر حذف القطعة: ${_friendlyErrorMessage(error)}')),
      );
    }
  }

  void _generateNewFieldControllers(int count) {
    final previousValues = <String>[];
    for (var i = 0; i < _newFieldControllers.length && i < count; i++) {
      previousValues.add(_newFieldControllers[i].text.trim());
    }

    for (final controller in _newFieldControllers) {
      controller.dispose();
    }
    for (final focusNode in _newFieldFocusNodes) {
      focusNode.dispose();
    }

    _newFieldControllers.clear();
    _newFieldFocusNodes.clear();

    for (var i = 0; i < count; i++) {
      final value = i < previousValues.length && previousValues[i].isNotEmpty
          ? previousValues[i]
          : (i == 0 ? 'الطول' : '');
      _newFieldControllers.add(TextEditingController(text: value));
      _newFieldFocusNodes.add(FocusNode());
    }
  }

  void _refreshFieldEditorsFromCount() {
    final count = int.tryParse(_newCountController.text.trim()) ?? 0;
    if (count <= 0) {
      return;
    }

    if (count == _newFieldControllers.length) {
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _generateNewFieldControllers(count);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _newFieldFocusNodes.isEmpty) {
        return;
      }
      FocusScope.of(context).requestFocus(_newFieldFocusNodes.first);
    });
  }

  void _moveToNextNewField(int index) {
    if (index < _newFieldFocusNodes.length - 1) {
      FocusScope.of(context).requestFocus(_newFieldFocusNodes[index + 1]);
      return;
    }
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('إدارة قياسات القطع'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'تحديث',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  textDirection: TextDirection.rtl,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('أنواع القطع',
                        style: TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold)),
                    FilledButton.icon(
                      onPressed: () => setState(() {
                        _isAddingNew = !_isAddingNew;
                        if (_isAddingNew) {
                          _generateNewFieldControllers(
                              int.tryParse(_newCountController.text.trim()) ??
                                  5);
                        }
                      }),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('إضافة قطعة'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_isAddingNew)
                  Container(
                    padding: const EdgeInsets.all(16),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF2B6869)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          textDirection: TextDirection.rtl,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _newNameController,
                                focusNode: _newNameFocusNode,
                                textInputAction: TextInputAction.next,
                                textAlign: TextAlign.right,
                                onSubmitted: (_) => FocusScope.of(context)
                                    .requestFocus(_newCountFocusNode),
                                decoration: const InputDecoration(
                                  labelText: 'نوع القطعة',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 120,
                              child: TextField(
                                controller: _newCountController,
                                focusNode: _newCountFocusNode,
                                keyboardType: TextInputType.number,
                                textInputAction: TextInputAction.next,
                                textAlign: TextAlign.right,
                                onEditingComplete: () =>
                                    _refreshFieldEditorsFromCount(),
                                onSubmitted: (_) =>
                                    _refreshFieldEditorsFromCount(),
                                decoration: const InputDecoration(
                                  labelText: 'عدد الحقول',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: List.generate(_newFieldControllers.length,
                              (index) {
                            return SizedBox(
                              width: 170,
                              child: TextField(
                                controller: _newFieldControllers[index],
                                focusNode: _newFieldFocusNodes[index],
                                textInputAction:
                                    index == _newFieldControllers.length - 1
                                        ? TextInputAction.done
                                        : TextInputAction.next,
                                textAlign: TextAlign.right,
                                onSubmitted: (_) => _moveToNextNewField(index),
                                decoration: InputDecoration(
                                  labelText: 'الحقل ${index + 1}',
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _saveNewItem,
                            icon: const Icon(Icons.save_rounded),
                            label: const Text('حفظ'),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_items.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Text('لا توجد قطع مسجلة حالياً.',
                        textAlign: TextAlign.center),
                  )
                else
                  ..._items.map((item) => _MeasurementTypeCard(
                        item: item,
                        onChanged: (updated) {
                          setState(() {
                            final index = _items.indexWhere((entry) =>
                                entry.productTypeId == updated.productTypeId);
                            if (index >= 0) {
                              _items[index] = updated;
                            }
                          });
                        },
                        onSave: _updateRow,
                        onDelete: _deleteRow,
                      )),
              ],
            ),
    );
  }
}

class _MeasurementTypeCard extends StatefulWidget {
  const _MeasurementTypeCard({
    required this.item,
    required this.onChanged,
    required this.onSave,
    required this.onDelete,
  });

  final _MeasurementTypeRow item;
  final ValueChanged<_MeasurementTypeRow> onChanged;
  final Future<void> Function(_MeasurementTypeRow) onSave;
  final Future<void> Function(_MeasurementTypeRow) onDelete;

  @override
  State<_MeasurementTypeCard> createState() => _MeasurementTypeCardState();
}

class _MeasurementTypeCardState extends State<_MeasurementTypeCard> {
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _controllers = [
      for (final name in widget.item.fieldNames)
        TextEditingController(text: name),
    ];
    _focusNodes = [
      for (var i = 0; i < _controllers.length; i++) FocusNode(),
    ];
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    for (final focusNode in _focusNodes) {
      focusNode.dispose();
    }
    super.dispose();
  }

  void _addField() {
    setState(() {
      _controllers.add(TextEditingController(text: 'قياس جديد'));
      _focusNodes.add(FocusNode());
    });
  }

  Future<void> _saveCurrent() async {
    final names = _controllers
        .map((controller) => controller.text.trim())
        .where((value) => value.isNotEmpty)
        .toList();
    final updated =
        widget.item.copyWith(fieldNames: names, nameAr: widget.item.nameAr);
    widget.onChanged(updated);
    await widget.onSave(updated);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF2B6869)),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                textDirection: TextDirection.rtl,
                children: [
                  Expanded(
                    child: Row(
                      textDirection: TextDirection.rtl,
                      children: [
                        Text(widget.item.nameAr,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16)),
                        const SizedBox(width: 12),
                        Text('عدد القياسات: ${widget.item.fieldNames.length}',
                            style: const TextStyle(
                                color: Colors.grey, fontSize: 12)),
                      ],
                    ),
                  ),
                  Icon(_expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                children: [
                  Text('عدد حقول القياسات: ${_controllers.length}',
                      textAlign: TextAlign.right),
                  const SizedBox(height: 12),
                  if (_controllers.isNotEmpty)
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: List.generate(_controllers.length, (index) {
                        return SizedBox(
                          width: 180,
                          child: TextField(
                            controller: _controllers[index],
                            focusNode: _focusNodes[index],
                            textInputAction: index == _controllers.length - 1
                                ? TextInputAction.done
                                : TextInputAction.next,
                            textAlign: TextAlign.right,
                            onSubmitted: (_) {
                              if (index < _controllers.length - 1) {
                                FocusScope.of(context)
                                    .requestFocus(_focusNodes[index + 1]);
                              } else {
                                FocusScope.of(context).unfocus();
                              }
                            },
                            decoration: InputDecoration(
                              labelText: 'قياس ${index + 1}',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        );
                      }),
                    ),
                  const SizedBox(height: 14),
                  Row(
                    textDirection: TextDirection.rtl,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        onPressed: _addField,
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('إضافة حقل قياس'),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: () => _saveCurrent(),
                        icon: const Icon(Icons.save_rounded),
                        label: const Text('حفظ'),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        onPressed: () => widget.onDelete(widget.item),
                        icon: const Icon(Icons.delete_rounded),
                        label: const Text('حذف القطعة'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MeasurementTypeRow {
  const _MeasurementTypeRow({
    required this.productTypeId,
    required this.nameAr,
    required this.fieldNames,
  });

  final int productTypeId;
  final String nameAr;
  final List<String> fieldNames;

  _MeasurementTypeRow copyWith({String? nameAr, List<String>? fieldNames}) =>
      _MeasurementTypeRow(
        productTypeId: productTypeId,
        nameAr: nameAr ?? this.nameAr,
        fieldNames: fieldNames ?? this.fieldNames,
      );

  factory _MeasurementTypeRow.fromJson(Map<String, dynamic> json) {
    final productTypeId = (json['productTypeId'] as int?) ?? 0;
    final name = (json['nameAr'] as String?) ?? '';
    return _MeasurementTypeRow(
      productTypeId: productTypeId,
      nameAr: name,
      fieldNames: const [],
    );
  }
}

class PieceTypesSettingsScreen extends StatelessWidget {
  const PieceTypesSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const StructurePlaceholder(
        title: 'إعدادات أنواع القطع',
        description: 'أنواع القطع\nتجهيز الهيكل فقط دون تعديل البيانات.',
      );
}

class FabricConsumptionRulesSettingsScreen extends StatelessWidget {
  const FabricConsumptionRulesSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const ConsumptionRulesSettingsScreen();
}

class PricingSettingsScreen extends StatelessWidget {
  const PricingSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const StructurePlaceholder(
        title: 'إعدادات التسعير',
        description: 'قواعد التسعير\nتم تجهيز هيكل الصفحة فقط.',
      );
}

class FabricSettingsScreen extends StatelessWidget {
  const FabricSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const StructurePlaceholder(
        title: 'إعدادات الأقمشة',
        description: 'تصنيفات الأقمشة\nلا توجد تغييرات على قاعدة البيانات.',
      );
}

class SystemSettingsScreen extends StatelessWidget {
  const SystemSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const StructurePlaceholder(
        title: 'إعدادات النظام',
        description:
            'الإعدادات العامة\nإعدادات الطباعة\nالهيكل جاهز للمرحلة التالية.',
      );
}
