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
}
