// When Home offers a year (board 41; the Android app's RecapRules): from 1 December
// this year's, so far, and until 8 January last year's, the final run.
import 'package:encore_core/encore_tokens.dart';

(int, int) _monthDay(String day) {
  final parts = day.split('-');
  return (int.parse(parts[0]), int.parse(parts[1]));
}

/// The year whose story Home offers on [day], or null.
int? seasonYear(DateTime day) {
  final (month, first) = _monthDay(EncoreTokens.recap.timeline.soFarFrom);
  if (day.month == month && day.day >= first) return day.year;
  return inFinalRun(day) ? day.year - 1 : null;
}

/// 1 to 8 January, when late plays may still arrive.
bool inFinalRun(DateTime day) {
  final (month, last) = _monthDay(EncoreTokens.recap.timeline.lockedFrom);
  return day.month == month && day.day <= last;
}
