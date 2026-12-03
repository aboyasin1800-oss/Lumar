import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tailoring_system/models/finance_models.dart';
import 'package:tailoring_system/screens/financial/finance_views.dart';

void main() {
  test('reads the cost breakdown and other expenses from the statement', () {
    final profitLoss = FinancialProfitLoss.fromJson({
      'revenue': 31000,
      'expenses': 7258.33,
      'costOfGoodsSold': 25108.33,
      'grossProfit': 5891.67,
      'netProfit': 5791.67,
      'otherExpenses': 100,
      'isCostComplete': true,
      'costBreakdown': {
        'fabric': 7158.33,
        'sewing': 13100,
        'consumables': 800,
        'ironingAndPackaging': 800,
        'fixedOperating': 3250,
        'localReadyMade': 0,
        'importedReadyMade': 0,
        'other': 0,
      },
    });

    expect(profitLoss.expenses, 7258.33);
    expect(profitLoss.otherExpenses, 100);
    expect(profitLoss.costBreakdown!.fabric, 7158.33);
    expect(profitLoss.costBreakdown!.sewing, 13100);
    expect(profitLoss.netProfit, 5791.67);
    expect(profitLoss.isCostComplete, isTrue);
  });

  test('keeps older responses readable without inventing a breakdown', () {
    final profitLoss = FinancialProfitLoss.fromJson({
      'revenue': 100,
      'expenses': 30,
      'costOfGoodsSold': 20,
      'grossProfit': 80,
      'netProfit': 70,
    });

    expect(profitLoss.costBreakdown, isNull);
    expect(profitLoss.otherExpenses, isNull);
    expect(profitLoss.isCostComplete, isFalse);
    expect(profitLoss.netProfit, 70);
  });

  for (final size in [const Size(360, 640), const Size(1440, 900)]) {
    testWidgets('shows cost categories and net profit at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const profitLoss = FinancialProfitLoss(
        revenue: 31000,
        expenses: 7758.33,
        costOfGoodsSold: 25608.33,
        grossProfit: 5391.67,
        netProfit: 5291.67,
        otherExpenses: 100,
        isCostComplete: true,
        costBreakdown: FinancialCostBreakdown(
          fabric: 7158.33,
          sewing: 13100,
          consumables: 800,
          ironingAndPackaging: 800,
          fixedOperating: 3250,
          localReadyMade: 200,
          importedReadyMade: 300,
          other: 0,
        ),
      );

      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: FinancialProfitLossStatement(profitLoss: profitLoss)),
      ));

      expect(find.text('القماش'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('تكلفة الجاهز المصنّع المبيع، غير مفصّلة'), 250);
      expect(find.text('تكلفة المنتجات المستوردة المباعة'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('صافي الربح'), 250);
      expect(find.text('المصروفات الأخرى'), findsOneWidget);
      expect(find.text('5,291.67'), findsOneWidget);
      expect(find.textContaining('تكلفة المبيعات غير مكتملة'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('marks missing costs without hiding net profit', (tester) async {
    const profitLoss = FinancialProfitLoss(
      revenue: 500,
      expenses: 125,
      costOfGoodsSold: 100,
      grossProfit: 400,
      netProfit: 375,
      otherExpenses: 25,
      costBreakdown: FinancialCostBreakdown(
        fabric: 0,
        sewing: 0,
        consumables: 0,
        ironingAndPackaging: 0,
        fixedOperating: 0,
        localReadyMade: 0,
        importedReadyMade: 0,
        other: 100,
      ),
    );
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: FinancialProfitLossStatement(profitLoss: profitLoss)),
    ));

    expect(find.textContaining('تكلفة المبيعات غير مكتملة'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('صافي الربح'), 250);
    expect(find.text('375.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows legacy expenses without inventing cost categories', (tester) async {
    const profitLoss = FinancialProfitLoss(
      revenue: 100,
      expenses: 30,
      costOfGoodsSold: 20,
      grossProfit: 80,
      netProfit: 70,
    );
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: FinancialProfitLossStatement(profitLoss: profitLoss)),
    ));

    expect(find.text('تفصيل التكلفة غير متاح في استجابة الخادم.'), findsOneWidget);
    expect(find.text('المصروفات'), findsOneWidget);
    expect(find.text('المصروفات الأخرى'), findsNothing);
    expect(find.text('القماش'), findsNothing);
    expect(find.text('صافي الربح'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}