import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:grid_vault/calendar_sync.dart';
import 'package:grid_vault/day_planner.dart';
import 'package:grid_vault/task_store.dart';
import 'package:http/http.dart' as http;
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
  List<RemoteCalendarEvent> remoteEvents = const [];
  DateTime nextUpsertUpdatedAt = DateTime.utc(2026, 12, 6, 12, 0, 0);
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
  }) async => remoteEvents;

  @override
  Future<
    ({String eventId, String calendarId, bool updated, DateTime updatedAt})
  >
  upsertEvent({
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
        updatedAt: nextUpsertUpdatedAt,
      );
    }
    final eventId = 'evt-${_nextEventNumber++}';
    return (
      eventId: eventId,
      calendarId: targetCalendarId,
      updated: false,
      updatedAt: nextUpsertUpdatedAt,
    );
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
    expect(saved1.updatedAt, service.nextUpsertUpdatedAt);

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

  test('buildCalendarDrafts skips inSyncTaskIds and matching remote events while keeping shifted slots', () {
    final date = DateTime(2026, 12, 6);
    final syncedTask = GridTask(
      id: 1,
      title: 'Synced Class',
      kind: TaskKind.fixedClass,
      date: date,
      startMinutes: 540,
      durationMinutes: 60,
      calendar: TaskCalendar.mainSchedule,
      googleEventId: 'evt-1',
      googleCalendarId: 'cal-main',
    );
    final unchangedFlex = GridTask(
      id: 2,
      title: 'CAD Assignment',
      kind: TaskKind.flexibleTask,
      date: date,
      durationMinutes: 180,
      calendar: TaskCalendar.collegeMain,
      googleEventId: 'evt-2',
      googleCalendarId: 'cal-college-main',
    );
    final shiftedFlex = GridTask(
      id: 3,
      title: 'Reading',
      kind: TaskKind.flexibleTask,
      date: date,
      durationMinutes: 60,
      calendar: TaskCalendar.collegeSides,
      googleEventId: 'evt-3',
      googleCalendarId: 'cal-college-sides',
    );
    final newUnlinked = GridTask(
      id: 4,
      title: 'New Task',
      kind: TaskKind.flexibleTask,
      date: date,
      durationMinutes: 45,
      calendar: TaskCalendar.research,
    );

    final plan = DayPlan(
      blocks: [
        ScheduleBlock(
          startMinutes: 540,
          endMinutes: 600,
          title: syncedTask.title,
          kind: ScheduleBlockKind.fixedClass,
          task: syncedTask,
        ),
        ScheduleBlock(
          startMinutes: 615, // 10:15
          endMinutes: 795, // 13:15
          title: unchangedFlex.title,
          kind: ScheduleBlockKind.focusSession,
          task: unchangedFlex,
        ),
        ScheduleBlock(
          startMinutes: 840, // 14:00 (shifted from 15:00)
          endMinutes: 900,
          title: shiftedFlex.title,
          kind: ScheduleBlockKind.focusSession,
          task: shiftedFlex,
        ),
        ScheduleBlock(
          startMinutes: 915,
          endMinutes: 960,
          title: newUnlinked.title,
          kind: ScheduleBlockKind.focusSession,
          task: newUnlinked,
        ),
      ],
      unscheduled: const [],
    );

    final matchingById = {
      'evt-2': RemoteCalendarEvent(
        eventId: 'evt-2',
        calendarId: 'cal-college-main',
        calendar: TaskCalendar.collegeMain,
        title: 'CAD Assignment',
        start: DateTime(2026, 12, 6, 10, 15),
        end: DateTime(2026, 12, 6, 13, 15),
      ),
      'evt-3': RemoteCalendarEvent(
        eventId: 'evt-3',
        calendarId: 'cal-college-sides',
        calendar: TaskCalendar.collegeSides,
        title: 'Reading',
        start: DateTime(2026, 12, 6, 15, 0),
        end: DateTime(2026, 12, 6, 16, 0),
      ),
    };

    final drafts = buildCalendarDrafts(
      date,
      plan,
      inSyncTaskIds: const {1},
      matchingRemoteEventsById: matchingById,
    );

    expect(drafts.map((d) => d.task.id).toList(), [3, 4]);
    expect(drafts[0].isUpdate, isTrue);
    expect(drafts[1].isUpdate, isFalse);
  });

  test('reconcileSyncedTasksWithRemote enforces newest-timestamp-wins and window-scoped unlinking', () {
    final t1 = DateTime.utc(2026, 12, 6, 8, 0);
    final t2 = DateTime.utc(2026, 12, 6, 9, 0);
    final t3 = DateTime.utc(2026, 12, 6, 10, 0);

    final windowStart = DateTime(2026, 12, 1);
    final windowEnd = DateTime(2026, 12, 20);

    final inSyncTask = GridTask(
      id: 1,
      title: 'FM Lecture',
      kind: TaskKind.fixedClass,
      date: DateTime(2026, 12, 6),
      startMinutes: 540,
      durationMinutes: 60,
      calendar: TaskCalendar.mainSchedule,
      googleEventId: 'evt-sync',
      googleCalendarId: 'cal-main',
      updatedAt: t1,
    );
    final remoteMovedFlex = GridTask(
      id: 2,
      title: 'CAD Assignment',
      kind: TaskKind.flexibleTask,
      date: DateTime(2026, 12, 6),
      durationMinutes: 180,
      isDone: true,
      calendar: TaskCalendar.collegeMain,
      googleEventId: 'evt-remote-wins',
      googleCalendarId: 'cal-college-main',
      updatedAt: t1,
    );
    final untouchedFlex = GridTask(
      id: 3,
      title: 'Problem Set',
      kind: TaskKind.flexibleTask,
      date: DateTime(2026, 12, 6),
      durationMinutes: 60,
      calendar: TaskCalendar.collegeMain,
      googleEventId: 'evt-equal-ts',
      googleCalendarId: 'cal-college-main',
      updatedAt: t1,
    );
    final localNewerTask = GridTask(
      id: 4,
      title: 'Local Updated Title',
      kind: TaskKind.fixedClass,
      date: DateTime(2026, 12, 6),
      startMinutes: 600,
      durationMinutes: 90,
      calendar: TaskCalendar.research,
      googleEventId: 'evt-local-wins',
      googleCalendarId: 'cal-research',
      updatedAt: t3,
    );
    final legacyV4Task = GridTask(
      id: 5,
      title: 'Legacy Title',
      kind: TaskKind.fixedClass,
      date: DateTime(2026, 12, 7),
      startMinutes: 480,
      durationMinutes: 60,
      calendar: TaskCalendar.mainSchedule,
      googleEventId: 'evt-legacy',
      googleCalendarId: 'cal-main',
      updatedAt: null,
    );
    final deletedInWindow = GridTask(
      id: 6,
      title: 'Deleted On Google',
      kind: TaskKind.fixedClass,
      date: DateTime(2026, 12, 10),
      startMinutes: 700,
      durationMinutes: 60,
      calendar: TaskCalendar.mainSchedule,
      googleEventId: 'evt-deleted',
      googleCalendarId: 'cal-main',
      updatedAt: t1,
    );
    final outsideWindowEnd = GridTask(
      id: 7,
      title: 'Far Future Task',
      kind: TaskKind.fixedClass,
      date: DateTime(2026, 12, 20), // exclusive end
      startMinutes: 700,
      durationMinutes: 60,
      calendar: TaskCalendar.mainSchedule,
      googleEventId: 'evt-outside-end',
      googleCalendarId: 'cal-main',
      updatedAt: t1,
    );
    final outsideWindowBefore = GridTask(
      id: 8,
      title: 'Old Task',
      kind: TaskKind.fixedClass,
      date: DateTime(2026, 11, 30),
      startMinutes: 700,
      durationMinutes: 60,
      calendar: TaskCalendar.mainSchedule,
      googleEventId: 'evt-outside-before',
      googleCalendarId: 'cal-main',
      updatedAt: t1,
    );

    final remoteEvents = [
      RemoteCalendarEvent(
        eventId: 'evt-sync',
        calendarId: 'cal-main',
        calendar: TaskCalendar.mainSchedule,
        title: 'FM Lecture',
        start: DateTime(2026, 12, 6, 9, 0),
        end: DateTime(2026, 12, 6, 10, 0),
        updatedAt: t2, // matches content even with newer timestamp
      ),
      RemoteCalendarEvent(
        eventId: 'evt-remote-wins',
        calendarId: 'cal-research',
        calendar: TaskCalendar.research,
        title: 'CAD Assignment (Evening)',
        start: DateTime(2026, 12, 8, 18, 30),
        end: DateTime(2026, 12, 8, 21, 30),
        updatedAt: t2,
      ),
      RemoteCalendarEvent(
        eventId: 'evt-equal-ts',
        calendarId: 'cal-college-main',
        calendar: TaskCalendar.collegeMain,
        title: 'Problem Set',
        start: DateTime(2026, 12, 6, 10, 15),
        end: DateTime(2026, 12, 6, 11, 15),
        updatedAt: t1,
      ),
      RemoteCalendarEvent(
        eventId: 'evt-local-wins',
        calendarId: 'cal-research',
        calendar: TaskCalendar.research,
        title: 'Older Remote Title',
        start: DateTime(2026, 12, 6, 10, 0),
        end: DateTime(2026, 12, 6, 11, 0),
        updatedAt: t2,
      ),
      RemoteCalendarEvent(
        eventId: 'evt-legacy',
        calendarId: 'cal-main',
        calendar: TaskCalendar.mainSchedule,
        title: 'Updated From Google',
        start: DateTime(2026, 12, 7, 9, 30),
        end: DateTime(2026, 12, 7, 10, 30),
        updatedAt: t1,
      ),
    ];

    final plan = reconcileSyncedTasksWithRemote(
      localTasks: [
        inSyncTask,
        remoteMovedFlex,
        untouchedFlex,
        localNewerTask,
        legacyV4Task,
        deletedInWindow,
        outsideWindowEnd,
        outsideWindowBefore,
      ],
      remoteEvents: remoteEvents,
      windowStart: windowStart,
      windowEnd: windowEnd,
    );

    expect(plan.inSyncTaskIds, {1});
    expect(plan.localNewerTaskIds, {3, 4});
    expect(plan.tasksToUnlinkLocally.map((t) => t.id).toList(), [6]);

    expect(plan.tasksToUpdateLocally, hasLength(2));
    final updatedCad = plan.tasksToUpdateLocally.firstWhere((t) => t.id == 2);
    expect(updatedCad.title, 'CAD Assignment (Evening)');
    expect(updatedCad.kind, TaskKind.fixedClass);
    expect(updatedCad.date, DateTime(2026, 12, 8));
    expect(updatedCad.startMinutes, 18 * 60 + 30);
    expect(updatedCad.durationMinutes, 180);
    expect(updatedCad.calendar, TaskCalendar.research);
    expect(updatedCad.googleCalendarId, 'cal-research');
    expect(updatedCad.isDone, isTrue);
    expect(updatedCad.updatedAt, t2);

    final updatedLegacy = plan.tasksToUpdateLocally.firstWhere(
      (t) => t.id == 5,
    );
    expect(updatedLegacy.title, 'Updated From Google');
    expect(updatedLegacy.startMinutes, 9 * 60 + 30);
    expect(updatedLegacy.updatedAt, t1);
  });

  test('pullAndReconcileCalendar persists remote-newer updates, unlinks missing events, and suppresses redundant drafts', () async {
    final store = TaskStore(databasePath: dbPath);
    addTearDown(store.close);

    final t1 = DateTime.utc(2026, 12, 6, 8, 0);
    final t2 = DateTime.utc(2026, 12, 6, 9, 0);

    final flexTask = await store.add(
      GridTask(
        title: 'CAD Assignment',
        kind: TaskKind.flexibleTask,
        date: DateTime(2026, 12, 6),
        durationMinutes: 180,
        calendar: TaskCalendar.collegeMain,
        googleEventId: 'evt-cad',
        googleCalendarId: 'cal-college-main',
        updatedAt: t1,
      ),
    );
    final movedRemotely = await store.add(
      GridTask(
        title: 'Physics',
        kind: TaskKind.fixedClass,
        date: DateTime(2026, 12, 6),
        startMinutes: 540,
        durationMinutes: 60,
        calendar: TaskCalendar.mainSchedule,
        googleEventId: 'evt-phys',
        googleCalendarId: 'cal-main',
        updatedAt: t1,
      ),
    );
    final deletedRemotely = await store.add(
      GridTask(
        title: 'Cancelled Lab',
        kind: TaskKind.fixedClass,
        date: DateTime(2026, 12, 6),
        startMinutes: 800,
        durationMinutes: 60,
        calendar: TaskCalendar.research,
        googleEventId: 'evt-gone',
        googleCalendarId: 'cal-research',
        updatedAt: t1,
      ),
    );

    final service = _FakeCalendarSyncService()
      ..remoteEvents = [
        RemoteCalendarEvent(
          eventId: 'evt-cad',
          calendarId: 'cal-college-main',
          calendar: TaskCalendar.collegeMain,
          title: 'CAD Assignment',
          start: DateTime(2026, 12, 6, 8, 0),
          end: DateTime(2026, 12, 6, 11, 0),
          updatedAt: t1,
        ),
        RemoteCalendarEvent(
          eventId: 'evt-phys',
          calendarId: 'cal-main',
          calendar: TaskCalendar.mainSchedule,
          title: 'Physics Moved',
          start: DateTime(2026, 12, 6, 13, 0),
          end: DateTime(2026, 12, 6, 14, 30),
          updatedAt: t2,
        ),
      ];

    final summary = await pullAndReconcileCalendar(
      service: service,
      store: store,
      windowStart: DateTime(2026, 12, 1),
      windowEnd: DateTime(2026, 12, 10),
    );

    expect(summary.updatedLocallyCount, 1);
    expect(summary.unlinkedCount, 1);
    expect(summary.inSyncTaskIds, contains(movedRemotely.id));

    final reloaded = await store.loadAll();
    final savedFlex = reloaded.firstWhere((t) => t.id == flexTask.id);
    expect(savedFlex.kind, TaskKind.flexibleTask);

    final savedPhys = reloaded.firstWhere((t) => t.id == movedRemotely.id);
    expect(savedPhys.title, 'Physics Moved');
    expect(savedPhys.startMinutes, 13 * 60);
    expect(savedPhys.durationMinutes, 90);
    expect(savedPhys.updatedAt, t2);

    final savedDeleted = reloaded.firstWhere((t) => t.id == deletedRemotely.id);
    expect(savedDeleted.googleEventId, isNull);
    expect(savedDeleted.googleCalendarId, isNull);

    // Untouched flexible task placed at 08:00-11:00 and synced fixed task
    // should not produce redundant drafts.
    final dayPlan = DayPlan(
      blocks: [
        ScheduleBlock(
          startMinutes: 480,
          endMinutes: 660,
          title: savedFlex.title,
          kind: ScheduleBlockKind.focusSession,
          task: savedFlex,
        ),
        ScheduleBlock(
          startMinutes: 780,
          endMinutes: 870,
          title: savedPhys.title,
          kind: ScheduleBlockKind.fixedClass,
          task: savedPhys,
        ),
      ],
      unscheduled: const [],
    );

    final drafts = buildCalendarDrafts(
      DateTime(2026, 12, 6),
      dayPlan,
      inSyncTaskIds: summary.inSyncTaskIds,
      matchingRemoteEventsById: summary.matchingRemoteEventsById,
    );
    expect(drafts, isEmpty);
  });

  test('GoogleCalendarSyncService parses updated timestamps on fetch, upsert, and external update', () async {
    final httpClient = _StubHttpClient((request) async {
      final path = request.url.path;
      if (request.method == 'GET' && path.endsWith('/calendarList')) {
        return http.Response(
          jsonEncode({
            'items': [
              {'id': 'cal-main', 'summary': 'Main Schedule'},
            ],
          }),
          200,
        );
      }
      if (request.method == 'GET' && path.endsWith('/events')) {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 'evt-timed',
                'summary': 'Lecture',
                'updated': '2026-12-06T10:15:30Z',
                'start': {'dateTime': '2026-12-06T09:00:00Z'},
                'end': {'dateTime': '2026-12-06T10:00:00Z'},
              },
              {
                'id': 'evt-allday',
                'summary': 'Holiday',
                'updated': '2026-12-05T08:00:00Z',
                'start': {'date': '2026-12-06'},
                'end': {'date': '2026-12-07'},
              },
            ],
          }),
          200,
        );
      }
      if (request.method == 'POST' && path.endsWith('/events')) {
        return http.Response(
          jsonEncode({'id': 'evt-created', 'updated': '2026-12-06T11:00:00Z'}),
          200,
        );
      }
      if (request.method == 'PATCH' && path.endsWith('/events/evt-created')) {
        return http.Response(
          jsonEncode({'id': 'evt-created', 'updated': '2026-12-06T12:30:00Z'}),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    final service = GoogleCalendarSyncService(
      googleSignIn: _FakeGoogleSignIn(),
      httpClient: httpClient,
    );

    final fetched = await service.fetchEventsForRange(
      start: DateTime(2026, 12, 6),
      end: DateTime(2026, 12, 7),
    );
    expect(fetched, hasLength(2));
    final timed = fetched.firstWhere((e) => e.eventId == 'evt-timed');
    expect(timed.updatedAt, DateTime.utc(2026, 12, 6, 10, 15, 30));
    final allDay = fetched.firstWhere((e) => e.eventId == 'evt-allday');
    expect(allDay.updatedAt, DateTime.utc(2026, 12, 5, 8, 0, 0));

    final createdTask = GridTask(
      id: 1,
      title: 'Lecture',
      kind: TaskKind.fixedClass,
      date: DateTime(2026, 12, 6),
      startMinutes: 540,
      durationMinutes: 60,
      calendar: TaskCalendar.mainSchedule,
    );
    final postOutcome = await service.upsertEvent(
      draft: CalendarDraftEvent(
        task: createdTask,
        title: 'Lecture',
        start: DateTime(2026, 12, 6, 9, 0),
        end: DateTime(2026, 12, 6, 10, 0),
        calendar: TaskCalendar.mainSchedule,
        isUpdate: false,
      ),
      targetCalendarId: 'cal-main',
    );
    expect(postOutcome.eventId, 'evt-created');
    expect(postOutcome.updated, isFalse);
    expect(postOutcome.updatedAt, DateTime.utc(2026, 12, 6, 11, 0, 0));

    final patchOutcome = await service.upsertEvent(
      draft: CalendarDraftEvent(
        task: createdTask.copyWith(
          googleEventId: 'evt-created',
          googleCalendarId: 'cal-main',
        ),
        title: 'Lecture',
        start: DateTime(2026, 12, 6, 9, 0),
        end: DateTime(2026, 12, 6, 10, 0),
        calendar: TaskCalendar.mainSchedule,
        isUpdate: true,
      ),
      targetCalendarId: 'cal-main',
    );
    expect(patchOutcome.updated, isTrue);
    expect(patchOutcome.updatedAt, DateTime.utc(2026, 12, 6, 12, 30, 0));

    final updatedExternal = await service.updateExternalEvent(
      existing: RemoteCalendarEvent(
        eventId: 'evt-created',
        calendarId: 'cal-main',
        calendar: TaskCalendar.mainSchedule,
        title: 'Lecture',
        start: DateTime(2026, 12, 6, 9, 0),
        end: DateTime(2026, 12, 6, 10, 0),
      ),
      title: 'Lecture Updated',
      start: DateTime(2026, 12, 6, 10, 0),
      end: DateTime(2026, 12, 6, 11, 0),
      targetCalendar: TaskCalendar.mainSchedule,
    );
    expect(updatedExternal.updatedAt, DateTime.utc(2026, 12, 6, 12, 30, 0));
  });

  test('upsertEvent recreates event when PATCH returns HTTP 410', () async {
    final requests = <String>[];
    final httpClient = _StubHttpClient((request) async {
      requests.add('${request.method} ${request.url.path}');
      if (request.method == 'PATCH' &&
          request.url.path.endsWith('/calendars/cal-main/events/evt-gone')) {
        return http.Response('Gone', 410);
      }
      if (request.method == 'POST' &&
          request.url.path.endsWith('/calendars/cal-main/events')) {
        return http.Response(
          jsonEncode({
            'id': 'evt-recreated',
            'updated': '2026-12-06T13:00:00Z',
          }),
          200,
        );
      }
      return http.Response('Unexpected', 500);
    });

    final service = GoogleCalendarSyncService(
      googleSignIn: _FakeGoogleSignIn(),
      httpClient: httpClient,
    );

    final task = GridTask(
      id: 1,
      title: 'Deleted Remote Lecture',
      kind: TaskKind.fixedClass,
      date: DateTime(2026, 12, 6),
      startMinutes: 540,
      durationMinutes: 60,
      calendar: TaskCalendar.mainSchedule,
      googleEventId: 'evt-gone',
      googleCalendarId: 'cal-main',
    );
    final outcome = await service.upsertEvent(
      draft: CalendarDraftEvent(
        task: task,
        title: task.title,
        start: DateTime(2026, 12, 6, 9, 0),
        end: DateTime(2026, 12, 6, 10, 0),
        calendar: TaskCalendar.mainSchedule,
        isUpdate: true,
      ),
      targetCalendarId: 'cal-main',
    );

    expect(requests, [
      'PATCH /calendar/v3/calendars/cal-main/events/evt-gone',
      'POST /calendar/v3/calendars/cal-main/events',
    ]);
    expect(outcome.eventId, 'evt-recreated');
    expect(outcome.calendarId, 'cal-main');
    expect(outcome.updated, isFalse);
  });

  test('upsertEvent calendar move creates new event first and skips delete if POST fails', () async {
    final requests = <String>[];
    var failPost = true;
    final httpClient = _StubHttpClient((request) async {
      requests.add('${request.method} ${request.url.path}');
      if (request.method == 'POST' &&
          request.url.path.endsWith('/calendars/cal-research/events')) {
        if (failPost) {
          return http.Response('Server Error', 500);
        }
        return http.Response(
          jsonEncode({'id': 'evt-moved', 'updated': '2026-12-06T14:00:00Z'}),
          200,
        );
      }
      if (request.method == 'DELETE' &&
          request.url.path.endsWith('/calendars/cal-main/events/evt-old')) {
        return http.Response('', 204);
      }
      return http.Response('Unexpected', 500);
    });

    final service = GoogleCalendarSyncService(
      googleSignIn: _FakeGoogleSignIn(),
      httpClient: httpClient,
    );
    final task = GridTask(
      id: 1,
      title: 'Moved Lab',
      kind: TaskKind.fixedClass,
      date: DateTime(2026, 12, 6),
      startMinutes: 600,
      durationMinutes: 60,
      calendar: TaskCalendar.research,
      googleEventId: 'evt-old',
      googleCalendarId: 'cal-main',
    );
    final draft = CalendarDraftEvent(
      task: task,
      title: task.title,
      start: DateTime(2026, 12, 6, 10, 0),
      end: DateTime(2026, 12, 6, 11, 0),
      calendar: TaskCalendar.research,
      isUpdate: true,
    );

    await expectLater(
      service.upsertEvent(draft: draft, targetCalendarId: 'cal-research'),
      throwsA(isA<CalendarSyncException>()),
    );
    expect(requests, ['POST /calendar/v3/calendars/cal-research/events']);

    requests.clear();
    failPost = false;
    final movedOutcome = await service.upsertEvent(
      draft: draft,
      targetCalendarId: 'cal-research',
    );
    expect(requests, [
      'POST /calendar/v3/calendars/cal-research/events',
      'DELETE /calendar/v3/calendars/cal-main/events/evt-old',
    ]);
    expect(movedOutcome.eventId, 'evt-moved');
    expect(movedOutcome.calendarId, 'cal-research');
    expect(movedOutcome.updated, isFalse);
  });

  test('publishCalendarDrafts records succeededTaskIds even when another draft fails', () async {
    final store = TaskStore(databasePath: dbPath);
    addTearDown(store.close);

    final date = DateTime(2026, 12, 6);
    final task1 = await store.add(
      GridTask(
        title: 'Success Task',
        kind: TaskKind.fixedClass,
        date: date,
        startMinutes: 480,
        durationMinutes: 60,
        calendar: TaskCalendar.mainSchedule,
      ),
    );
    final task2 = await store.add(
      GridTask(
        title: 'Missing Cal Task',
        kind: TaskKind.flexibleTask,
        date: date,
        durationMinutes: 60,
        calendar: TaskCalendar.research,
      ),
    );

    final service = _FakeCalendarSyncService(
      calendars: const {
        TaskCalendar.mainSchedule: RemoteCalendar(
          id: 'cal-main',
          summary: 'Main Schedule',
        ),
      },
    );

    final result = await publishCalendarDrafts(
      drafts: [
        CalendarDraftEvent(
          task: task1,
          title: task1.title,
          start: DateTime(2026, 12, 6, 8, 0),
          end: DateTime(2026, 12, 6, 9, 0),
          calendar: task1.calendar,
          isUpdate: false,
        ),
        CalendarDraftEvent(
          task: task2,
          title: task2.title,
          start: DateTime(2026, 12, 6, 9, 15),
          end: DateTime(2026, 12, 6, 10, 15),
          calendar: task2.calendar,
          isUpdate: false,
        ),
      ],
      service: service,
      store: store,
    );

    expect(result.created, 1);
    expect(result.errors, hasLength(1));
    expect(result.succeededTaskIds, {task1.id!});
  });
}

class _StubHttpClient extends http.BaseClient {
  _StubHttpClient(this._handler);

  final Future<http.Response> Function(http.Request request) _handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final req = request as http.Request;
    final response = await _handler(req);
    return http.StreamedResponse(
      Stream.value(utf8.encode(response.body)),
      response.statusCode,
      headers: response.headers,
    );
  }
}

class _FakeGoogleSignInAccount implements GoogleSignInAccount {
  @override
  String get email => 'nuel@example.com';

  @override
  String? get displayName => 'Nuel';

  @override
  String get id => 'user-1';

  @override
  String? get photoUrl => null;

  @override
  String? get serverAuthCode => null;

  @override
  Future<Map<String, String>> get authHeaders async => const {
    'Authorization': 'Bearer fake-token',
  };

  @override
  Future<GoogleSignInAuthentication> get authentication =>
      throw UnimplementedError();

  @override
  Future<void> clearAuthCache() async {}
}

class _FakeGoogleSignIn implements GoogleSignIn {
  final _account = _FakeGoogleSignInAccount();

  @override
  GoogleSignInAccount? get currentUser => _account;

  @override
  Future<GoogleSignInAccount?> signIn() async => _account;

  @override
  Future<GoogleSignInAccount?> signInSilently({
    bool suppressErrors = true,
    bool reAuthenticate = false,
  }) async => _account;

  @override
  Future<GoogleSignInAccount?> signOut() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
