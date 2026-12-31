/// "30/09/2026".
String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/'
    '${d.month.toString().padLeft(2, '0')}/'
    '${d.year}';

const _months = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', //
  'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];

/// "Septiembre 2026".
String formatMonth(DateTime month) =>
    '${_months[month.month - 1]} ${month.year}';

/// "septiembre", para usar en medio de una frase.
String monthName(DateTime month) => _months[month.month - 1].toLowerCase();

/// "Hoy", "Ayer" o la fecha.
String relativeDate(DateTime date) {
  final now = DateTime.now();
  bool isDay(DateTime day) =>
      date.year == day.year && date.month == day.month && date.day == day.day;
  if (isDay(now)) return 'Hoy';
  if (isDay(DateTime(now.year, now.month, now.day - 1))) return 'Ayer';
  return formatDate(date);
}
