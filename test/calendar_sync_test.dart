import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grid_vault/calendar_sync.dart';
import 'package:grid_vault/day_planner.dart';
import 'package:grid_vault/task_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeCalendarSyncService implements CalendarSyncService {
  _FakeCalendarSyncService({Map<TaskCalendar, RemoteCalendar>? calendars})
    : calendars =
          calendars ??
          const {
            TaskCalendar.mainSchedule: RemoteCalendar(
              id: 'cal-main',
              summary: 'Main Schedule',
            ),
            TaskCalendar.collegeMain: RemoteCalendar(
              id: 'cal-college-main',
              summary: 'College | Main',
            ),
            TaskCalendar.collegeSides: RemoteCalendar(
              id: 'cal-college-sides',
              summary: 'College | Sides',
            ),
            TaskCalendar.research: RemoteCalendar(
              id: 'cal-research',
              summary: 'Research',
            ),
          };

  CalendarSyncAccount? account = const CalendarSyncAccount(
    email: 'nuel@example.com',
  );
  final Map<TaskCalendar, RemoteCalendar> calendars;
  final List<(CalendarDraftEvent draft, String targetCalendarId)> upserts = [];
  int _nextEventNumber = 1;

  @override
  Future<CalendarSyncAccount?> currentAccount() async => account;

  @override
  Future<CalendarSyncAccount?> signIn() async => account;

  @override
  Future<void> signOut() async {
    account = null;
  }

  @override
  Future<Map<TaskCalendar, RemoteCalendar>> fetchAllowedCalendars() async {
    return calendars;
  }

  @override
  Future<List<RemoteCalendarEvent>> fetchEventsForRange({
    required DateTime start,
    required DateTime end,
  }) async => const [];

  @override
  Future<({String eventId, String calendarId, bool updated})> upsertEvent({
    required CalendarDraftEvent draft,
    required String targetCalendarId,
  }) async {
    upserts.add((draft, targetCalendarId));
    if (draft.task.googleEventId != null &&
        draft.task.googleCalendarId == targetCalendarId) {
      return (
        eventId: draft.task.googleEventId!,
        calendarId: targetCalendarId,
        updated: true,
      );
    }
    final eventId = 'evt-${_nextEventNumber++}';
    return (eventId: eventId, calendarId: targetCalendarId, updated: false);
  }

  @override
  Future<void> deleteEvent({
    required String eventId,
    required String calendarId,
  }) async {}

  @override
  Future<RemoteCalendarEvent> updateExternalEvent({
    required RemoteCalendarEvent existing,
    required String title,
    required DateTime start,
    required DateTime end,
    required TaskCalendar targetCalendar,
  }) async {
    return RemoteCalendarEvent(
      eventId: existing.eventId,
      calendarId: calendars[targetCalendar]?.id ?? existing.calendarId,
      calendar: targetCalendar,
      title: title,
      start: start,
      end: end,
    );
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late String dbPath;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('grid_sync_test_');
    dbPath = p.join(tempDir.path, 'grid_tasks.db');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('buildCalendarDrafts excludes breaks, handles past-midnight rollover, and flags updates', () {
    final date = DateTime(2026, 12, 6);
    final fixed = GridTask(
      id: 1,
      title: 'FM Lecture',
      kind: TaskKind.fixedClass,
      date: date,
      startMinutes: 930,
      durationMinutes: 110,
      calendar: TaskCalendar.mainSchedule,
      googleEventId: 'existing-evt',
      googleCalendarId: 'cal-main',
    );
    final lateFlex = GridTask(
      id: 2,
      title: 'CAD Assignment',
      kind: TaskKind.flexibleTask,
      date: date,
      durationMinutes: 90,
      calendar: TaskCalendar.collegeMain,
    );

    final plan = DayPlan(
      blocks: [
        ScheduleBlock(
          startMinutes: 930,
          endMinutes: 1040,
          title: fixed.title,
          kind: ScheduleBlockKind.fixedClass,
          task: fixed,
        ),
        const ScheduleBlock(
          startMinutes: 1040,
          endMinutes: 1055,
          title: 'Short break',
          kind: ScheduleBlockKind.breakBlock,
        ),
        ScheduleBlock(
          startMinutes: 1420, // 23:40
          endMinutes: 1510, // 01:10 next day
          title: lateFlex.title,
          kind: ScheduleBlockKind.focusSession,
          task: lateFlex,
        ),
      ],
      unscheduled: const [],
    );

    final drafts = buildCalendarDrafts(date, plan);
    expect(drafts, hasLength(2));

    expect(drafts[0].title, 'FM Lecture');
    expect(drafts[0].start, DateTime(2026, 12, 6, 15, 30));
    expect(drafts[0].end, DateTime(2026, 12, 6, 17, 20));
    expect(drafts[0].isUpdate, isTrue);

    expect(drafts[1].title, 'CAD Assignment');
    expect(drafts[1].start, DateTime(2026, 12, 6, 23, 40));
    expect(drafts[1].end, DateTime(2026, 12, 7, 1, 10));
    expect(drafts[1].isUpdate, isFalse);
  });

  test('formatRfc3339Local and buildGoogleEventPayload omit location and include valid offset', () {
    final date = DateTime(2026, 12, 6);
    final start = DateTime(2026, 12, 6, 9, 0);
    final end = DateTime(2026, 12, 6, 10, 30);
    final draft = CalendarDraftEvent(
      task: GridTask(
        id: 1,
        title: 'Nogogeni bench test',
        kind: TaskKind.flexibleTask,
        date: date,
        durationMinutes: 90,
        calendar: TaskCalendar.research,
      ),
      title: 'Nogogeni bench test',
      start: start,
      end: end,
      calendar: TaskCalendar.research,
      isUpdate: false,
    );

    final rfcStart = formatRfc3339Local(start);
    expect(
      RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(Z|[+-]\d{2}:\d{2})$')
          .hasMatch(rfcStart),
      isTrue,
    );

    final payload = buildGoogleEventPayload(draft);
    expect(payload['summary'], 'Nogogeni bench test');
    expect(payload.containsKey('location'), isFalse);
    expect(payload['start'], {'dateTime': formatRfc3339Local(start)});
    expect(payload['end'], {'dateTime': formatRfc3339Local(end)});
  });

  test('publishCalendarDrafts creates, updates in place, skips unchecked, persists links, and reports missing calendars', () async {
    final store = TaskStore(databasePath: dbPath);
    addTearDown(store.close);

    final date = DateTime(2026, 12, 6);
    final task1 = await store.add(
      GridTask(
        title: 'Lecture',
        kind: TaskKind.fixedClass,
        date: date,
        startMinutes: 480,
        durationMinutes: 60,
        calendar: TaskCalendar.mainSchedule,
      ),
    );
    final task2 = await store.add(
      GridTask(
        title: 'Lab Prep',
        kind: TaskKind.flexibleTask,
        date: date,
        durationMinutes: 60,
        calendar: TaskCalendar.collegeMain,
      ),
    );
    final task3 = await store.add(
      GridTask(
        title: 'PCB Soldering',
        kind: TaskKind.flexibleTask,
        date: date,
        durationMinutes: 90,
        calendar: TaskCalendar.research,
      ),
    );

    final service = _FakeCalendarSyncService(
      calendars: const {
        TaskCalendar.mainSchedule: RemoteCalendar(
          id: 'cal-main',
          summary: 'Main Schedule',
        ),
        TaskCalendar.collegeMain: RemoteCalendar(
          id: 'cal-college-main',
          summary: 'College | Main',
        ),
      },
    );

    final drafts = [
      CalendarDraftEvent(
        task: task1,
        title: task1.title,
        start: DateTime(2026, 12, 6, 8, 0),
        end: DateTime(2026, 12, 6, 9, 0),
        calendar: task1.calendar,
        isUpdate: false,
        selected: true,
      ),
      CalendarDraftEvent(
        task: task2,
        title: task2.title,
        start: DateTime(2026, 12, 6, 9, 15),
        end: DateTime(2026, 12, 6, 10, 15),
        calendar: task2.calendar,
        isUpdate: false,
        selected: false, // skipped
      ),
      CalendarDraftEvent(
        task: task3,
        title: task3.title,
        start: DateTime(2026, 12, 6, 10, 30),
        end: DateTime(2026, 12, 6, 12, 0),
        calendar: task3.calendar,
        isUpdate: false,
        selected: true, // missing Research calendar
      ),
    ];

    final firstResult = await publishCalendarDrafts(
      drafts: drafts,
      service: service,
      store: store,
    );
    expect(firstResult.created, 1);
    expect(firstResult.updated, 0);
    expect(firstResult.skipped, 1);
    expect(firstResult.errors, hasLength(1));
    expect(firstResult.errors.single, contains('Research'));

    final afterFirst = await store.loadAll();
    final saved1 = afterFirst.firstWhere((t) => t.id == task1.id);
    expect(saved1.googleEventId, 'evt-1');
    expect(saved1.googleCalendarId, 'cal-main');

    // Re-publishing linked task1 should update in place instead of creating.
    final secondResult = await publishCalendarDrafts(
      drafts: [
        CalendarDraftEvent(
          task: saved1,
          title: saved1.title,
          start: DateTime(2026, 12, 6, 8, 0),
          end: DateTime(2026, 12, 6, 9, 0),
          calendar: saved1.calendar,
          isUpdate: true,
          selected: true,
        ),
      ],
      service: service,
      store: store,
    );
    expect(secondResult.created, 0);
    expect(secondResult.updated, 1);
    expect(secondResult.skipped, 0);
    expect(secondResult.errors, isEmpty);
  });

  test('externalBlocksForDate converts timed events, clamps midnight spans, skips all-day, and buildCalendarDrafts skips externalEvent', () {
    final date = DateTime(2026, 12, 6);
    final events = [
      RemoteCalendarEvent(
        eventId: 'all-day-1',
        calendarId: 'cal-main',
        calendar: TaskCalendar.mainSchedule,
        title: 'Campus Holiday',
        start: DateTime(2026, 12, 6),
        end: DateTime(2026, 12, 7),
        isAllDay: true,
      ),
      RemoteCalendarEvent(
        eventId: 'overnight-1',
        calendarId: 'cal-research',
        calendar: TaskCalendar.research,
        title: 'Late Lab Run',
        start: DateTime(2026, 12, 6, 22, 30),
        end: DateTime(2026, 12, 7, 1, 0),
      ),
      RemoteCalendarEvent(
        eventId: 'other-day',
        calendarId: 'cal-main',
        calendar: TaskCalendar.mainSchedule,
        title: 'Tomorrow Meeting',
        start: DateTime(2026, 12, 7, 10, 0),
        end: DateTime(2026, 12, 7, 11, 0),
      ),
    ];

    final blocks = externalBlocksForDate(date, events);
    expect(blocks, hasLength(1));
    expect(blocks.single.kind, ScheduleBlockKind.externalEvent);
    expect(blocks.single.title, 'Late Lab Run');
    expect(blocks.single.calendar, TaskCalendar.research);
    expect(blocks.single.startMinutes, 22 * 60 + 30);
    expect(blocks.single.endMinutes, 1440);

    final plan = DayPlan(blocks: blocks, unscheduled: const []);
    expect(buildCalendarDrafts(date, plan), isEmpty);
  });
  test(
    'filterExternalCalendarEvents drops all-day events and linked local tasks',
    () {
      final date = DateTime(2026, 12, 6);
      final localTasks = [
        GridTask(
          id: 1,
          title: 'FM Lecture',
          kind: TaskKind.fixedClass,
          date: date,
          startMinutes: 540,
          durationMinutes: 60,
          googleEventId: 'evt-linked',
          googleCalendarId: 'cal-main',
        ),
      ];
      final remoteEvents = [
        RemoteCalendarEvent(
          eventId: 'evt-linked',
          calendarId: 'cal-main',
          calendar: TaskCalendar.mainSchedule,
          title: 'FM Lecture',
          start: DateTime(2026, 12, 6, 9, 0),
          end: DateTime(2026, 12, 6, 10, 0),
        ),
        RemoteCalendarEvent(
          eventId: 'evt-all-day',
          calendarId: 'cal-main',
          calendar: TaskCalendar.mainSchedule,
          title: 'Holiday',
          start: date,
          end: DateTime(2026, 12, 7),
          isAllDay: true,
        ),
        RemoteCalendarEvent(
          eventId: 'evt-external',
          calendarId: 'cal-research',
          calendar: TaskCalendar.research,
          title: 'Lab Sync',
          start: DateTime(2026, 12, 6, 13, 0),
          end: DateTime(2026, 12, 6, 14, 0),
        ),
      ];

      final filtered = filterExternalCalendarEvents(remoteEvents, localTasks);
      expect(filtered, hasLength(1));
      expect(filtered.single.eventId, 'evt-external');
    },
  );
}
