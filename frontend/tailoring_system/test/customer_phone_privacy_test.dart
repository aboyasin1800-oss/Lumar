import 'package:flutter_test/flutter_test.dart';
import 'package:tailoring_system/core/customer_phone_privacy.dart';

void main() {
  group('CustomerPhonePrivacy', () {
    test('shows only the last three digits', () {
      expect(CustomerPhonePrivacy.maskForDisplay('967775106545'), '***545');
      expect(CustomerPhonePrivacy.maskForDisplay('077 512 3456'), '***456');
    });

    test('returns a neutral placeholder for missing phones', () {
      expect(CustomerPhonePrivacy.maskForDisplay(null), '-');
      expect(CustomerPhonePrivacy.maskForDisplay('   '), '-');
      expect(CustomerPhonePrivacy.maskForDisplay('غير متوفر'), '-');
    });

    test('preserves the existing phone when edit input is blank', () {
      expect(
        CustomerPhonePrivacy.phoneForUpdate(
          enteredPhone: '   ',
          existingPhone: '967775106545',
        ),
        '967775106545',
      );

      expect(
        CustomerPhonePrivacy.phoneForUpdate(
          enteredPhone: '777123456',
          existingPhone: '967775106545',
        ),
        '777123456',
      );
    });
  });
}
