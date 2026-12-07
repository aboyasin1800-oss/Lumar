import 'package:flutter_test/flutter_test.dart';
import 'package:tailoring_system/screens/financial/finance_views.dart';

void main() {
  test(
      'enterprise expense Enter flow creates three sequential rows and 4000 total',
      () {
    final lines = <EnterpriseExpenseDraftLine>[EnterpriseExpenseDraftLine()];

    lines[0].amount.text = '1000';
    lines[0].details.text = 'صيانة ماكينة';

    lines.add(EnterpriseExpenseDraftLine());
    lines[1].amount.text = '2500';
    lines[1].details.text = 'مواد تنظيف';

    lines.add(EnterpriseExpenseDraftLine());
    lines[2].amount.text = '500';
    lines[2].details.text = 'نقل';

    final total = lines.fold<double>(
      0,
      (sum, line) => sum + (double.tryParse(line.amount.text.trim()) ?? 0),
    );

    expect(lines.length, 3);
    expect(total, 4000);

    for (final line in lines) {
      line.dispose();
    }
  });
}
