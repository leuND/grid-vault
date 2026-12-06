import 'package:flutter_test/flutter_test.dart';
import 'package:grid_vault/task_parser.dart';
import 'package:grid_vault/task_store.dart';

void main() {
  final baseDate = DateTime(2026, 12, 7); // Monday

  test('parses bulleted multi-line list with durations, times, dates, and calendars', () {
    const input = '''
    - CAD Assignment 2h tomorrow
    * FM class 15:30 110m
    • PCB bench test 1h30m Friday research
    1. LKMM briefing jam 09.00 45m
    2) Watch lecture 3pm besok
    ''';

    final tasks = parseBatchTaskInput(input, defaultDate: baseDate);
    expect(tasks, hasLength(5));

    expect(tasks[0].title, 'CAD Assignment');
    expect(tasks[0].kind, TaskKind.flexibleTask);
    expect(tasks[0].durationMinutes, 120);
    expect(tasks[0].date, DateTime(2026, 12, 8));
    expect(tasks[0].calendar, TaskCalendar.collegeMain);

    expect(tasks[1].title, 'FM class');
    expect(tasks[1].kind, TaskKind.fixedClass);
    expect(tasks[1].startMinutes, 15 * 60 + 30);
    expect(tasks[1].durationMinutes, 110);
    expect(tasks[1].date, baseDate);
    expect(tasks[1].calendar, TaskCalendar.mainSchedule);

    expect(tasks[2].title, 'PCB bench test research');
    expect(tasks[2].kind, TaskKind.flexibleTask);
    expect(tasks[2].durationMinutes, 90);
    expect(tasks[2].date, DateTime(2026, 12, 11)); // Friday from Monday
    expect(tasks[2].calendar, TaskCalendar.research);

    expect(tasks[3].title, 'LKMM briefing');
    expect(tasks[3].kind, TaskKind.fixedClass);
    expect(tasks[3].startMinutes, 9 * 60);
    expect(tasks[3].durationMinutes, 45);
    expect(tasks[3].calendar, TaskCalendar.collegeSides);

    expect(tasks[4].title, 'Watch lecture');
    expect(tasks[4].kind, TaskKind.fixedClass);
    expect(tasks[4].startMinutes, 15 * 60);
    expect(tasks[4].durationMinutes, 60); // default duration
    expect(tasks[4].date, DateTime(2026, 12, 8));
  });

  test('parses semicolon-separated lines and decimal hours', () {
    final tasks = parseBatchTaskInput(
      'CAD Assignment 1.5h; Lab report 90m;   ; - ',
      defaultDate: baseDate,
    );

    expect(tasks, hasLength(2));
    expect(tasks[0].title, 'CAD Assignment');
    expect(tasks[0].durationMinutes, 90);
    expect(tasks[0].calendar, TaskCalendar.collegeMain);

    expect(tasks[1].title, 'Lab report');
    expect(tasks[1].durationMinutes, 90);
    expect(tasks[1].calendar, TaskCalendar.research);
  });

  test('returns empty list for blank or whitespace-only input', () {
    expect(parseBatchTaskInput('   \n  ;  ', defaultDate: baseDate), isEmpty);
  });

  test(
    'strips optional for/selama before durations without touching title words',
    () {
      final tasks = parseBatchTaskInput('''
      CAD Assignment for 3h
      Read paper selama 90m
      Wait for advisor 30m
      Lab setup for 1h30m
      ''', defaultDate: baseDate);

      expect(tasks, hasLength(4));

      expect(tasks[0].title, 'CAD Assignment');
      expect(tasks[0].durationMinutes, 180);
      expect(tasks[0].kind, TaskKind.flexibleTask);

      expect(tasks[1].title, 'Read paper');
      expect(tasks[1].durationMinutes, 90);
      expect(tasks[1].kind, TaskKind.flexibleTask);

      expect(tasks[2].title, 'Wait for advisor');
      expect(tasks[2].durationMinutes, 30);
      expect(tasks[2].kind, TaskKind.flexibleTask);

      expect(tasks[3].title, 'Lab setup');
      expect(tasks[3].durationMinutes, 90);
      expect(tasks[3].calendar, TaskCalendar.research);
    },
  );

  test('parses English and Indonesian time-of-day phrases cleanly', () {
    final tasks = parseBatchTaskInput('''
      Study at the morning 2h
      Standup pagi ini 30m
      Warmup pagi 15m
      Lunch at noon 45m
      Sync midday 1h
      Meeting siang ini 1h
      Nap siang 30m
      Lab in the afternoon 90m
      Jogging sore ini 45m
      Cycling sore 1h
      Read this evening 1h
      CAD Assignment tonight for 3h
      Review malam ini 1h
      Journal malam 30m
      ''', defaultDate: baseDate);

    expect(tasks, hasLength(14));

    final expected = <(String title, int startMinutes, int duration)>[
      ('Study', 9 * 60, 120),
      ('Standup', 9 * 60, 30),
      ('Warmup', 9 * 60, 15),
      ('Lunch', 12 * 60, 45),
      ('Sync', 12 * 60, 60),
      ('Meeting', 12 * 60, 60),
      ('Nap', 12 * 60, 30),
      ('Lab', 14 * 60, 90),
      ('Jogging', 15 * 60 + 30, 45),
      ('Cycling', 15 * 60 + 30, 60),
      ('Read', 19 * 60, 60),
      ('CAD Assignment', 19 * 60, 180),
      ('Review', 19 * 60, 60),
      ('Journal', 19 * 60, 30),
    ];

    for (var i = 0; i < expected.length; i++) {
      expect(tasks[i].title, expected[i].$1);
      expect(tasks[i].kind, TaskKind.fixedClass);
      expect(tasks[i].startMinutes, expected[i].$2);
      expect(tasks[i].durationMinutes, expected[i].$3);
      expect(tasks[i].date, baseDate);
    }
  });

  test(
    'combines time-of-day with dates and prioritizes explicit clock times',
    () {
      final tasks = parseBatchTaskInput('''
      Co Work tomorrow morning for 2h
      Sprint retro Friday on the evening 1h
      Review paper at 15:30 afternoon
      ''', defaultDate: baseDate);

      expect(tasks, hasLength(3));

      expect(tasks[0].title, 'Co Work');
      expect(tasks[0].kind, TaskKind.fixedClass);
      expect(tasks[0].date, DateTime(2026, 12, 8));
      expect(tasks[0].startMinutes, 9 * 60);
      expect(tasks[0].durationMinutes, 120);

      expect(tasks[1].title, 'Sprint retro');
      expect(tasks[1].kind, TaskKind.fixedClass);
      expect(tasks[1].date, DateTime(2026, 12, 11));
      expect(tasks[1].startMinutes, 19 * 60);
      expect(tasks[1].durationMinutes, 60);

      expect(tasks[2].title, 'Review paper afternoon');
      expect(tasks[2].kind, TaskKind.fixedClass);
      expect(tasks[2].date, baseDate);
      expect(tasks[2].startMinutes, 15 * 60 + 30);
      expect(tasks[2].durationMinutes, 60);
    },
  );

  test('infers calendar with academic and research priority before fixedClass fallback', () {
    final tasks = parseBatchTaskInput('''
      CAD Assignment tonight for 3h
      Co Work PSB Project at the morning for 2h
      Calculus 09:00 90m
      Nogogeni CAD 2h
      ''', defaultDate: baseDate);

    expect(tasks, hasLength(4));

    expect(tasks[0].title, 'CAD Assignment');
    expect(tasks[0].kind, TaskKind.fixedClass);
    expect(tasks[0].calendar, TaskCalendar.collegeMain);
    expect(tasks[0].startMinutes, 19 * 60);
    expect(tasks[0].durationMinutes, 180);

    expect(tasks[1].title, 'Co Work PSB Project');
    expect(tasks[1].kind, TaskKind.fixedClass);
    expect(tasks[1].calendar, TaskCalendar.collegeMain);
    expect(tasks[1].startMinutes, 9 * 60);
    expect(tasks[1].durationMinutes, 120);

    expect(tasks[2].title, 'Calculus');
    expect(tasks[2].kind, TaskKind.fixedClass);
    expect(tasks[2].calendar, TaskCalendar.mainSchedule);
    expect(tasks[2].startMinutes, 9 * 60);
    expect(tasks[2].durationMinutes, 90);

    expect(tasks[3].title, 'Nogogeni CAD');
    expect(tasks[3].kind, TaskKind.flexibleTask);
    expect(tasks[3].calendar, TaskCalendar.research);
    expect(tasks[3].durationMinutes, 120);
  });

  test('parses night and late night phrases across prepositions and dates', () {
    final tasks = parseBatchTaskInput('''
      CAD Assignment at night for 3h
      Study tomorrow night 2h
      Debug PCB late night 90m
      ''', defaultDate: baseDate);

    expect(tasks, hasLength(3));

    expect(tasks[0].title, 'CAD Assignment');
    expect(tasks[0].kind, TaskKind.fixedClass);
    expect(tasks[0].date, baseDate);
    expect(tasks[0].startMinutes, 19 * 60);
    expect(tasks[0].durationMinutes, 180);
    expect(tasks[0].calendar, TaskCalendar.collegeMain);

    expect(tasks[1].title, 'Study');
    expect(tasks[1].kind, TaskKind.fixedClass);
    expect(tasks[1].date, DateTime(2026, 12, 8));
    expect(tasks[1].startMinutes, 19 * 60);
    expect(tasks[1].durationMinutes, 120);
    expect(tasks[1].calendar, TaskCalendar.collegeMain);

    expect(tasks[2].title, 'Debug PCB');
    expect(tasks[2].kind, TaskKind.fixedClass);
    expect(tasks[2].date, baseDate);
    expect(tasks[2].startMinutes, 22 * 60);
    expect(tasks[2].durationMinutes, 90);
    expect(tasks[2].calendar, TaskCalendar.research);
  });

  test('preserves leading decimal durations and dot-format times while stripping numbered bullets', () {
    final tasks = parseBatchTaskInput('''
      1.5h study
      09.30 Physics
      1. First bullet 30m
      ''', defaultDate: baseDate);

    expect(tasks, hasLength(3));

    expect(tasks[0].title, 'study');
    expect(tasks[0].kind, TaskKind.flexibleTask);
    expect(tasks[0].durationMinutes, 90);

    expect(tasks[1].title, 'Physics');
    expect(tasks[1].kind, TaskKind.fixedClass);
    expect(tasks[1].startMinutes, 9 * 60 + 30);

    expect(tasks[2].title, 'First bullet');
    expect(tasks[2].kind, TaskKind.flexibleTask);
    expect(tasks[2].durationMinutes, 30);
  });

  test(
    'parses 24h time ranges and preserves explicit durations when given',
    () {
      final tasks = parseBatchTaskInput('''
      Physics 09:00-11:00
      Study from 10:00 to 12:00
      Lab 14.00–16.30
      Review 09:00-11:00 45m
      ''', defaultDate: baseDate);

      expect(tasks, hasLength(4));

      expect(tasks[0].title, 'Physics');
      expect(tasks[0].kind, TaskKind.fixedClass);
      expect(tasks[0].startMinutes, 9 * 60);
      expect(tasks[0].durationMinutes, 120);

      expect(tasks[1].title, 'Study');
      expect(tasks[1].kind, TaskKind.fixedClass);
      expect(tasks[1].startMinutes, 10 * 60);
      expect(tasks[1].durationMinutes, 120);

      expect(tasks[2].title, 'Lab');
      expect(tasks[2].kind, TaskKind.fixedClass);
      expect(tasks[2].startMinutes, 14 * 60);
      expect(tasks[2].durationMinutes, 150);

      expect(tasks[3].title, 'Review');
      expect(tasks[3].kind, TaskKind.fixedClass);
      expect(tasks[3].startMinutes, 9 * 60);
      expect(tasks[3].durationMinutes, 45);
    },
  );

  test('strips for/on prepositions before today and tomorrow', () {
    final tasks = parseBatchTaskInput('''
      CAD Assignment for tomorrow
      Meeting on today
      ''', defaultDate: baseDate);

    expect(tasks, hasLength(2));

    expect(tasks[0].title, 'CAD Assignment');
    expect(tasks[0].date, DateTime(2026, 12, 8));

    expect(tasks[1].title, 'Meeting');
    expect(tasks[1].date, baseDate);
  });
}
