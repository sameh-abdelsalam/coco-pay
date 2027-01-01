// The numbers in a message: digits in one form, amounts in whole piasters, Egyptian mobiles.

final _digit = RegExp(r'\d');
final _amount = RegExp(r'\d[\d,]*(?:\.\d+)?');
final _phone = RegExp(r'(?:\+?20|0)?1[0125]\d{8}');

/// Arabic-Indic and Persian digits as Latin digits, so every number reads the same.
String latinDigits(String s) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final ch in s.runes.map(String.fromCharCode)) {
    final a = arabic.indexOf(ch);
    final p = persian.indexOf(ch);
    b.write(a >= 0 ? '$a' : (p >= 0 ? '$p' : ch));
  }
  return b.toString().replaceAll('٫', '.').replaceAll('٬', ',');
}

/// The amount inside a token in whole piasters ("450.00جنيه" gives 45000), or null when the
/// token holds no exact amount. Money is never a double here: a third decimal, a comma that is
/// not a thousands separator ("450,50" would read as 45050 pounds), a negative or a zero amount
/// is refused, so the message waits for marking instead of confirming a wrong amount.
int? piastersOf(String token) {
  final t = latinDigits(token);
  final m = _amount.firstMatch(t);
  if (m == null) return null;
  if (m.start > 0 && t[m.start - 1] == '-') return null;
  final rest = t.substring(m.end);
  if (rest.length > 1 && (rest[0] == '.' || rest[0] == ',') && _digit.hasMatch(rest[1])) return null;
  final parts = m[0]!.split('.');
  if (parts.length > 2 || (parts.length == 2 && parts[1].length > 2)) return null;
  final groups = parts[0].split(',');
  if (groups.length > 1 && (groups.first.isEmpty || groups.first.length > 3 || groups.skip(1).any((g) => g.length != 3))) return null;
  final pounds = int.tryParse(groups.join());
  if (pounds == null) return null;
  final piasters = pounds * 100 + (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);
  return piasters > 0 ? piasters : null;
}

/// The mobile number inside a token (+201012345678 or 01012345678 give 01012345678), or null.
String? phoneOf(String token) {
  final t = latinDigits(token);
  for (final m in _phone.allMatches(t)) {
    // A longer digit run (a 12-digit reference starting 01...) is not a mobile: never truncate
    // it into one, or the receipt would carry a sender number nobody sent from.
    if (m.start > 0 && _digit.hasMatch(t[m.start - 1])) continue;
    if (m.end < t.length && _digit.hasMatch(t[m.end])) continue;
    final d = m[0]!.replaceAll('+', '');
    return '0${d.substring(d.length - 10)}';
  }
  return null;
}
