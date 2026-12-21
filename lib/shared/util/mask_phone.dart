// Display-only phone mask: «+380 67 123 45 45» -> «+380 •• ••• •• 45».
//
// Used where a phone is named on screen next to a credential-like flow (the
// Google «account already exists» dialog). The last two digits are the only
// ones kept. Never logged.

/// The masked display form of [phone]; blank / short input is returned as the
/// digits it has (never throws).
String maskPhoneForDisplay(String phone) {
  final String digits = phone.replaceAll(RegExp(r'[^\d]'), '');
  final String last = digits.length >= 2
      ? digits.substring(digits.length - 2)
      : digits;
  return '+380 •• ••• •• $last';
}
