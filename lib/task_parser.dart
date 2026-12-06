import 'task_store.dart';

const _weekdayTokens = <String, int>{
  'mon': DateTime.monday,
  'monday': DateTime.monday,
  'senin': DateTime.monday,
  'tue': DateTime.tuesday,
  'tues': DateTime.tuesday,
  'tuesday': DateTime.tuesday,
  'selasa': DateTime.tuesday,
  'wed': DateTime.wednesday,
  'wednesday': DateTime.wednesday,
  'rabu': DateTime.wednesday,
  'thu': DateTime.thursday,
  'thur': DateTime.thursday,
  'thurs': DateTime.thursday,
  'thursday': DateTime.thursday,
  'kamis': DateTime.thursday,
  'fri': DateTime.friday,
  'friday': DateTime.friday,
  'jumat': DateTime.friday,
  'sat': DateTime.saturday,
  'saturday': DateTime.saturday,
  'sabtu': DateTime.saturday,
  'sun': DateTime.sunday,
  'sunday': DateTime.sunday,
  'minggu': DateTime.sunday,
};

final _bulletPrefixRe = RegExp(r'^\s*(?:[-*•]+|\d+[.)])\s*');
final _comboDurationRe = RegExp(
  r'\b(\d+)\s*(?:hours?|hrs?|jam|h)\s*(\d+)\s*(?:minutes?|mins?|menit|m)\b',
  caseSensitive: false,
);
final _hourDurationRe = RegExp(
  r'\b(\d+(?:[.,]\d+)?)\s*(?:hours?|hrs?|jam|h)\b',
  caseSensitive: false,
);
final _minDurationRe = RegExp(
  r'\b(\d+)\s*(?:minutes?|mins?|menit|m)\b',
  caseSensitive: false,
);
final _ampmTimeRe = RegExp(
  r'(?:\b(?:at|jam)\s+|@\s*)?\b(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm)\b',
  caseSensitive: false,
);
final _clock24TimeRe = RegExp(
  r'(?:\b(?:at|jam)\s+|@\s*)?\b(\d{1,2})[:.](\d{2})\b',
  caseSensitive: false,
);
final _todayRe = RegExp(r'\b(?:today|hari\s+ini)\b', caseSensitive: false);
final _tomorrowRe = RegExp(
  r'\b(?:tomorrow|tmrw|besok)\b',
  caseSensitive: false,
);
final _weekdayRe = RegExp(
  r'(?:\bon\s+)?\b(' + _weekdayTokens.keys.join('|') + r')\b',
  caseSensitive: false,
);

List<GridTask> parseBatchTaskInput(
  String rawInput, {
  required DateTime defaultDate,
  int defaultDurationMinutes = 60,
}) {
  final normalizedDefaultDate = DateTime(
    defaultDate.year,
    defaultDate.month,
    defaultDate.day,
  );
  final segments = rawInput.split(RegExp(r'[\n;]+'));
  final tasks = <GridTask>[];

  for (final segment in segments) {
    final task = _parseSingleSegment(
      segment,
      defaultDate: normalizedDefaultDate,
      defaultDurationMinutes: defaultDurationMinutes,
    );
    if (task != null) {
      tasks.add(task);
    }
  }

  return tasks;
}

GridTask? _parseSingleSegment(
  String rawSegment, {
  required DateTime defaultDate,
  required int defaultDurationMinutes,
}) {
  var working = rawSegment.replaceFirst(_bulletPrefixRe, '').trim();
  if (working.isEmpty) return null;

  var durationMinutes = defaultDurationMinutes;
  final comboMatch = _comboDurationRe.firstMatch(working);
  if (comboMatch != null) {
    final hours = int.parse(comboMatch.group(1)!);
    final mins = int.parse(comboMatch.group(2)!);
    final total = hours * 60 + mins;
    if (total > 0) {
      durationMinutes = total;
      working = _removeMatch(working, comboMatch);
    }
  } else {
    final hourMatch = _hourDurationRe.firstMatch(working);
    if (hourMatch != null) {
      final rawNum = hourMatch.group(1)!.replaceAll(',', '.');
      final parsedHours = double.tryParse(rawNum);
      if (parsedHours != null && parsedHours > 0) {
        durationMinutes = (parsedHours * 60).round();
        working = _removeMatch(working, hourMatch);
      }
    } else {
      final minMatch = _minDurationRe.firstMatch(working);
      if (minMatch != null) {
        final mins = int.tryParse(minMatch.group(1)!);
        if (mins != null && mins > 0) {
          durationMinutes = mins;
          working = _removeMatch(working, minMatch);
        }
      }
    }
  }

  int? startMinutes;
  final ampmMatch = _ampmTimeRe.firstMatch(working);
  if (ampmMatch != null) {
    var hour = int.parse(ampmMatch.group(1)!);
    final minute = ampmMatch.group(2) != null
        ? int.parse(ampmMatch.group(2)!)
        : 0;
    final period = ampmMatch.group(3)!.toLowerCase();
    if (hour >= 1 && hour <= 12 && minute >= 0 && minute < 60) {
      if (period == 'am') {
        if (hour == 12) hour = 0;
      } else {
        if (hour != 12) hour += 12;
      }
      startMinutes = hour * 60 + minute;
      working = _removeMatch(working, ampmMatch);
    }
  } else {
    final clockMatch = _clock24TimeRe.firstMatch(working);
    if (clockMatch != null) {
      final hour = int.parse(clockMatch.group(1)!);
      final minute = int.parse(clockMatch.group(2)!);
      if (hour >= 0 && hour < 24 && minute >= 0 && minute < 60) {
        startMinutes = hour * 60 + minute;
        working = _removeMatch(working, clockMatch);
      }
    }
  }

  var date = defaultDate;
  final tomorrowMatch = _tomorrowRe.firstMatch(working);
  if (tomorrowMatch != null) {
    date = DateTime(defaultDate.year, defaultDate.month, defaultDate.day + 1);
    working = _removeMatch(working, tomorrowMatch);
  } else {
    final todayMatch = _todayRe.firstMatch(working);
    if (todayMatch != null) {
      date = defaultDate;
      working = _removeMatch(working, todayMatch);
    } else {
      final weekdayMatch = _weekdayRe.firstMatch(working);
      if (weekdayMatch != null) {
        final token = weekdayMatch.group(1)!.toLowerCase();
        final targetWeekday = _weekdayTokens[token];
        if (targetWeekday != null) {
          final offset = (targetWeekday - defaultDate.weekday + 7) % 7;
          date = DateTime(
            defaultDate.year,
            defaultDate.month,
            defaultDate.day + offset,
          );
          working = _removeMatch(working, weekdayMatch);
        }
      }
    }
  }

  final cleanedTitle = working
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\s,:.-]+|[\s,:.-]+$'), '')
      .trim();
  if (cleanedTitle.isEmpty) return null;

  final kind = startMinutes != null
      ? TaskKind.fixedClass
      : TaskKind.flexibleTask;
  final calendar = _inferCalendar(cleanedTitle, kind: kind);

  return GridTask(
    title: cleanedTitle,
    kind: kind,
    date: date,
    startMinutes: startMinutes,
    durationMinutes: durationMinutes,
    calendar: calendar,
  );
}

String _removeMatch(String source, RegExpMatch match) {
  return '${source.substring(0, match.start)} ${source.substring(match.end)}';
}

TaskCalendar _inferCalendar(String title, {required TaskKind kind}) {
  final lower = title.toLowerCase();
  if (RegExp(r'\b(research|nogogeni|anargya|bayucaraka|antasena|pcb|lab)\b')
      .hasMatch(lower)) {
    return TaskCalendar.research;
  }
  if (RegExp(r'\b(sides|lkmm|kaderisasi|panitia|committee|org)\b')
      .hasMatch(lower)) {
    return TaskCalendar.collegeSides;
  }
  if (RegExp(r'\b(class|kelas|lecture|kuliah|main schedule)\b')
          .hasMatch(lower) ||
      kind == TaskKind.fixedClass) {
    return TaskCalendar.mainSchedule;
  }
  return TaskCalendar.collegeMain;
}
