class CustomerPhonePrivacy {
  const CustomerPhonePrivacy._();

  static String maskForDisplay(String? phoneNumber) {
    final trimmed = phoneNumber?.trim() ?? '';
    if (trimmed.isEmpty) return '-';

    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '-';

    final suffixLength = digits.length < 3 ? digits.length : 3;
    final suffix = digits.substring(digits.length - suffixLength);
    return '***$suffix';
  }

  static String phoneForUpdate({
    required String? enteredPhone,
    required String? existingPhone,
  }) {
    final entered = enteredPhone?.trim() ?? '';
    if (entered.isNotEmpty) return entered;
    return existingPhone?.trim() ?? '';
  }
}
