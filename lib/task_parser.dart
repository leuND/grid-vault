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

final _bulletPrefixRe = RegExp(r'^\s*(?:[-*•]+\s*|\d+[.)]\s+)');
final _comboDurationRe = RegExp(
  r'(?:\b(?:for|selama)\s+)?\b(\d+)\s*(?:hours?|hrs?|jam|h)\s*(\d+)\s*(?:minutes?|mins?|menit|m)\b',
  caseSensitive: false,
);
final _hourDurationRe = RegExp(
  r'(?:\b(?:for|selama)\s+)?\b(\d+(?:[.,]\d+)?)\s*(?:hours?|hrs?|jam|h)\b',
  caseSensitive: false,
);
final _minDurationRe = RegExp(
  r'(?:\b(?:for|selama)\s+)?\b(\d+)\s*(?:minutes?|mins?|menit|m)\b',
  caseSensitive: false,
);
final _range24TimeRe = RegExp(
  r'(?:\b(?:from|dari)\s+)?\b(\d{1,2})[:.](\d{2})\s*(?:-|–|to|sampai)\s*(\d{1,2})[:.](\d{2})\b',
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
const _timeOfDayMinutes = <String, int>{
  'morning': 9 * 60,
  'pagi ini': 9 * 60,
  'pagi': 9 * 60,
  'noon': 12 * 60,
  'midday': 12 * 60,
  'siang ini': 12 * 60,
  'siang': 12 * 60,
  'afternoon': 14 * 60,
  'sore ini': 15 * 60 + 30,
  'sore': 15 * 60 + 30,
  'evening': 19 * 60,
  'tonight': 19 * 60,
  'late night': 22 * 60,
  'night': 19 * 60,
  'malam ini': 19 * 60,
  'malam': 19 * 60,
};
final _timeOfDayRe = RegExp(
  r'(?:\b(?:at\s+the|in\s+the|on\s+the|at|on|in|this)\s+)?\b(' +
      _timeOfDayMinutes.keys.map((k) => k.replaceAll(' ', r'\s+')).join('|') +
      r')\b',
  caseSensitive: false,
);
final _todayRe = RegExp(
  r'(?:\b(?:for|on)\s+)?\b(?:today|hari\s+ini)\b',
  caseSensitive: false,
);
final _tomorrowRe = RegExp(
  r'(?:\b(?:for|on)\s+)?\b(?:tomorrow|tmrw|besok)\b',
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
  var hasExplicitDuration = false;
  final comboMatch = _comboDurationRe.firstMatch(working);
  if (comboMatch != null) {
    final hours = int.parse(comboMatch.group(1)!);
    final mins = int.parse(comboMatch.group(2)!);
    final total = hours * 60 + mins;
    if (total > 0) {
      durationMinutes = total;
      hasExplicitDuration = true;
      working = _removeMatch(working, comboMatch);
    }
  } else {
    final hourMatch = _hourDurationRe.firstMatch(working);
    if (hourMatch != null) {
      final rawNum = hourMatch.group(1)!.replaceAll(',', '.');
      final parsedHours = double.tryParse(rawNum);
      if (parsedHours != null && parsedHours > 0) {
        durationMinutes = (parsedHours * 60).round();
        hasExplicitDuration = true;
        working = _removeMatch(working, hourMatch);
      }
    } else {
      final minMatch = _minDurationRe.firstMatch(working);
      if (minMatch != null) {
        final mins = int.tryParse(minMatch.group(1)!);
        if (mins != null && mins > 0) {
          durationMinutes = mins;
          hasExplicitDuration = true;
          working = _removeMatch(working, minMatch);
        }
      }
    }
  }

  int? startMinutes;
  final rangeMatch = _range24TimeRe.firstMatch(working);
  if (rangeMatch != null) {
    final sHour = int.parse(rangeMatch.group(1)!);
    final sMin = int.parse(rangeMatch.group(2)!);
    final eHour = int.parse(rangeMatch.group(3)!);
    final eMin = int.parse(rangeMatch.group(4)!);
    if (sHour >= 0 &&
        sHour < 24 &&
        sMin >= 0 &&
        sMin < 60 &&
        eHour >= 0 &&
        eHour < 24 &&
        eMin >= 0 &&
        eMin < 60) {
      final start = sHour * 60 + sMin;
      final end = eHour * 60 + eMin;
      if (end > start) {
        startMinutes = start;
        working = _removeMatch(working, rangeMatch);
        if (!hasExplicitDuration) {
          durationMinutes = end - start;
        }
      }
    }
  }

  if (startMinutes == null) {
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
  }

  if (startMinutes == null) {
    final timeOfDayMatch = _timeOfDayRe.firstMatch(working);
    if (timeOfDayMatch != null) {
      final token = timeOfDayMatch
          .group(1)!
          .toLowerCase()
          .replaceAll(RegExp(r'\s+'), ' ');
      final minutes = _timeOfDayMinutes[token];
      if (minutes != null) {
        startMinutes = minutes;
        working = _removeMatch(working, timeOfDayMatch);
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
  if (RegExp(
    r'\b(research|nogogeni|anargya|bayucaraka|antasena|pcb|lab|embedded|hardware)\b|\bedge\s+ml\b',
  ).hasMatch(lower)) {
    return TaskCalendar.research;
  }
  if (RegExp(r'\b(sides|lkmm|kaderisasi|panitia|committee|org|hima|bem|ukm)\b')
      .hasMatch(lower)) {
    return TaskCalendar.collegeSides;
  }
  if (RegExp(
    r'\b(assignment|tugas|homework|hw|quiz|kuis|exam|uts|uas|study|belajar|project|proyek|cowork|coursework|report|laporan|paper|slides|presentation|presentasi|review|reading)\b|\bco[\s-]?work\b',
  ).hasMatch(lower)) {
    return TaskCalendar.collegeMain;
  }
  if (RegExp(
        r'\b(class|kelas|lecture|kuliah|main schedule|meeting|rapat|meal|lunch|dinner|breakfast|makan|gym|church|gereja|transit)\b',
      ).hasMatch(lower) ||
      kind == TaskKind.fixedClass) {
    return TaskCalendar.mainSchedule;
  }
  return TaskCalendar.collegeMain;
}
