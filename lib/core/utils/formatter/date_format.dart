/// The server sends wall-clock times in UTC+3 with no offset ("2026-11-19T16:11:56").
/// Such values are read as UTC+3 and converted to the device's time zone; values that
/// carry `Z` or an offset are used as they are, and date-only values are left alone.
const Duration serverUtcOffset = Duration(hours: 3);

DateTime? parseServerDate(String? raw) {
  final s = raw?.trim() ?? '';
  if (s.isEmpty) return null;
  final parsed = DateTime.tryParse(s);
  if (parsed == null) return null;
  final hasTime = s.length > 10;
  final hasZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(s);
  if (!hasTime) return parsed;
  if (hasZone) return parsed.toLocal();
  return DateTime.utc(parsed.year, parsed.month, parsed.day, parsed.hour, parsed.minute,
          parsed.second, parsed.millisecond, parsed.microsecond)
      .subtract(serverUtcOffset)
      .toLocal();
}

const _arabicMonths = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', //
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];

/// Arabic month name with Western digits, e.g. "30 أكتوبر 2026".
String _arabicDay(DateTime date) => '${date.day} ${_arabicMonths[date.month - 1]} ${date.year}';

/// 12-hour time with ص / م, e.g. "1:20 م".
String _arabicTime(DateTime date) {
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${date.hour < 12 ? 'ص' : 'م'}';
}

/// Date only, e.g. "30 أكتوبر 2026".
String formatArabicDate(String? dateTimeStr) {
  if (dateTimeStr == null || dateTimeStr.isEmpty) return '';
  final date = parseServerDate(dateTimeStr);
  return date == null ? dateTimeStr : _arabicDay(date);
}

/// Same as [formatArabicDate] for a value that is already a device-time [DateTime].
String formatArabicDateOf(DateTime date) => _arabicDay(date.toLocal());

String getTodayNameInArabic() {
  final now = DateTime.now();
  const daysInArabic = [
    'الاثنين', // Monday
    'الثلاثاء',
    'الأربعاء',
    'الخميس',
    'الجمعة',
    'السبت',
    'الأحد',
  ];

  // DateTime.weekday: Monday = 1, Sunday = 7
  return daysInArabic[now.weekday - 1];
}

/// Date + time, e.g. "30 أكتوبر 2026 - 1:20 م".
String formatArabicDateTime(String? dateTimeStr) {
  if (dateTimeStr == null || dateTimeStr.isEmpty) return '';
  final date = parseServerDate(dateTimeStr);
  return date == null ? dateTimeStr : formatArabicDateTimeOf(date);
}

/// Time only in device time, e.g. "1:20 م".
String formatArabicTime(DateTime date) => _arabicTime(date.toLocal());

/// Same as [formatArabicDateTime] for a value that is already a device-time [DateTime].
String formatArabicDateTimeOf(DateTime date) {
  final local = date.toLocal();
  return '${_arabicDay(local)} - ${_arabicTime(local)}';
}

const _arabicWeekdays = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];

/// Chat day separator like WhatsApp: «اليوم», «أمس», the weekday within a week, else the date.
String chatDayLabel(DateTime date) {
  final local = date.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'اليوم';
  if (diff == 1) return 'أمس';
  if (diff > 1 && diff < 7) return _arabicWeekdays[local.weekday - 1];
  return _arabicDay(local);
}

/// True when [a] and [b] fall on different days in device time.
bool isDifferentDay(DateTime a, DateTime b) {
  final x = a.toLocal(), y = b.toLocal();
  return x.year != y.year || x.month != y.month || x.day != y.day;
}
