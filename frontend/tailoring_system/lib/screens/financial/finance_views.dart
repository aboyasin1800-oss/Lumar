import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/app_navigation.dart';
import '../../core/customer_phone_privacy.dart';
import '../../core/finance_ui_text.dart';
import '../../core/theme/app_breakpoints.dart';
import 'package:uuid/uuid.dart';

import '../../models/finance_models.dart';
import '../../models/payroll_models.dart';
import '../../providers/finance_provider.dart';
import '../../repositories/finance_repository.dart';
import '../../repositories/payroll_repository.dart';
import '../../services/auth_state.dart';
import '../customers_screen.dart';

final _money = NumberFormat('#,##0.00');
final _date = DateFormat('yyyy/MM/dd');
String _text(String? value) =>
    value == null || value.trim().isEmpty ? '-' : value;

class FinancialScreen extends StatefulWidget {
  const FinancialScreen({this.auth, super.key});
  final AuthState? auth;
  @override
  State<FinancialScreen> createState() => _FinancialScreenState();
}

class _FinancialScreenState extends State<FinancialScreen>
    with SingleTickerProviderStateMixin {
  late final FinanceProvider provider;
  late final TabController tabs;
  @override
  void initState() {
    super.initState();
    tabs = TabController(length: 8, vsync: this);
    provider = FinanceProvider()..loadOverview();
  }

  @override
  void dispose() {
    tabs.dispose();
    provider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: provider,
        builder: (context, _) =>
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ColoredBox(
              color: Theme.of(context).brightness == Brightness.light
                  ? const Color(0xFFFFFFFF)
                  : Theme.of(context).scaffoldBackgroundColor,
              child: Row(children: [
                Expanded(
                    child: Text('الإدارة المالية',
                        style:
                            Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  color: Theme.of(context).brightness ==
                                          Brightness.light
                                      ? const Color(0xFF172033)
                                      : null,
                                  fontWeight: FontWeight.w700,
                                ))),
                IconButton(
                    tooltip: 'تحديث البيانات',
                    onPressed: provider.state == FinanceLoadState.loading
                        ? null
                        : provider.loadOverview,
                    icon: const Icon(Icons.refresh))
              ])),
          const SizedBox(height: 12),
          ColoredBox(
            color: Theme.of(context).brightness == Brightness.light
                ? const Color(0xFFFFFFFF)
                : Theme.of(context).scaffoldBackgroundColor,
            child: TabBar(
                controller: tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerColor: Theme.of(context).brightness == Brightness.light
                    ? const Color(0xFFCBD5E1)
                    : null,
                indicatorColor: Theme.of(context).brightness == Brightness.light
                    ? const Color(0xFF168F86)
                    : null,
                labelColor: Theme.of(context).brightness == Brightness.light
                    ? const Color(0xFF168F86)
                    : null,
                unselectedLabelColor:
                    Theme.of(context).brightness == Brightness.light
                        ? const Color(0xFF5B687A)
                        : null,
                tabs: const [
                  Tab(icon: Icon(Icons.query_stats_outlined), text: 'الإحصاء'),
                  Tab(
                      icon: Icon(Icons.assessment_outlined),
                      text: 'القوائم والتقارير'),
                  Tab(icon: Icon(Icons.swap_horiz_outlined), text: 'المعاملات'),
                  Tab(
                      icon: Icon(Icons.person_search_outlined),
                      text: 'أستاذ العميل'),
                  Tab(
                      icon: Icon(Icons.account_balance_wallet_outlined),
                      text: 'النقدية'),
                  Tab(icon: Icon(Icons.menu_book_outlined), text: 'القيود'),
                  Tab(icon: Icon(Icons.account_tree_outlined), text: 'الأستاذ'),
                  Tab(
                      icon: Icon(Icons.precision_manufacturing_outlined),
                      text: 'الأصول'),
                ]),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ColoredBox(
              color: Theme.of(context).brightness == Brightness.light
                  ? const Color(0xFFF4F7FA)
                  : Theme.of(context).scaffoldBackgroundColor,
              child: TabBarView(controller: tabs, children: [
                _FinanceStatisticsTab(provider: provider),
                const _FinancialReportsTab(),
                const FinancialTransactionsScreen(embedded: true),
                const CustomerLedgerScreen(embedded: true),
                CashAccountsScreen(
                    embedded: true, auth: widget.auth ?? AuthState.instance),
                const JournalEntriesScreen(embedded: true),
                const LedgerAccountsScreen(embedded: true),
                const _FixedAssetsTab(),
              ]),
            ),
          ),
        ]),
      );
}

class _FinanceStatisticsTab extends StatelessWidget {
  const _FinanceStatisticsTab({required this.provider});
  final FinanceProvider provider;
  @override
  Widget build(BuildContext context) {
    if (provider.state == FinanceLoadState.loading ||
        provider.state == FinanceLoadState.idle) {
      return const Center(child: CircularProgressIndicator());
    }
    if (provider.state == FinanceLoadState.error) {
      return _ErrorPanel(onRetry: provider.loadOverview);
    }
    final dashboard = provider.dashboard;
    if (dashboard == null) return _ErrorPanel(onRetry: provider.loadOverview);
    final metrics = [
      (
        'إجمالي الإيرادات',
        _money.format(dashboard.revenue),
        Icons.trending_up_outlined
      ),
      (
        'إجمالي التحصيلات',
        _money.format(dashboard.collections),
        Icons.payments_outlined
      ),
      (
        'الذمم المدينة',
        _money.format(dashboard.receivables),
        Icons.person_search_outlined
      ),
      (
        'متبقي الطلبات المفتوحة',
        _money.format(
            provider.financialStatements?.balanceSheet.openOrdersRemaining ??
                0),
        Icons.assignment_outlined
      ),
      (
        'النقدية الحالية',
        _money.format(dashboard.cashBalance),
        Icons.account_balance_wallet_outlined
      ),
      ('القيود', '${dashboard.journalEntries}', Icons.menu_book_outlined),
      (
        'الحركات المالية',
        '${dashboard.financialTransactions}',
        Icons.swap_horiz_outlined
      ),
      (
        'العملاء النشطون مالياً',
        '${dashboard.financialCustomers}',
        Icons.people_outline
      ),
      (
        'إيراد اليوم',
        _money.format(dashboard.dailyRevenue),
        Icons.today_outlined
      ),
      (
        'إيراد الشهر',
        _money.format(dashboard.monthlyRevenue),
        Icons.calendar_month_outlined
      ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final columns = width >= AppBreakpoints.largeDesktop
          ? 4
          : width >= AppBreakpoints.desktop
              ? 3
              : width >= AppBreakpoints.tablet
                  ? 2
                  : 1;
      final sectionWidth = columns == 1 ? width : (width - 12) / 2;
      return ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(4, 0, 4, 20),
          children: [
            Text('نظرة عامة', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('مؤشرات محسوبة من سجلات المالية والعملاء الحالية.'),
            const SizedBox(height: 16),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: metrics.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisExtent: 100,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12),
              itemBuilder: (context, index) {
                final metric = metrics[index];
                return _FinanceMetricCard(
                    label: metric.$1, value: metric.$2, icon: metric.$3);
              },
            ),
            const SizedBox(height: 20),
            Wrap(spacing: 12, runSpacing: 20, children: [
              SizedBox(
                  width: sectionWidth,
                  child: _DashboardCustomerSection(
                      title: 'أعلى العملاء مديونية',
                      description: 'حسب آخر رصيد رسمي في أستاذ العميل.',
                      items: dashboard.topDebtors)),
              SizedBox(
                  width: sectionWidth,
                  child: _DashboardCustomerSection(
                      title: 'أعلى العملاء تحصيلاً',
                      description: 'حسب الدفعات المسجلة غير المستردة.',
                      items: dashboard.topCollections)),
            ]),
            const SizedBox(height: 20),
            _SectionHeading(
                title: 'آخر النشاطات المالية',
                description: 'أحدث الحركات المسجلة.'),
            ...dashboard.recentActivities.map((item) => _CashListRow(
                title: FinanceUiText.transactionType(item.transactionType),
                subtitle:
                    '${item.referenceNumber} - ${_date.format(item.createdAt)}',
                value: _money.format(item.amount))),
          ]);
    });
  }
}

class _FinanceMetricCard extends StatelessWidget {
  const _FinanceMetricCard(
      {required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(
      child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(icon, size: 30),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontWeight: FontWeight.bold))
                ])),
          ])));
}

class _DashboardCustomerSection extends StatelessWidget {
  const _DashboardCustomerSection(
      {required this.title, required this.description, required this.items});
  final String title;
  final String description;
  final List<FinanceCustomerMetric> items;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _SectionHeading(title: title, description: description),
        if (items.isEmpty)
          const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('لا توجد بيانات متاحة.')),
        ...items.map((item) => _CashListRow(
            title: '${item.customerCode} - ${item.customerName}',
            value: _money.format(item.amount))),
      ]);
}

class _FinancialReportsTab extends StatelessWidget {
  const _FinancialReportsTab();
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('القوائم والتقارير',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const TabBar(tabs: [
            Tab(text: 'القوائم المالية'),
            Tab(text: 'التقارير المتقدمة'),
          ]),
          const SizedBox(height: 8),
          const Expanded(
              child: TabBarView(children: [
            _FinancialStatementsTabs(),
            _AdvancedReportsTab(),
          ])),
        ]),
      );
}

class _FinancialStatementsTabs extends StatefulWidget {
  const _FinancialStatementsTabs();
  @override
  State<_FinancialStatementsTabs> createState() =>
      _FinancialStatementsTabsState();
}

class _FinancialStatementsTabsState extends State<_FinancialStatementsTabs> {
  final repository = FinanceRepository();
  late Future<FinancialStatements> future;

  @override
  void initState() {
    super.initState();
    future = repository.getFinancialStatements();
  }

  void reload() => setState(() => future = repository.getFinancialStatements());

  @override
  Widget build(BuildContext context) => FutureBuilder<FinancialStatements>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return _ErrorPanel(onRetry: reload);
          final statements = snapshot.data!;
          return DefaultTabController(
            length: 3,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const Expanded(
                        child: Text('القوائم المالية من البيانات الفعلية')),
                    IconButton(
                        tooltip: 'تحديث القوائم',
                        onPressed: reload,
                        icon: const Icon(Icons.refresh)),
                  ]),
                  const TabBar(tabs: [
                    Tab(text: 'الأرباح والخسائر'),
                    Tab(text: 'الميزانية'),
                    Tab(text: 'التدفقات النقدية'),
                  ]),
                  const SizedBox(height: 8),
                  Expanded(
                      child: TabBarView(children: [
                    FinancialProfitLossStatement(
                        profitLoss: statements.profitLoss),
                    _FinancialValueList(title: 'الميزانية العمومية', values: [
                      ('الأصول', statements.balanceSheet.assets),
                      ('الالتزامات', statements.balanceSheet.liabilities),
                      (
                        'الحسابات المدينة',
                        statements.balanceSheet.accountsReceivable
                      ),
                      (
                        'متبقي الطلبات المفتوحة',
                        statements.balanceSheet.openOrdersRemaining
                      ),
                      ('قيمة المخزون', statements.balanceSheet.inventoryValue),
                      ('حقوق الملكية', statements.balanceSheet.equity),
                    ]),
                    _CashFlowStatement(cashFlow: statements.cashFlow),
                  ])),
                ]),
          );
        },
      );
}

class FinancialProfitLossStatement extends StatelessWidget {
  const FinancialProfitLossStatement({required this.profitLoss, super.key});

  final FinancialProfitLoss profitLoss;

  @override
  Widget build(BuildContext context) {
    final costs = profitLoss.costBreakdown;
    return _FinancialValueList(
      title: 'الأرباح والخسائر',
      warning: profitLoss.isCostComplete
          ? null
          : costs == null
              ? 'تفصيل التكلفة غير متاح في استجابة الخادم.'
              : 'تكلفة المبيعات غير مكتملة؛ صافي الربح مبني على التكلفة المثبتة فقط.',
      values: [
        ('الإيرادات', profitLoss.revenue),
        if (costs != null) ...[
          ('القماش', costs.fabric),
          ('الخياطة', costs.sewing),
          ('المستهلكات', costs.consumables),
          ('الكي والتغليف', costs.ironingAndPackaging),
          ('التشغيل الثابت', costs.fixedOperating),
          ('تكلفة الجاهز المصنّع المبيع، غير مفصّلة', costs.localReadyMade),
          ('تكلفة المنتجات المستوردة المباعة', costs.importedReadyMade),
          if (costs.other != 0) ('تكاليف مبيعات أخرى مثبتة', costs.other),
        ],
        ('إجمالي تكلفة المبيعات', profitLoss.costOfGoodsSold),
        ('إجمالي الربح', profitLoss.grossProfit),
        if (profitLoss.otherExpenses case final otherExpenses?)
          ('المصروفات الأخرى', otherExpenses)
        else
          ('المصروفات', profitLoss.expenses),
        ('صافي الربح', profitLoss.netProfit),
      ],
    );
  }
}

class _FinancialValueList extends StatelessWidget {
  const _FinancialValueList(
      {required this.title, required this.values, this.warning});
  final String title;
  final List<(String, double)> values;
  final String? warning;

  @override
  Widget build(BuildContext context) => ListView(
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (warning case final message?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.info_outline,
                    color: Theme.of(context).colorScheme.error),
                const SizedBox(width: 8),
                Expanded(child: Text(message)),
              ]),
            ),
          ...values.map((entry) => Card(
                child: ListTile(
                  title: Text(entry.$1),
                  trailing: Text(_money.format(entry.$2),
                      style: Theme.of(context).textTheme.titleMedium),
                ),
              )),
        ],
      );
}

class _AdvancedReportsTab extends StatelessWidget {
  const _AdvancedReportsTab();
  @override
  Widget build(BuildContext context) => ListView(children: const [
        _UnavailableReport(
            title: 'الملخص المالي',
            message: 'لا توجد خدمة تقرير فعلية لهذا التقرير في النظام الحالي.'),
        _UnavailableReport(
            title: 'تقييم المخزون',
            message: 'لا توجد خدمة تقرير فعلية لهذا التقرير في النظام الحالي.'),
        _UnavailableReport(
            title: 'تكلفة الإنتاج',
            message: 'لا توجد خدمة تقرير فعلية لهذا التقرير في النظام الحالي.'),
        _UnavailableReport(
            title: 'الذمم الدائنة',
            message: 'لا توجد خدمة تقرير فعلية لهذا التقرير في النظام الحالي.'),
        _UnavailableReport(
            title: 'ملخص الرواتب',
            message: 'لا توجد خدمة تقرير فعلية لهذا التقرير في النظام الحالي.'),
      ]);
}

class _UnavailableReport extends StatelessWidget {
  const _UnavailableReport({required this.title, required this.message});
  final String title;
  final String message;
  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.description_outlined),
        title: Text(title),
        subtitle: Text(message),
        trailing: const Chip(label: Text('غير متاح حالياً')),
      );
}

class FinancialTransactionsScreen extends StatefulWidget {
  const FinancialTransactionsScreen({this.embedded = false, super.key});
  final bool embedded;
  @override
  State<FinancialTransactionsScreen> createState() =>
      _FinancialTransactionsScreenState();
}

class _FinancialTransactionsScreenState
    extends State<FinancialTransactionsScreen> {
  final repository = FinanceRepository();
  final search = TextEditingController();
  late Future<List<FinancialTransaction>> future;
  String? type;
  DateTime? from;
  DateTime? to;
  @override
  void initState() {
    super.initState();
    future = repository.getTransactions();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void reload() => setState(() => future = repository.getTransactions());
  @override
  Widget build(BuildContext context) => _Page(
      title: 'الحركات المالية',
      onRefresh: reload,
      embedded: widget.embedded,
      child: FutureBuilder<List<FinancialTransaction>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorPanel(onRetry: reload);
            final all = snapshot.data!;
            final types = all
                .map((item) => item.transactionType)
                .toSet()
                .toList()
              ..sort();
            final query = search.text.trim().toLowerCase();
            final items = all
                .where((item) =>
                    (type == null || item.transactionType == type) &&
                    (from == null || !item.createdAt.isBefore(from!)) &&
                    (to == null ||
                        item.createdAt
                            .isBefore(to!.add(const Duration(days: 1)))) &&
                    (query.isEmpty ||
                        item.referenceNumber.toLowerCase().contains(query) ||
                        item.transactionType.toLowerCase().contains(query) ||
                        (item.description?.toLowerCase().contains(query) ??
                            false)))
                .toList();
            return Column(children: [
              Wrap(spacing: 10, runSpacing: 10, children: [
                SizedBox(
                    width: 260,
                    child: TextField(
                        controller: search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                            filled: true,
                            fillColor:
                                Theme.of(context).brightness == Brightness.light
                                    ? const Color(0xFFFFFFFF)
                                    : null,
                            prefixIcon: const Icon(Icons.search),
                            labelText: 'بحث بالمرجع أو الوصف',
                            labelStyle: TextStyle(
                              color: Theme.of(context).brightness ==
                                      Brightness.light
                                  ? const Color(0xFF475569)
                                  : null,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color: Theme.of(context).brightness ==
                                        Brightness.light
                                    ? const Color(0xFFCBD5E1)
                                    : const Color(0xFF2B6865),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color: Theme.of(context).brightness ==
                                        Brightness.light
                                    ? const Color(0xFF168F86)
                                    : const Color(0xFF02E1B4),
                                width: 1.5,
                              ),
                            ),
                            border: const OutlineInputBorder()))),
                SizedBox(
                    width: 210,
                    child: DropdownButtonFormField<String>(
                        initialValue: type,
                        decoration: InputDecoration(
                            filled: true,
                            fillColor:
                                Theme.of(context).brightness == Brightness.light
                                    ? const Color(0xFFFFFFFF)
                                    : null,
                            labelText: 'نوع الحركة',
                            labelStyle: TextStyle(
                              color: Theme.of(context).brightness ==
                                      Brightness.light
                                  ? const Color(0xFF475569)
                                  : null,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color: Theme.of(context).brightness ==
                                        Brightness.light
                                    ? const Color(0xFFCBD5E1)
                                    : const Color(0xFF2B6865),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: BorderSide(
                                color: Theme.of(context).brightness ==
                                        Brightness.light
                                    ? const Color(0xFF168F86)
                                    : const Color(0xFF02E1B4),
                                width: 1.5,
                              ),
                            ),
                            border: const OutlineInputBorder()),
                        items: [
                          const DropdownMenuItem(
                              value: null, child: Text('كل الأنواع')),
                          ...types.map((value) => DropdownMenuItem(
                              value: value,
                              child:
                                  Text(FinanceUiText.transactionType(value))))
                        ],
                        onChanged: (value) => setState(() => type = value))),
                _DateFilter(
                    label: 'من تاريخ',
                    value: from,
                    onChanged: (value) => setState(() => from = value)),
                _DateFilter(
                    label: 'إلى تاريخ',
                    value: to,
                    onChanged: (value) => setState(() => to = value))
              ]),
              const SizedBox(height: 12),
              Expanded(
                  child: _TransactionList(
                      items: items, empty: 'لا توجد حركات مطابقة.'))
            ]);
          }));
}

class JournalEntriesScreen extends StatefulWidget {
  const JournalEntriesScreen({this.embedded = false, super.key});
  final bool embedded;
  @override
  State<JournalEntriesScreen> createState() => _JournalEntriesScreenState();
}

class _JournalEntriesScreenState extends State<JournalEntriesScreen> {
  final repository = FinanceRepository();
  late Future<List<JournalEntry>> future;
  @override
  void initState() {
    super.initState();
    future = load();
  }

  Future<List<JournalEntry>> load() => repository.getJournalEntries();
  void reload() => setState(() => future = load());
  @override
  Widget build(BuildContext context) => _Page(
        title: 'القيود اليومية',
        onRefresh: reload,
        embedded: widget.embedded,
        child: FutureBuilder<List<JournalEntry>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorPanel(onRetry: reload);
            final items = snapshot.data!;
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Tooltip(
                        message:
                            'إنشاء القيود غير مدعوم لأن خدمة المالية الحالية للقراءة فقط.',
                        child: FilledButton.icon(
                            onPressed: null,
                            icon: const Icon(Icons.add),
                            label: const Text('إنشاء قيد'))),
                    const SizedBox(width: 12),
                    const Expanded(
                        child: Text('اضغط على أي قيد لعرض تفاصيله وأسطره.')),
                  ]),
                  const SizedBox(height: 10),
                  Expanded(
                      child: _Table(
                    columns: const [
                      'المرجع',
                      'التاريخ',
                      'الوصف',
                      'إجمالي المدين',
                      'إجمالي الدائن'
                    ],
                    rows: items
                        .map((item) => [
                              item.referenceNumber,
                              _date.format(item.entryDate),
                              FinanceUiText.description(item.description),
                              _money.format(item.totalDebit),
                              _money.format(item.totalCredit)
                            ])
                        .toList(),
                    empty: 'لا توجد قيود مسجلة.',
                    onRowTap: (index) => AppNavigation.push(
                        context,
                        (_) => JournalEntryDetailsScreen(
                            entryId: items[index].id)),
                  )),
                ]);
          },
        ),
      );
}

class JournalEntryDetailsScreen extends StatefulWidget {
  const JournalEntryDetailsScreen({required this.entryId, super.key});
  final int entryId;
  @override
  State<JournalEntryDetailsScreen> createState() =>
      _JournalEntryDetailsScreenState();
}

class _JournalEntryDetailsScreenState extends State<JournalEntryDetailsScreen> {
  final repository = FinanceRepository();
  late Future<(JournalEntry, List<JournalEntryLine>, List<LedgerAccount>)>
      future;
  @override
  void initState() {
    super.initState();
    future = load();
  }

  Future<(JournalEntry, List<JournalEntryLine>, List<LedgerAccount>)>
      load() async {
    final result = await Future.wait([
      repository.getJournalEntry(widget.entryId),
      repository.getJournalEntryLines(widget.entryId),
      repository.getLedgerAccounts()
    ]);
    return (
      result[0] as JournalEntry,
      result[1] as List<JournalEntryLine>,
      result[2] as List<LedgerAccount>
    );
  }

  void reload() => setState(() => future = load());
  @override
  Widget build(BuildContext context) => _Page(
      title: 'تفاصيل القيد',
      onRefresh: reload,
      child: FutureBuilder(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorPanel(onRetry: reload);
            final (entry, lines, accounts) = snapshot.data!;
            final names = {
              for (final account in accounts)
                account.id: FinanceUiText.accountName(
                    account.accountCode, account.accountName)
            };
            final debit =
                lines.fold<double>(0, (sum, line) => sum + line.debitAmount);
            final credit =
                lines.fold<double>(0, (sum, line) => sum + line.creditAmount);
            final balanced = (debit - credit).abs() < 0.005;
            final statusColor = balanced
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.error;
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Wrap(spacing: 28, runSpacing: 8, children: [
                            Text('المرجع: ${entry.referenceNumber}'),
                            Text(
                                'تاريخ القيد: ${_date.format(entry.entryDate)}'),
                            Text('إجمالي المدين: ${_money.format(debit)}'),
                            Text('إجمالي الدائن: ${_money.format(credit)}'),
                            Chip(
                                avatar: Icon(
                                    balanced
                                        ? Icons.check_circle
                                        : Icons.warning_amber,
                                    color: statusColor),
                                label: Text(balanced
                                    ? 'القيد متوازن'
                                    : 'القيد غير متوازن'))
                          ]))),
                  const SizedBox(height: 10),
                  Expanded(
                      child: _Table(
                          columns: const [
                        'الحساب',
                        'المدين',
                        'الدائن',
                        'الوصف'
                      ],
                          rows: lines
                              .map((line) => [
                                    names[line.ledgerAccountId] ??
                                        'حساب ${line.ledgerAccountId}',
                                    _money.format(line.debitAmount),
                                    _money.format(line.creditAmount),
                                    FinanceUiText.description(line.description)
                                  ])
                              .toList(),
                          empty: 'لا توجد أسطر لهذا القيد.'))
                ]);
          }));
}

class LedgerAccountsScreen extends StatefulWidget {
  const LedgerAccountsScreen({this.embedded = false, super.key});
  final bool embedded;
  @override
  State<LedgerAccountsScreen> createState() => _LedgerAccountsScreenState();
}

class _LedgerAccountsScreenState extends State<LedgerAccountsScreen> {
  final repository = FinanceRepository();
  late Future<List<LedgerAccount>> future;
  int? selectedIndex;

  @override
  void initState() {
    super.initState();
    future = load();
  }

  Future<List<LedgerAccount>> load() => repository.getLedgerAccounts();

  void reload() => setState(() => future = load());

  void selectAccount(int index) {
    setState(() => selectedIndex = index);
  }

  @override
  Widget build(BuildContext context) => _Page(
        title: 'دليل الحسابات',
        onRefresh: reload,
        embedded: widget.embedded,
        child: FutureBuilder<List<LedgerAccount>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorPanel(onRetry: reload);
            final items = snapshot.data ?? const <LedgerAccount>[];
            final selectedAccount = selectedIndex == null ||
                    selectedIndex! < 0 ||
                    selectedIndex! >= items.length
                ? null
                : items[selectedIndex!];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _LedgerActions(
                  selectedAccount: selectedAccount,
                  onEdit: selectedAccount == null
                      ? null
                      : () => AppNavigation.push(
                            context,
                            (_) => LedgerAccountDetailsScreen(
                              accountId: selectedAccount.id,
                            ),
                          ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: _Table(
                    columns: const [
                      'رمز الحساب',
                      'اسم الحساب',
                      'نوع الحساب',
                      'الحالة'
                    ],
                    rows: items
                        .map((item) => [
                              item.accountCode,
                              FinanceUiText.accountName(
                                  item.accountCode, item.accountName),
                              FinanceUiText.accountType(item.accountType),
                              item.isActive ? 'نشط' : 'غير نشط'
                            ])
                        .toList(),
                    empty: 'لا توجد حسابات في الدليل.',
                    onRowTap: (index) {
                      selectAccount(index);
                      AppNavigation.push(
                        context,
                        (_) => LedgerAccountDetailsScreen(
                            accountId: items[index].id),
                      );
                    },
                    selectedIndex: selectedIndex,
                  ),
                ),
              ],
            );
          },
        ),
      );
}

class LedgerAccountDetailsScreen extends StatefulWidget {
  const LedgerAccountDetailsScreen({required this.accountId, super.key});
  final int accountId;

  @override
  State<LedgerAccountDetailsScreen> createState() =>
      _LedgerAccountDetailsScreenState();
}

class _LedgerAccountDetailsScreenState
    extends State<LedgerAccountDetailsScreen> {
  final repository = FinanceRepository();
  late Future<(LedgerAccount, List<JournalEntryLine>)> future;

  @override
  void initState() {
    super.initState();
    future = load();
  }

  Future<(LedgerAccount, List<JournalEntryLine>)> load() async {
    final account = await repository.getLedgerAccount(widget.accountId);
    final lines = await repository.getLedgerAccountLines(widget.accountId);
    return (account, lines);
  }

  void reload() => setState(() => future = load());

  @override
  Widget build(BuildContext context) => _Page(
        title: 'تفاصيل الحساب',
        onRefresh: reload,
        child: FutureBuilder<(LedgerAccount, List<JournalEntryLine>)>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorPanel(onRetry: reload);
            final (account, lines) = snapshot.data!;
            final debit =
                lines.fold<double>(0, (sum, line) => sum + line.debitAmount);
            final credit =
                lines.fold<double>(0, (sum, line) => sum + line.creditAmount);
            final accountType = account.accountType.trim().toLowerCase();
            final normalBalance =
                accountType == 'asset' || accountType == 'expense'
                    ? debit - credit
                    : credit - debit;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 22,
                      runSpacing: 10,
                      children: [
                        Text('رمز الحساب: ${account.accountCode}'),
                        Text(
                          'اسم الحساب: ${FinanceUiText.accountName(account.accountCode, account.accountName)}',
                          softWrap: true,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 2,
                        ),
                        Text(
                            'نوع الحساب: ${FinanceUiText.accountType(account.accountType)}'),
                        Text('إجمالي المدين: ${_money.format(debit)}'),
                        Text('إجمالي الدائن: ${_money.format(credit)}'),
                        Text('الرصيد الحالي: ${_money.format(normalBalance)}'),
                        Text('الحالة: ${account.isActive ? 'نشط' : 'غير نشط'}'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _Table(
                    columns: const ['رقم القيد', 'مدين', 'دائن', 'الوصف'],
                    rows: lines
                        .map((line) => [
                              '${line.journalEntryId}',
                              _money.format(line.debitAmount),
                              _money.format(line.creditAmount),
                              FinanceUiText.description(line.description),
                            ])
                        .toList(),
                    empty: 'لا توجد حركات مسجلة لهذا الحساب.',
                  ),
                ),
              ],
            );
          },
        ),
      );
}

class CashAccountsScreen extends StatefulWidget {
  const CashAccountsScreen({this.embedded = false, this.auth, super.key});
  final bool embedded;
  final AuthState? auth;
  @override
  State<CashAccountsScreen> createState() => _CashAccountsScreenState();
}

class _CashAccountsScreenState extends State<CashAccountsScreen> {
  late Future<(List<CashAccount>, List<CashMovement>, CashReconciliation)>
      future;
  late final FinanceRepository repository;
  bool get _canFundCapital {
    final role = (_auth.user?.role ?? '').trim().toLowerCase();
    return role == 'admin' || role == 'system administrator';
  }

  AuthState get _auth => widget.auth ?? AuthState.instance;
  @override
  void initState() {
    super.initState();
    repository = FinanceRepository(auth: _auth);
    future = load();
  }

  Future<(List<CashAccount>, List<CashMovement>, CashReconciliation)>
      load() async {
    final result = await Future.wait([
      repository.getCashAccounts(),
      repository.getCashMovements(),
      repository.getCashReconciliation()
    ]);
    return (
      result[0] as List<CashAccount>,
      result[1] as List<CashMovement>,
      result[2] as CashReconciliation
    );
  }

  void reload() => setState(() => future = load());

  Future<void> _showCapitalFundingDialog(List<CashAccount> accounts) async {
    final eligible = accounts
        .where((account) =>
            account.isActive &&
            account.isReceiptEnabled &&
            (account.currencyCode ?? '').trim().toUpperCase() == 'YER')
        .toList();
    if (eligible.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('لا يوجد صندوق مؤهل لاستلام تمويل رأس المال.')),
      );
      return;
    }

    int? selectedCashAccountId = eligible.first.id;
    var fundingDate = DateTime.now();
    var submitting = false;
    final amountController = TextEditingController();
    final referenceController = TextEditingController(
      text: 'CAP-${DateTime.now().millisecondsSinceEpoch}',
    );
    final notesController = TextEditingController();

    final result = await showDialog<CashCapitalFundingResult>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('تمويل الصندوق'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: selectedCashAccountId,
                    decoration:
                        const InputDecoration(labelText: 'الصندوق المستلم'),
                    items: eligible
                        .map((account) => DropdownMenuItem<int>(
                              value: account.id,
                              child: Text(account.accountName),
                            ))
                        .toList(),
                    onChanged: submitting
                        ? null
                        : (value) => setDialogState(
                              () => selectedCashAccountId = value,
                            ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountController,
                    enabled: !submitting,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'مبلغ التمويل',
                      suffixText: 'YER',
                    ),
                  ),
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('تاريخ التمويل'),
                    subtitle: Text(_date.format(fundingDate)),
                    trailing: const Icon(Icons.calendar_today_outlined),
                    onTap: submitting
                        ? null
                        : () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: fundingDate,
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              setDialogState(() => fundingDate = picked);
                            }
                          },
                  ),
                  TextField(
                    controller: referenceController,
                    enabled: !submitting,
                    decoration:
                        const InputDecoration(labelText: 'مرجع العملية'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesController,
                    enabled: !submitting,
                    minLines: 2,
                    maxLines: 3,
                    decoration:
                        const InputDecoration(labelText: 'ملاحظات اختيارية'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed:
                  submitting ? null : () => Navigator.of(dialogContext).pop(),
              child: const Text('إلغاء'),
            ),
            ElevatedButton.icon(
              onPressed: submitting
                  ? null
                  : () async {
                      final amount = double.tryParse(
                            amountController.text.trim().replaceAll(',', ''),
                          ) ??
                          0;
                      final reference = referenceController.text.trim();
                      if (selectedCashAccountId == null) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          const SnackBar(
                              content: Text('اختر الصندوق المستلم.')),
                        );
                        return;
                      }
                      if (amount <= 0) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          const SnackBar(
                              content: Text('يجب أن يكون المبلغ أكبر من صفر.')),
                        );
                        return;
                      }
                      if (reference.isEmpty) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          const SnackBar(content: Text('مرجع العملية مطلوب.')),
                        );
                        return;
                      }

                      setDialogState(() => submitting = true);
                      try {
                        final response = await repository.fundCashCapital(
                          cashAccountId: selectedCashAccountId!,
                          amount: amount,
                          fundingDate: fundingDate,
                          referenceNumber: reference,
                          notes: notesController.text.trim().isEmpty
                              ? null
                              : notesController.text.trim(),
                          sourceOperationId: const Uuid().v4(),
                        );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(response);
                        }
                      } catch (error) {
                        if (dialogContext.mounted) {
                          setDialogState(() => submitting = false);
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                                content: Text('تعذر تمويل الصندوق: $error')),
                          );
                        }
                      }
                    },
              icon: submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_card_outlined),
              label: const Text('تمويل الصندوق'),
            ),
          ],
        ),
      ),
    );

    amountController.dispose();
    referenceController.dispose();
    notesController.dispose();

    if (result != null && mounted) {
      reload();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          'تم تمويل الصندوق بمبلغ ${_money.format(result.amount)} YER. الرصيد التشغيلي الجديد: ${_money.format(result.operationalCashBalanceAfter)} YER.',
        ),
      ));
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
      title: 'النقدية',
      onRefresh: reload,
      embedded: widget.embedded,
      child: FutureBuilder<
              (List<CashAccount>, List<CashMovement>, CashReconciliation)>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return _ErrorPanel(onRetry: reload);
            final (accounts, movements, reconciliation) = snapshot.data!;
            return DefaultTabController(
                length: 3,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const TabBar(tabs: [
                        Tab(text: 'الصندوق'),
                        Tab(text: 'الحسابات النقدية'),
                        Tab(text: 'الحركات والتسويات')
                      ]),
                      const SizedBox(height: 8),
                      Expanded(
                          child: TabBarView(children: [
                        _CashSummary(
                            accounts: accounts,
                            reconciliation: reconciliation,
                            canFundCapital: _canFundCapital,
                            onFundCapital: () =>
                                _showCapitalFundingDialog(accounts)),
                        _CashAccountsList(accounts: accounts),
                        _CashMovementsList(items: movements),
                      ])),
                    ]));
          }));
}

class _FixedAssetsTab extends StatefulWidget {
  const _FixedAssetsTab();

  @override
  State<_FixedAssetsTab> createState() => _FixedAssetsTabState();
}

class _FixedAssetsTabState extends State<_FixedAssetsTab> {
  final repository = FinanceRepository();
  late Future<List<FixedAsset>> future;

  @override
  void initState() {
    super.initState();
    future = repository.getFixedAssets();
  }

  void reload() => setState(() => future = repository.getFixedAssets());

  @override
  Widget build(BuildContext context) => _Page(
        title: 'الأصول الثابتة',
        onRefresh: reload,
        embedded: true,
        child: FutureBuilder<List<FixedAsset>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              final error = snapshot.error;
              final status =
                  error is FinanceApiException ? error.statusCode : null;
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 42),
                    const SizedBox(height: 10),
                    Text(status == null
                        ? 'تعذر تحميل الأصول الثابتة.'
                        : 'تعذر تحميل الأصول الثابتة. HTTP $status'),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: reload,
                      icon: const Icon(Icons.refresh),
                      label: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              );
            }

            final assets = snapshot.data ?? const <FixedAsset>[];
            if (assets.isEmpty) {
              return const Center(child: Text('لا توجد أصول ثابتة مسجلة بعد.'));
            }
            return ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: assets
                  .map((asset) => Card(
                        child: ListTile(
                          title: Text(asset.assetName),
                          subtitle: Text(
                            'التصنيف: ${asset.category}\nالمورد: ${asset.supplierName}\nفاتورة: ${asset.invoiceNumber}\nالحالة: ${asset.status == 'Active' ? 'نشط' : 'معكوس'}',
                          ),
                          isThreeLine: true,
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(_money.format(asset.originalValue)),
                              Text(_date
                                  .format(asset.acquisitionDate.toLocal())),
                            ],
                          ),
                        ),
                      ))
                  .toList(growable: false),
            );
          },
        ),
      );
}

class _CashSummary extends StatelessWidget {
  const _CashSummary({
    required this.accounts,
    required this.reconciliation,
    required this.canFundCapital,
    required this.onFundCapital,
  });
  final List<CashAccount> accounts;
  final CashReconciliation reconciliation;
  final bool canFundCapital;
  final VoidCallback onFundCapital;
  @override
  Widget build(BuildContext context) {
    final historicalSnapshot = accounts.fold<double>(
        0, (sum, account) => sum + account.historicalSnapshotBalance);
    return ListView(padding: const EdgeInsets.only(bottom: 12), children: [
      _SectionHeading(
          title: 'الصندوق',
          description: 'رصيد مشتق من حركات النقد الرسمية منذ بداية التشغيل.'),
      if (canFundCapital)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ElevatedButton.icon(
            onPressed: onFundCapital,
            icon: const Icon(Icons.add_card_outlined),
            label: const Text('تمويل الصندوق'),
          ),
        ),
      _CashValueRow(
          label: 'إجمالي الرصيد المشتق',
          value: _money.format(reconciliation.cashMovementsBalance)),
      _CashValueRow(
          label: 'بداية التشغيل',
          value: _date.format(reconciliation.cutoverUtc.toLocal())),
      _CashValueRow(label: 'نطاق المطابقة', value: reconciliation.status),
      _CashValueRow(
          label: 'الحسابات المهيأة للاستلام',
          value:
              '${accounts.where((account) => account.isReceiptEnabled).length}'),
      _CashValueRow(label: 'إجمالي الحسابات', value: '${accounts.length}'),
      _CashValueRow(
          label: 'رصيد دفتر الأستاذ العام',
          value: _money.format(reconciliation.generalLedgerCashBalance)),
      _CashValueRow(
          label: 'فرق المطابقة النقدية',
          value: _money.format(reconciliation.difference)),
      _CashValueRow(
          label: 'Snapshot تاريخي غير تشغيلي',
          value: _money.format(historicalSnapshot)),
      if (!reconciliation.isReconciled)
        Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: const ListTile(
                leading: Icon(Icons.warning_amber_outlined),
                title: Text('يوجد فرق ضمن نطاق Go-Live'),
                subtitle: Text(
                    'تُراجع الحركات الرسمية وقيود أحداثها فقط؛ لا يدخل Snapshot التاريخي في المطابقة.'))),
    ]);
  }
}

class _CashAccountsList extends StatelessWidget {
  const _CashAccountsList({required this.accounts});
  final List<CashAccount> accounts;
  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.only(bottom: 12), children: [
        _SectionHeading(
            title: 'الحسابات النقدية',
            description: 'الرصيد المعروض مشتق من الحركات الرسمية فقط.'),
        ...accounts.map((account) => _CashListRow(
            title: FinanceUiText.label(account.accountName, 'حساب نقدي'),
            subtitle: account.isReceiptEnabled
                ? 'مهيأ لاستلام ${account.currencyCode ?? ''}'
                : 'غير مهيأ للاستلام',
            value: _money.format(account.derivedBalance))),
      ]);
}

class _CashMovementsList extends StatelessWidget {
  const _CashMovementsList({required this.items});
  final List<CashMovement> items;
  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          const _SectionHeading(
              title: 'الحركات الرسمية',
              description: 'حركات CashMovements المرتبطة بالأحداث المحاسبية.'),
          if (items.isEmpty)
            const ListTile(
                title: Text('لا توجد حركات نقدية رسمية ضمن نطاق Go-Live.')),
          ...items.map((item) => _CashListRow(
              title: item.cashAccountName,
              subtitle:
                  '${item.cashDirection == 1 ? 'إيداع نقدي' : 'صرف نقدي'} - ${_date.format(item.occurredAt.toLocal())}',
              value: _money.format(
                  item.cashDirection == 1 ? item.amount : -item.amount))),
        ],
      );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.description});
  final String title;
  final String description;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(description, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
}

class _CashValueRow extends StatelessWidget {
  const _CashValueRow({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) =>
      _CashListRow(title: label, value: value);
}

class _CashListRow extends StatelessWidget {
  const _CashListRow({required this.title, required this.value, this.subtitle});
  final String title;
  final String value;
  final String? subtitle;
  @override
  Widget build(BuildContext context) => Card(
      child: ListTile(
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle!),
          trailing: Text(value,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold))));
}

class _TransactionList extends StatelessWidget {
  const _TransactionList({required this.items, required this.empty});
  final List<FinancialTransaction> items;
  final String empty;
  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return Center(child: Text(empty));
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 4),
      itemBuilder: (context, index) {
        final item = items[index];
        return Card(
            child: ListTile(
          leading: const Icon(Icons.swap_horiz_outlined),
          title: Text(item.referenceNumber,
              maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
              '${FinanceUiText.transactionType(item.transactionType)} • ${_date.format(item.createdAt)}${item.description == null ? '' : ' • ${FinanceUiText.description(item.description)}'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis),
          trailing: Text(_money.format(item.amount),
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
              textAlign: TextAlign.end),
        ));
      },
    );
  }
}

class CustomerLedgerScreen extends StatefulWidget {
  const CustomerLedgerScreen({this.embedded = false, super.key});
  final bool embedded;
  @override
  State<CustomerLedgerScreen> createState() => _CustomerLedgerScreenState();
}

class _CustomerLedgerScreenState extends State<CustomerLedgerScreen> {
  final customerApi = CustomerApi();
  final repository = FinanceRepository();
  final search = TextEditingController();
  final filter = TextEditingController();
  Timer? searchTimer;
  List<Map<String, dynamic>> suggestions = const [];
  Map<String, dynamic>? selectedCustomer;
  Future<List<CustomerLedgerEntry>>? future;
  Object? searchError;
  bool searching = false;
  int searchVersion = 0;

  @override
  void dispose() {
    searchTimer?.cancel();
    customerApi.cancelSearch();
    search.dispose();
    filter.dispose();
    super.dispose();
  }

  void onSearchChanged(String value) {
    searchTimer?.cancel();
    final version = ++searchVersion;
    final term = value.trim();
    setState(() {
      suggestions = const [];
      searchError = null;
      searching = term.length >= 2;
      if (term.isEmpty) {
        selectedCustomer = null;
        future = null;
      }
    });
    if (term.length < 2) return;
    searchTimer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final results = await customerApi.search(term);
        if (!mounted || version != searchVersion) return;
        setState(() {
          suggestions = results.take(8).toList();
          searching = false;
        });
      } catch (error) {
        if (!mounted || version != searchVersion) return;
        setState(() {
          searchError = error;
          searching = false;
        });
      }
    });
  }

  void selectCustomer(Map<String, dynamic> customer) {
    searchTimer?.cancel();
    searchVersion++;
    final customerId = int.tryParse('${customer['customerId']}');
    if (customerId == null || customerId <= 0) return;
    final name = customer['customerName']?.toString().trim();
    final code = customer['customerCode']?.toString().trim();
    search.text = (name == null || name.isEmpty) ? (code ?? '') : name;
    setState(() {
      selectedCustomer = customer;
      suggestions = const [];
      searchError = null;
      searching = false;
      future = repository.getCustomerLedger(customerId);
    });
  }

  void clearSelection() {
    searchTimer?.cancel();
    searchVersion++;
    search.clear();
    setState(() {
      selectedCustomer = null;
      suggestions = const [];
      future = null;
      searchError = null;
    });
  }

  void reload() {
    final customerId = int.tryParse('${selectedCustomer?['customerId']}');
    if (customerId != null && customerId > 0) {
      setState(() => future = repository.getCustomerLedger(customerId));
    }
  }

  @override
  Widget build(BuildContext context) => _Page(
      title: 'أستاذ العميل',
      onRefresh: reload,
      embedded: widget.embedded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('اختيار العميل', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        TextField(
            controller: search,
            onChanged: onSearchChanged,
            onSubmitted: onSearchChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
                filled: true,
                fillColor: Theme.of(context).brightness == Brightness.light
                    ? const Color(0xFFFFFFFF)
                    : null,
                labelText: 'ابحث بكود العميل أو الاسم أو رقم الهاتف',
                labelStyle: TextStyle(
                  color: Theme.of(context).brightness == Brightness.light
                      ? const Color(0xFF475569)
                      : null,
                ),
                prefixIcon: const Icon(Icons.person_search_outlined),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: Theme.of(context).brightness == Brightness.light
                        ? const Color(0xFFCBD5E1)
                        : const Color(0xFF2B6865),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderSide: BorderSide(
                    color: Theme.of(context).brightness == Brightness.light
                        ? const Color(0xFF168F86)
                        : const Color(0xFF02E1B4),
                    width: 1.5,
                  ),
                ),
                suffixIcon: searching
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2)))
                    : search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'مسح اختيار العميل',
                            onPressed: clearSelection,
                            icon: const Icon(Icons.clear)))),
        if (searchError != null)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('تعذر البحث عن العميل. حاول مرة أخرى.',
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.error))),
        if (suggestions.isNotEmpty) ...[
          const SizedBox(height: 6),
          _CustomerSuggestionList(
              items: suggestions, onSelected: selectCustomer),
        ],
        if (selectedCustomer != null) ...[
          const SizedBox(height: 12),
          _SelectedCustomerPanel(
              customer: selectedCustomer!, onClear: clearSelection),
        ],
        const SizedBox(height: 12),
        Expanded(
            child: future == null
                ? const Center(
                    child: Text('ابحث عن العميل ثم اختره لعرض الأستاذ.'))
                : FutureBuilder<List<CustomerLedgerEntry>>(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return _ErrorPanel(onRetry: reload);
                      }
                      final query = filter.text.trim().toLowerCase();
                      final rows =
                          (snapshot.data ?? const <CustomerLedgerEntry>[])
                              .where((item) =>
                                  query.isEmpty ||
                                  item.referenceNumber
                                      .toLowerCase()
                                      .contains(query) ||
                                  _money
                                      .format(item.balanceAfterTransaction)
                                      .contains(query))
                              .toList();
                      final debit = rows.fold<double>(
                          0, (sum, item) => sum + item.debitAmount);
                      final credit = rows.fold<double>(
                          0, (sum, item) => sum + item.creditAmount);
                      final balance = rows.isEmpty
                          ? 0.0
                          : rows.first.balanceAfterTransaction;
                      return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(spacing: 16, runSpacing: 8, children: [
                              Text('إجمالي المدين: ${_money.format(debit)}'),
                              Text('إجمالي الدائن: ${_money.format(credit)}'),
                              Text('الرصيد الحالي: ${_money.format(balance)}'),
                              Text('عدد العمليات: ${rows.length}')
                            ]),
                            const SizedBox(height: 8),
                            TextField(
                                controller: filter,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                    prefixIcon: Icon(Icons.filter_alt_outlined),
                                    labelText:
                                        'تصفية الأستاذ بالمرجع أو الرصيد')),
                            const SizedBox(height: 8),
                            Expanded(
                                child: _Table(
                                    columns: const [
                                  'المرجع',
                                  'مدين',
                                  'دائن',
                                  'الرصيد',
                                  'التاريخ'
                                ],
                                    rows: rows
                                        .map((item) => [
                                              item.referenceNumber,
                                              _money.format(item.debitAmount),
                                              _money.format(item.creditAmount),
                                              _money.format(
                                                  item.balanceAfterTransaction),
                                              _date.format(item.createdAt)
                                            ])
                                        .toList(),
                                    empty: 'لا توجد حركات مطابقة لهذا العميل.'))
                          ]);
                    })),
      ]));
}

class _CustomerSuggestionList extends StatelessWidget {
  const _CustomerSuggestionList(
      {required this.items, required this.onSelected});
  final List<Map<String, dynamic>> items;
  final ValueChanged<Map<String, dynamic>> onSelected;
  @override
  Widget build(BuildContext context) => Card(
      child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240),
          child: ListView.separated(
              shrinkWrap: true,
              itemCount: items.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final customer = items[index];
                final code = customer['customerCode']?.toString() ?? '-';
                final name = customer['customerName']?.toString() ?? 'عميل';
                final phone = customer['phoneNumber']?.toString() ?? '';
                return ListTile(
                    dense: true,
                    leading: const Icon(Icons.person_outline),
                    title: Text('$code  $name'),
                    subtitle: phone.isEmpty
                        ? null
                        : Text(CustomerPhonePrivacy.maskForDisplay(phone)),
                    onTap: () => onSelected(customer));
              })));
}

class _SelectedCustomerPanel extends StatelessWidget {
  const _SelectedCustomerPanel({required this.customer, required this.onClear});
  final Map<String, dynamic> customer;
  final VoidCallback onClear;
  @override
  Widget build(BuildContext context) {
    final code = customer['customerCode']?.toString() ?? '-';
    final name = customer['customerName']?.toString() ?? 'عميل';
    final phone = customer['phoneNumber']?.toString() ?? '-';
    return Card(
        child: ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: Text(name),
            subtitle: Text(
              'الكود: $code  |  الهاتف: ${CustomerPhonePrivacy.maskForDisplay(phone)}',
            ),
            trailing: IconButton(
                tooltip: 'مسح الاختيار',
                onPressed: onClear,
                icon: const Icon(Icons.clear))));
  }
}

class SupplierLedgerScreen extends StatelessWidget {
  const SupplierLedgerScreen({
    super.key,
    this.supplierId,
    this.embedded = false,
    this.autoLoad = true,
  });
  final int? supplierId;
  final bool embedded;
  final bool autoLoad;
  @override
  Widget build(BuildContext context) {
    final load = supplierId == null
        ? FinanceRepository().getSupplierLedger
        : (int _) =>
            FinanceRepository().getSupplierLedgerBySupplierId(supplierId!);
    return _LedgerLookup<SupplierLedgerEntry>(
        title: supplierId == null
            ? 'كشف حساب المورد'
            : 'كشف حساب المورد #$supplierId',
        partyLabel: 'رقم المورد',
        embedded: embedded,
        autoLoad: autoLoad && supplierId != null,
        initialValue: supplierId?.toString(),
        load: load,
        row: (item) => [
              item.referenceNumber,
              _money.format(item.debitAmount),
              _money.format(item.creditAmount),
              _money.format(item.balanceAfterTransaction),
              _date.format(item.createdAt)
            ]);
  }
}

class _LedgerActions extends StatelessWidget {
  const _LedgerActions({this.selectedAccount, this.onEdit});
  final LedgerAccount? selectedAccount;
  final VoidCallback? onEdit;
  static const reason =
      'إضافة الحسابات وتعديلها غير مدعومتين لأن خدمة المالية الحالية للقراءة فقط.';
  @override
  Widget build(BuildContext context) {
    final account = selectedAccount;
    final selectionText = account == null
        ? 'التحديث متاح من زر التحديث أعلى القائمة.'
        : 'الحساب المحدد: ${account.accountCode} - ${FinanceUiText.accountName(account.accountCode, account.accountName)}';

    return Row(children: [
      Tooltip(
          message: reason,
          child: FilledButton.icon(
              onPressed: null,
              icon: const Icon(Icons.add),
              label: const Text('إضافة حساب'))),
      const SizedBox(width: 8),
      Tooltip(
          message: account == null
              ? 'اختر حساباً أولاً لتفعيل تعديل الحساب.'
              : 'تعديل الحساب المحدد.',
          child: OutlinedButton.icon(
              onPressed: account == null ? null : onEdit,
              icon: const Icon(Icons.edit_outlined),
              label: const Text('تعديل حساب'))),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          selectionText,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ]);
  }
}

class SupplierInvoicesScreen extends StatefulWidget {
  const SupplierInvoicesScreen({
    super.key,
    this.supplierId,
    this.embedded = false,
    this.autoLoad = true,
  });
  final int? supplierId;
  final bool embedded;
  final bool autoLoad;
  @override
  State<SupplierInvoicesScreen> createState() => _SupplierInvoicesScreenState();
}

class _SupplierInvoicesScreenState extends State<SupplierInvoicesScreen> {
  final _search = TextEditingController();
  Future<List<SupplierInvoice>>? _future;
  bool _hasLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) {
      _future = _load();
      _hasLoadedOnce = true;
    }
  }

  @override
  void didUpdateWidget(covariant SupplierInvoicesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.autoLoad && !_hasLoadedOnce && _future == null) {
      _future = _load();
      _hasLoadedOnce = true;
    }
  }

  Future<List<SupplierInvoice>> _load() => widget.supplierId == null
      ? FinanceRepository().getSupplierInvoices()
      : FinanceRepository().getSupplierInvoicesBySupplierId(widget.supplierId!);

  void _reload() => setState(() {
        _future = _load();
        _hasLoadedOnce = true;
      });

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    return _Page(
      title: widget.supplierId == null
          ? 'فواتير الموردين'
          : 'فواتير المورد #${widget.supplierId}',
      embedded: widget.embedded,
      onRefresh: _reload,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'بحث برقم الفاتورة',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _future == null && !widget.autoLoad
                ? const Center(
                    child: SizedBox(
                      width: 180,
                      child: Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text('جارٍ تجهيز تبويب الفواتير...'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : FutureBuilder<List<SupplierInvoice>>(
                    future: _future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return _ErrorPanel(onRetry: _reload);
                      }

                      final rows = snapshot.data!
                          .where((item) =>
                              query.isEmpty ||
                              item.invoiceNumber.toLowerCase().contains(query))
                          .map((item) => [
                                '${item.id}',
                                item.invoiceNumber,
                                '${item.supplierId}',
                                '${item.purchaseOrderId ?? '-'}',
                                _date.format(item.invoiceDate),
                                _date.format(item.dueDate),
                                _money.format(item.totalAmount),
                                _money.format(item.amountPaid),
                                item.status,
                                _text(item.notes),
                                _date.format(item.createdAt),
                              ])
                          .toList();

                      return _Table(
                        columns: const [
                          'المعرف',
                          'رقم الفاتورة',
                          'المورد',
                          'أمر الشراء',
                          'التاريخ',
                          'الاستحقاق',
                          'الإجمالي',
                          'المدفوع',
                          'الحالة',
                          'ملاحظات',
                          'تاريخ الإنشاء',
                        ],
                        rows: rows,
                        empty: query.isEmpty
                            ? 'لا توجد فواتير متاحة.'
                            : 'لا توجد فواتير مطابقة لرقم الفاتورة.',
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class SupplierPaymentsScreen extends StatefulWidget {
  const SupplierPaymentsScreen({
    super.key,
    this.supplierId,
    this.embedded = false,
    this.autoLoad = true,
  });
  final int? supplierId;
  final bool embedded;
  final bool autoLoad;
  @override
  State<SupplierPaymentsScreen> createState() => _SupplierPaymentsScreenState();
}

class _SupplierPaymentsScreenState extends State<SupplierPaymentsScreen> {
  final _search = TextEditingController();
  Future<List<SupplierPayment>>? _future;
  bool _hasLoadedOnce = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) {
      _future = _load();
      _hasLoadedOnce = true;
    }
  }

  @override
  void didUpdateWidget(covariant SupplierPaymentsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.autoLoad && !_hasLoadedOnce && _future == null) {
      _future = _load();
      _hasLoadedOnce = true;
    }
  }

  Future<List<SupplierPayment>> _load() => widget.supplierId == null
      ? FinanceRepository().getSupplierPayments()
      : FinanceRepository().getSupplierPaymentsBySupplierId(widget.supplierId!);

  void _reload() => setState(() {
        _future = _load();
        _hasLoadedOnce = true;
      });

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    return _Page(
      title: widget.supplierId == null
          ? 'دفعات الموردين'
          : 'دفعات المورد #${widget.supplierId}',
      embedded: widget.embedded,
      onRefresh: _reload,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              labelText: 'بحث برقم السند أو المرجع',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _future == null && !widget.autoLoad
                ? const Center(
                    child: SizedBox(
                      width: 180,
                      child: Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text('جارٍ تجهيز تبويب المدفوعات...'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : FutureBuilder<List<SupplierPayment>>(
                    future: _future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return _ErrorPanel(onRetry: _reload);
                      }

                      final rows = snapshot.data!
                          .where((item) =>
                              query.isEmpty ||
                              item.paymentNumber
                                  .toLowerCase()
                                  .contains(query) ||
                              (item.referenceNumber ?? '')
                                  .toLowerCase()
                                  .contains(query))
                          .map((item) => [
                                '${item.id}',
                                item.paymentNumber,
                                '${item.supplierId}',
                                _date.format(item.paymentDate),
                                _money.format(item.amount),
                                _text(item.paymentMethod),
                                _text(item.referenceNumber),
                                _text(item.notes),
                                _date.format(item.createdAt),
                                item.journalEntryId?.toString() ?? '-',
                              ])
                          .toList();

                      return _Table(
                        columns: const [
                          'المعرف',
                          'رقم الدفعة',
                          'المورد',
                          'التاريخ',
                          'المبلغ',
                          'الطريقة',
                          'المرجع',
                          'ملاحظات',
                          'تاريخ الإنشاء',
                          'القيد',
                        ],
                        rows: rows,
                        empty: query.isEmpty
                            ? 'لا توجد دفعات متاحة.'
                            : 'لا توجد دفعات مطابقة للبحث.',
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class OperatingExpensesScreen extends StatefulWidget {
  const OperatingExpensesScreen({super.key});

  @override
  State<OperatingExpensesScreen> createState() =>
      _OperatingExpensesScreenState();
}

class _OperatingExpensesScreenState extends State<OperatingExpensesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController tabs;

  @override
  void initState() {
    super.initState();
    tabs = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Page(
        title: 'المصروفات',
        onRefresh: () {},
        embedded: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TabBar(controller: tabs, tabs: const [
              Tab(
                  icon: Icon(Icons.storefront_outlined),
                  text: 'مصروفات المنشأة'),
              Tab(icon: Icon(Icons.badge_outlined), text: 'مصروفات الموظفين'),
            ]),
            const SizedBox(height: 8),
            Expanded(
              child: TabBarView(controller: tabs, children: const [
                _EnterpriseExpensesTab(),
                _EmployeeExpenseShortcutTab(),
              ]),
            ),
          ],
        ),
      );
}

class _EnterpriseExpensesTab extends StatefulWidget {
  const _EnterpriseExpensesTab();

  @override
  State<_EnterpriseExpensesTab> createState() => _EnterpriseExpensesTabState();
}

class _EnterpriseExpensesTabState extends State<_EnterpriseExpensesTab> {
  late Future<
      ({
        List<EnterpriseExpenseSummary> items,
        CashReconciliation reconciliation
      })> future;
  final repository = FinanceRepository();
  DateTime selectedMonth = DateTime.now();

  Future<
      ({
        List<EnterpriseExpenseSummary> items,
        CashReconciliation reconciliation
      })> load() async {
    final result = await Future.wait([
      repository.getEnterpriseExpenses(
          year: selectedMonth.year, month: selectedMonth.month),
      repository.getCashReconciliation(),
    ]);
    return (
      items: result[0] as List<EnterpriseExpenseSummary>,
      reconciliation: result[1] as CashReconciliation,
    );
  }

  @override
  void initState() {
    super.initState();
    future = load();
  }

  void reload() => setState(() => future = load());

  Future<void> _pickMonth() async {
    final value = await showDatePicker(
      context: context,
      initialDate: selectedMonth,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (value != null) {
      setState(() {
        selectedMonth = DateTime(value.year, value.month);
        future = load();
      });
    }
  }

  Future<void> _showAddDialog() async {
    final lines = <EnterpriseExpenseDraftLine>[EnterpriseExpenseDraftLine()];
    var submitting = false;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (lines.isNotEmpty) lines.first.amountFocus.requestFocus();
    });

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          double total() => lines.fold(0, (sum, line) {
                final amount = double.tryParse(line.amount.text.trim()) ?? 0;
                return sum + amount;
              });

          return AlertDialog(
            title: const Text('إضافة مصروف'),
            content: SizedBox(
              width: 620,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < lines.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 150,
                              child: TextField(
                                key: ValueKey('enterprise-expense-amount-$i'),
                                controller: lines[i].amount,
                                focusNode: lines[i].amountFocus,
                                enabled: !submitting,
                                autofocus: i == 0,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                textInputAction: TextInputAction.next,
                                onSubmitted: (_) {
                                  final amount = double.tryParse(
                                        lines[i].amount.text.trim(),
                                      ) ??
                                      0;
                                  if (amount <= 0) {
                                    ScaffoldMessenger.of(dialogContext)
                                        .showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                            'يجب أن يكون المبلغ أكبر من صفر.'),
                                      ),
                                    );
                                    return;
                                  }
                                  lines[i].detailsFocus.requestFocus();
                                },
                                onChanged: (_) => setDialogState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'المبلغ',
                                  suffixText: 'YER',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                key: ValueKey('enterprise-expense-details-$i'),
                                controller: lines[i].details,
                                focusNode: lines[i].detailsFocus,
                                enabled: !submitting,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) {
                                  if (lines[i].details.text.trim().isEmpty) {
                                    ScaffoldMessenger.of(dialogContext)
                                        .showSnackBar(
                                      const SnackBar(
                                        content: Text('تفاصيل المصروف مطلوبة.'),
                                      ),
                                    );
                                    return;
                                  }
                                  setDialogState(() {
                                    lines.add(EnterpriseExpenseDraftLine());
                                  });
                                  lines.last.amountFocus.requestFocus();
                                },
                                decoration: const InputDecoration(
                                  labelText: 'التفاصيل',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: 'حذف السطر',
                              onPressed: submitting || lines.length == 1
                                  ? null
                                  : () {
                                      final removed = lines.removeAt(i);
                                      removed.dispose();
                                      setDialogState(() {});
                                      if (lines.isNotEmpty) {
                                        lines[i < lines.length
                                                ? i
                                                : lines.length - 1]
                                            .amountFocus
                                            .requestFocus();
                                      }
                                    },
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                    TextButton.icon(
                        onPressed: submitting
                            ? null
                            : () {
                                setDialogState(() {
                                  lines.add(EnterpriseExpenseDraftLine());
                                });
                                lines.last.amountFocus.requestFocus();
                              },
                        icon: const Icon(Icons.add),
                        label: const Text('إضافة سطر')),
                    const Divider(),
                    Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                            'إجمالي المجموعة: ${_money.format(total())} YER')),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: submitting
                      ? null
                      : () => Navigator.of(dialogContext).pop(false),
                  child: const Text('إلغاء')),
              FilledButton.icon(
                onPressed: submitting
                    ? null
                    : () async {
                        final parsed = <EnterpriseExpenseLine>[];
                        for (final line in lines) {
                          final amountText = line.amount.text.trim();
                          final detailsText = line.details.text.trim();
                          if (amountText.isEmpty && detailsText.isEmpty) {
                            continue;
                          }
                          final amount =
                              double.tryParse(line.amount.text.trim()) ?? 0;
                          final details = line.details.text.trim();
                          if (amount <= 0) {
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                                const SnackBar(
                                    content: Text(
                                        'يجب أن يكون المبلغ أكبر من صفر.')));
                            return;
                          }
                          if (details.isEmpty) {
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                                const SnackBar(
                                    content: Text('تفاصيل المصروف مطلوبة.')));
                            return;
                          }
                          parsed.add(EnterpriseExpenseLine(
                              amount: amount,
                              expenseDate: line.expenseDate,
                              details: details,
                              notes: line.notes.text.trim().isEmpty
                                  ? null
                                  : line.notes.text.trim()));
                        }
                        setDialogState(() => submitting = true);
                        try {
                          await repository.createEnterpriseExpenses(
                              cashAccountId: 1, lines: parsed);
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop(true);
                          }
                        } catch (error) {
                          if (dialogContext.mounted) {
                            setDialogState(() => submitting = false);
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                                SnackBar(content: Text(error.toString())));
                          }
                        }
                      },
                icon: submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined),
                label: const Text('حفظ'),
              ),
            ],
          );
        },
      ),
    );

    for (final line in lines) {
      line.dispose();
    }
    if (saved == true && mounted) reload();
  }

  bool _within24Hours(EnterpriseExpenseSummary item) {
    if (item.status != 'Posted') return false;
    return DateTime.now()
            .toUtc()
            .difference(item.firstSavedAt.toUtc())
            .inHours <
        24;
  }

  Future<void> _editExpense(EnterpriseExpenseSummary item) async {
    final amountController =
        TextEditingController(text: item.amount.toStringAsFixed(2));
    final detailsController = TextEditingController(text: item.details);
    final notesController = TextEditingController(text: item.notes ?? '');
    var expenseDate = item.expenseDate;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('تعديل المصروف'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amountController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'المبلغ'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: dialogContext,
                      initialDate: expenseDate,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      setDialogState(() => expenseDate = picked);
                    }
                  },
                  icon: const Icon(Icons.calendar_month_outlined),
                  label: Text(_date.format(expenseDate)),
                ),
                const SizedBox(height: 8),
                TextField(
                    controller: detailsController,
                    decoration: const InputDecoration(labelText: 'التفاصيل')),
                const SizedBox(height: 8),
                TextField(
                    controller: notesController,
                    decoration: const InputDecoration(labelText: 'الملاحظة')),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('إلغاء')),
            FilledButton(
              onPressed: () async {
                final amount =
                    double.tryParse(amountController.text.trim()) ?? 0;
                final details = detailsController.text.trim();
                if (amount <= 0 || details.isEmpty) return;
                try {
                  await repository.editEnterpriseExpense(
                    id: item.id,
                    amount: amount,
                    expenseDate: expenseDate,
                    details: details,
                    notes: notesController.text.trim().isEmpty
                        ? null
                        : notesController.text.trim(),
                  );
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop(true);
                  }
                } catch (error) {
                  if (dialogContext.mounted) {
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                        SnackBar(content: Text(error.toString())));
                  }
                }
              },
              child: const Text('حفظ التعديل'),
            ),
          ],
        ),
      ),
    );

    amountController.dispose();
    detailsController.dispose();
    notesController.dispose();
    if (saved == true && mounted) reload();
  }

  Future<void> _reverseExpense(EnterpriseExpenseSummary item) async {
    final reasonController = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('عكس المصروف'),
        content: TextField(
          controller: reasonController,
          decoration: const InputDecoration(labelText: 'سبب العكس'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              final reason = reasonController.text.trim();
              if (reason.isEmpty) return;
              try {
                await repository.reverseEnterpriseExpense(
                  id: item.id,
                  sourceOperationId: item.sourceOperationId,
                  reason: reason,
                );
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop(true);
                }
              } catch (error) {
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext)
                      .showSnackBar(SnackBar(content: Text(error.toString())));
                }
              }
            },
            child: const Text('تأكيد العكس'),
          ),
        ],
      ),
    );
    reasonController.dispose();
    if (saved == true && mounted) reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<
          ({
            List<EnterpriseExpenseSummary> items,
            CashReconciliation reconciliation
          })>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) return _ErrorPanel(onRetry: reload);
          final data = snapshot.data!;
          final total =
              data.items.fold<double>(0, (sum, item) => sum + item.amount);
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'شهر ${selectedMonth.year}-${selectedMonth.month.toString().padLeft(2, '0')}',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _pickMonth,
                      icon: const Icon(Icons.calendar_month_outlined),
                      label: const Text('السنة والشهر'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _showAddDialog,
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة مصروف'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                    'إجمالي الشهر: ${_money.format(total)} YER • العدد: ${data.items.length}'),
                Text(
                    'الرصيد التشغيلي للصندوق: ${_money.format(data.reconciliation.cashMovementsBalance)} YER'),
                const SizedBox(height: 8),
                Expanded(
                  child: data.items.isEmpty
                      ? const Center(
                          child: Text('لا توجد مصروفات في هذا الشهر.'))
                      : ListView(
                          children: data.items
                              .map(
                                (item) => Card(
                                  child: ListTile(
                                    title: Text(item.details),
                                    subtitle: Text(
                                      '${item.referenceNumber} • ${item.status == 'Posted' ? 'معتمد' : 'معكوس'}',
                                    ),
                                    trailing: SizedBox(
                                      width: 150,
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        children: [
                                          Text(_money.format(item.amount)),
                                          if (_within24Hours(item))
                                            PopupMenuButton<String>(
                                              tooltip: 'إجراءات المصروف',
                                              onSelected: (value) async {
                                                if (value == 'edit') {
                                                  await _editExpense(item);
                                                } else if (value == 'reverse') {
                                                  await _reverseExpense(item);
                                                }
                                              },
                                              itemBuilder: (_) => const [
                                                PopupMenuItem(
                                                    value: 'edit',
                                                    child: Text('تعديل')),
                                                PopupMenuItem(
                                                    value: 'reverse',
                                                    child: Text('عكس')),
                                              ],
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              )
                              .toList(growable: false),
                        ),
                ),
              ]);
        },
      );
}

class _EmployeeExpenseShortcutTab extends StatefulWidget {
  const _EmployeeExpenseShortcutTab();

  @override
  State<_EmployeeExpenseShortcutTab> createState() =>
      _EmployeeExpenseShortcutTabState();
}

class _EmployeeExpenseShortcutTabState
    extends State<_EmployeeExpenseShortcutTab> {
  final employeeId = TextEditingController();
  PayrollEmployee? selectedEmployee;
  late Future<List<PayrollEmployee>> employeesFuture;

  @override
  void initState() {
    super.initState();
    employeesFuture = PayrollRepository().getEmployees();
  }

  final amount = TextEditingController();
  final notes = TextEditingController();
  final cashAccountId = TextEditingController(text: '1');
  String operation = 'daily';
  bool busy = false;

  @override
  void dispose() {
    employeeId.dispose();
    amount.dispose();
    notes.dispose();
    cashAccountId.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final id = selectedEmployee?.id ?? 0;

    final value = double.tryParse(amount.text.trim()) ?? 0;
    final cashId = int.tryParse(cashAccountId.text.trim()) ?? 0;
    if (id <= 0 || value <= 0 || cashId <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تحقق من الموظف والمبلغ والصندوق.')));
      return;
    }
    setState(() => busy = true);
    try {
      final repository = PayrollRepository();
      if (operation == 'daily') {
        await repository.addEmployeeDailyExpense(id,
            amount: value,
            expenseDate: DateTime.now(),
            cashAccountId: cashId,
            notes: notes.text.trim().isEmpty ? null : notes.text.trim());
      } else {
        await repository.addEmployeeAdvance(id,
            amount: value,
            advanceDate: DateTime.now(),
            cashAccountId: cashId,
            notes: notes.text.trim().isEmpty ? null : notes.text.trim());
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('تم حفظ العملية من المسار الرسمي للموظف.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(12), children: [
        TextField(
            controller: employeeId,
            onChanged: (_) => setState(() => selectedEmployee = null),
            decoration: const InputDecoration(
                labelText: 'بحث الموظف بالاسم أو الهوية الرسمية')),
        const SizedBox(height: 8),
        FutureBuilder<List<PayrollEmployee>>(
          future: employeesFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return const Text('تعذر تحميل قائمة الموظفين.');
            }
            final query = employeeId.text.trim().toLowerCase();
            final employees = (snapshot.data ?? const <PayrollEmployee>[])
                .where((employee) =>
                    query.isEmpty ||
                    employee.name.toLowerCase().contains(query) ||
                    employee.code.toLowerCase().contains(query))
                .take(8)
                .toList(growable: false);
            if (employees.isEmpty) {
              return const Text('لا توجد نتائج مطابقة.');
            }
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: employees.map((employee) {
                final selected = selectedEmployee?.id == employee.id;
                return ChoiceChip(
                  selected: selected,
                  label: Text('${employee.name} • ${employee.code}'),
                  onSelected: (_) => setState(() {
                    selectedEmployee = employee;
                    employeeId.text = '${employee.name} • ${employee.code}';
                    employeeId.selection = TextSelection.collapsed(
                      offset: employeeId.text.length,
                    );
                  }),
                );
              }).toList(growable: false),
            );
          },
        ),
        const SizedBox(height: 8),
        SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'daily', label: Text('مصروف يومي')),
              ButtonSegment(value: 'advance', label: Text('سلفة'))
            ],
            selected: {
              operation
            },
            onSelectionChanged: busy
                ? null
                : (values) => setState(() => operation = values.first)),
        const SizedBox(height: 8),
        TextField(
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration:
                const InputDecoration(labelText: 'المبلغ', suffixText: 'YER')),
        const SizedBox(height: 8),
        TextField(
            controller: cashAccountId,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'الصندوق')),
        const SizedBox(height: 8),
        TextField(
            controller: notes,
            decoration: const InputDecoration(labelText: 'ملاحظة')),
        const SizedBox(height: 12),
        FilledButton.icon(
            onPressed: busy ? null : save,
            icon: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save_outlined),
            label: const Text('حفظ')),
      ]);
}

@visibleForTesting
class EnterpriseExpenseDraftLine {
  final amount = TextEditingController();
  final details = TextEditingController();
  final notes = TextEditingController();
  final amountFocus = FocusNode();
  final detailsFocus = FocusNode();
  DateTime expenseDate = DateTime.now();

  void dispose() {
    amount.dispose();
    details.dispose();
    notes.dispose();
    amountFocus.dispose();
    detailsFocus.dispose();
  }
}

class FinancialReconciliationScreen extends StatelessWidget {
  const FinancialReconciliationScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      _SimpleListPage<FinancialReconciliation>(
          title: 'المطابقة والتدقيق',
          load: () async => [await FinanceRepository().getReconciliation()],
          columns: const [
            'الحركات',
            'القيود',
            'المتوازنة',
            'غير المتوازنة',
            'المراجع المشتركة',
            'حركات بلا قيد',
            'قيود بلا حركة',
            'أسطر يتيمة'
          ],
          row: (item) => [
                '${item.financialTransactions}',
                '${item.journalEntries}',
                '${item.balancedJournalEntries}',
                '${item.unbalancedJournalEntries}',
                '${item.sharedReferences}',
                '${item.financialReferencesWithoutJournal}',
                '${item.journalReferencesWithoutTransaction}',
                '${item.orphanJournalLines}'
              ]);
}

class FinancialStatementsScreen extends StatelessWidget {
  const FinancialStatementsScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      _Page(title: 'القوائم المالية', child: const _FinancialStatementsTabs());
}

class _LedgerLookup<T> extends StatefulWidget {
  const _LedgerLookup(
      {required this.title,
      required this.partyLabel,
      required this.load,
      required this.row,
      this.embedded = false,
      this.autoLoad = false,
      this.initialValue});
  final String title;
  final String partyLabel;
  final Future<List<T>> Function(int) load;
  final List<String> Function(T) row;
  final bool embedded;
  final bool autoLoad;
  final String? initialValue;
  @override
  State<_LedgerLookup<T>> createState() => _LedgerLookupState<T>();
}

class _LedgerLookupState<T> extends State<_LedgerLookup<T>> {
  final controller = TextEditingController();
  final filter = TextEditingController();
  Future<List<T>>? future;

  @override
  void initState() {
    super.initState();
    if (widget.initialValue != null && widget.initialValue!.trim().isNotEmpty) {
      controller.text = widget.initialValue!;
    }
    if (widget.autoLoad) {
      final id = int.tryParse(widget.initialValue ?? '');
      if (id != null && id > 0) {
        future = widget.load(id);
      }
    }
  }

  @override
  void dispose() {
    controller.dispose();
    filter.dispose();
    super.dispose();
  }

  void search() {
    final id = int.tryParse(controller.text.trim());
    if (id != null && id > 0) setState(() => future = widget.load(id));
  }

  @override
  Widget build(BuildContext context) => _Page(
      title: widget.title,
      embedded: widget.embedded,
      child: LayoutBuilder(builder: (context, constraints) {
        final isWide = constraints.maxWidth > 700;
        final controls = <Widget>[
          if (!widget.autoLoad) ...[
            Expanded(
              child: TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  onSubmitted: (_) => search(),
                  decoration: InputDecoration(
                      labelText: widget.partyLabel,
                      border: const OutlineInputBorder())),
            ),
            const SizedBox(width: 10),
            FilledButton.icon(
                onPressed: search,
                icon: const Icon(Icons.search),
                label: const Text('عرض الكشف')),
          ],
          Expanded(
              child: TextField(
                  controller: filter,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.filter_alt_outlined),
                      labelText: 'تصفية بالمرجع أو القيمة',
                      border: OutlineInputBorder()))),
        ];

        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: controls,
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!widget.autoLoad) ...[
                      TextField(
                          controller: controller,
                          keyboardType: TextInputType.number,
                          onSubmitted: (_) => search(),
                          decoration: InputDecoration(
                              labelText: widget.partyLabel,
                              border: const OutlineInputBorder())),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                          onPressed: search,
                          icon: const Icon(Icons.search),
                          label: const Text('عرض الكشف')),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                        controller: filter,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.filter_alt_outlined),
                            labelText: 'تصفية بالمرجع أو القيمة',
                            border: OutlineInputBorder())),
                  ],
                ),
              const SizedBox(height: 12),
              Expanded(
                  child: future == null
                      ? const Center(child: Text('أدخل الرقم لعرض كشف الحساب.'))
                      : FutureBuilder<List<T>>(
                          future: future,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState !=
                                ConnectionState.done) {
                              return const Center(
                                  child: CircularProgressIndicator());
                            }
                            if (snapshot.hasError) {
                              return _ErrorPanel(onRetry: search);
                            }
                            final query = filter.text.trim().toLowerCase();
                            final rows = snapshot.data!
                                .map(widget.row)
                                .where((row) =>
                                    query.isEmpty ||
                                    row.any((value) =>
                                        value.toLowerCase().contains(query)))
                                .toList();
                            return LayoutBuilder(
                              builder: (context, constraints) => SizedBox(
                                width: constraints.maxWidth,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minWidth: constraints.maxWidth,
                                  ),
                                  child: _Table(
                                    columns: const [
                                      'المرجع',
                                      'مدين',
                                      'دائن',
                                      'الرصيد',
                                      'التاريخ'
                                    ],
                                    rows: rows,
                                    empty: 'لا توجد حركات مطابقة لهذا الحساب.',
                                  ),
                                ),
                              ),
                            );
                          }))
            ]);
      }));
}

class _SimpleListPage<T> extends StatefulWidget {
  const _SimpleListPage(
      {required this.title,
      required this.load,
      required this.columns,
      required this.row,
      this.embedded = false,
      this.toolbar});
  final String title;
  final Future<List<T>> Function() load;
  final List<String> columns;
  final List<String> Function(T) row;
  final bool embedded;
  final Widget? toolbar;
  @override
  State<_SimpleListPage<T>> createState() => _SimpleListPageState<T>();
}

class _SimpleListPageState<T> extends State<_SimpleListPage<T>> {
  late Future<List<T>> future;
  @override
  void initState() {
    super.initState();
    future = widget.load();
  }

  void reload() => setState(() => future = widget.load());
  @override
  Widget build(BuildContext context) => _Page(
      title: widget.title,
      onRefresh: reload,
      embedded: widget.embedded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.toolbar != null) ...[
          widget.toolbar!,
          const SizedBox(height: 10)
        ],
        Expanded(
            child: FutureBuilder<List<T>>(
                future: future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) return _ErrorPanel(onRetry: reload);
                  return _Table(
                      columns: widget.columns,
                      rows: snapshot.data!.map(widget.row).toList(),
                      empty: 'لا توجد بيانات متاحة.');
                }))
      ]));
}

class _Page extends StatelessWidget {
  const _Page(
      {required this.title,
      required this.child,
      this.onRefresh,
      this.embedded = false});
  final String title;
  final Widget child;
  final VoidCallback? onRefresh;
  final bool embedded;
  @override
  Widget build(BuildContext context) {
    final content = SafeArea(
        child: Padding(padding: const EdgeInsets.all(16), child: child));
    if (embedded) return content;
    return Scaffold(
        appBar: Navigator.of(context).canPop()
            ? AppBar(title: Text(title), actions: [
                if (onRefresh != null)
                  IconButton(
                      tooltip: 'تحديث',
                      onPressed: onRefresh,
                      icon: const Icon(Icons.refresh))
              ])
            : null,
        body: content);
  }
}

class LedgerTable extends StatelessWidget {
  const LedgerTable({
    super.key,
    required this.columns,
    required this.rows,
    required this.empty,
    this.onRowTap,
    this.selectedIndex,
  });
  final List<String> columns;
  final List<List<String>> rows;
  final String empty;
  final ValueChanged<int>? onRowTap;
  final int? selectedIndex;

  @override
  Widget build(BuildContext context) => _Table(
        key: const ValueKey('ledger-table'),
        columns: columns,
        rows: rows,
        empty: empty,
        onRowTap: onRowTap,
        selectedIndex: selectedIndex,
      );
}

class _Table extends StatefulWidget {
  const _Table({
    super.key,
    required this.columns,
    required this.rows,
    required this.empty,
    this.onRowTap,
    this.selectedIndex,
  });
  final List<String> columns;
  final List<List<String>> rows;
  final String empty;
  final ValueChanged<int>? onRowTap;
  final int? selectedIndex;

  @override
  State<_Table> createState() => _TableState();
}

class _TableState extends State<_Table> {
  late final ScrollController _verticalController;
  late final ScrollController _horizontalController;

  @override
  void initState() {
    super.initState();
    _verticalController = ScrollController();
    _horizontalController = ScrollController();
  }

  @override
  void dispose() {
    _verticalController.dispose();
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.rows.isEmpty) return Center(child: Text(widget.empty));

    final table = DataTable(
      columns: widget.columns
          .map((value) => DataColumn(
              label: Text(value,
                  style: const TextStyle(fontWeight: FontWeight.bold))))
          .toList(),
      rows: widget.rows
          .asMap()
          .entries
          .map((entry) => DataRow(
              selected: widget.selectedIndex == entry.key,
              onSelectChanged: widget.onRowTap == null
                  ? null
                  : (_) {
                      widget.onRowTap!(entry.key);
                    },
              cells: entry.value
                  .map((value) => DataCell(
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: 220,
                          ),
                          child: Text(
                            value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ))
                  .toList()))
          .toList(),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Scrollbar(
        controller: _verticalController,
        thumbVisibility: true,
        trackVisibility: true,
        child: Scrollbar(
          controller: _horizontalController,
          thumbVisibility: true,
          trackVisibility: true,
          notificationPredicate: (notification) => notification.depth == 0,
          child: SingleChildScrollView(
            controller: _verticalController,
            child: SingleChildScrollView(
              controller: _horizontalController,
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: MediaQuery.of(context).size.width,
                ),
                child: table,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DateFilter extends StatelessWidget {
  const _DateFilter(
      {required this.label, required this.value, required this.onChanged});
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
      icon: const Icon(Icons.calendar_month_outlined),
      label: Text(value == null ? label : _date.format(value!)),
      onPressed: () async {
        final selected = await showDatePicker(
            context: context,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
            initialDate: value ?? DateTime.now());
        if (selected != null) onChanged(selected);
      });
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.cloud_off_outlined, size: 42),
        const SizedBox(height: 10),
        const Text('تعذر تحميل البيانات المالية.'),
        const SizedBox(height: 10),
        FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('إعادة المحاولة'))
      ]));
}

class _CashFlowStatement extends StatelessWidget {
  const _CashFlowStatement({required this.cashFlow});
  final FinancialCashFlow cashFlow;
  @override
  Widget build(BuildContext context) {
    final values = [
      ('تحصيلات العملاء', cashFlow.customerCollections),
      ('عربون العملاء', cashFlow.customerAdvances),
      ('المبالغ المستردة', cashFlow.refunds),
      ('صافي تحصيلات العملاء', cashFlow.netCashMovement),
      ('صافي حركة النقد العام', cashFlow.netCashPosition),
      ('رصيد النقدية في الأستاذ العام', cashFlow.generalLedgerCashBalance),
      ('فرق المطابقة النقدية', cashFlow.cashDifference),
    ];
    return ListView(padding: const EdgeInsets.only(bottom: 16), children: [
      if (!cashFlow.isAccountingComplete)
        Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: const ListTile(
                leading: Icon(Icons.warning_amber_outlined),
                title: Text('التدفق النقدي غير مكتمل محاسبياً'),
                subtitle: Text(
                    'يوجد فرق مثبت بين الحسابات النقدية ودفتر الأستاذ العام.'))),
      Text('التدفقات النقدية', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            'صافي تحصيلات العملاء = تحصيلات العملاء + العربون - المستردات. صافي حركة النقد العام = صافي CashMovements الفعلي.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ),
      const SizedBox(height: 8),
      ...values.map((entry) => Card(
          child: ListTile(
              title: Text(entry.$1),
              trailing: Text(_money.format(entry.$2),
                  style: Theme.of(context).textTheme.titleMedium)))),
    ]);
  }
}
