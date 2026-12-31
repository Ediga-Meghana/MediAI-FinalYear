/// Returns an unambiguous, dialable emergency-contact number or null.
///
/// Supports Indian mobiles (10 digits, optionally prefixed by +91), common
/// Indian landline formats, and explicit international E.164 numbers.
String? normalizeEmergencyPhone(String raw) {
  final compact = raw.replaceAll(RegExp(r'[\s()-]'), '');
  if (!RegExp(r'^\+?[0-9]+$').hasMatch(compact)) return null;

  if (compact.startsWith('+')) {
    final digits = compact.substring(1);
    if (digits.startsWith('91')) {
      final national = digits.substring(2);
      if (national.length == 10 && RegExp(r'^[6-9]').hasMatch(national)) {
        return '+91$national';
      }
      // Common two-digit Indian STD codes followed by a 6–8 digit number.
      if (RegExp(r'^(11|20|22|33|40|44|79|80)[0-9]{6,8}$').hasMatch(national)) {
        return '+91$national';
      }
      return null;
    }
    return digits.isNotEmpty &&
            digits[0] != '0' &&
            digits.length >= 7 &&
            digits.length <= 15
        ? '+$digits'
        : null;
  }

  if (compact.length == 10 && RegExp(r'^[6-9]').hasMatch(compact)) {
    return '+91$compact';
  }
  if (RegExp(r'^0[1-9][0-9]{8,10}$').hasMatch(compact)) return compact;
  return null;
}

String? emergencyPhoneError(String? value, {bool optional = false}) {
  final raw = value?.trim() ?? '';
  if (raw.isEmpty) return optional ? null : 'Phone number is required.';
  if (normalizeEmergencyPhone(raw) == null) {
    return 'Enter a valid phone number. Indian mobile numbers need 10 digits and start with 6–9.';
  }
  return null;
}
