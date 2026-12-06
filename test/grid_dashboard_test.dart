import 'package:flutter_test/flutter_test.dart';
import 'package:grid_vault/calendar_sync.dart';
import 'package:grid_vault/day_planner.dart';
import 'package:grid_vault/grid_dashboard.dart';
import 'package:grid_vault/task_store.dart';
import 'package:material_ui/material_ui.dart';

class _FakeCalendarSyncService implements CalendarSyncService {
  _FakeCalendarSyncService({List<RemoteCalendarEvent> remoteEvents = const []})
    : remoteEvents = List.of(remoteEvents);

  final List<RemoteCalendarEvent> remoteEvents;
  final List<(CalendarDraftEvent draft, String targetCalendarId)> upserts = [];
  final List<(String eventId, String calendarId)> deletes = [];
  final List<RemoteCalendarEvent> updates = [];
  final Set<String> failUpsertTitlesOnce = {};
  int _nextEventId = 1;

  @override
  Future<CalendarSyncAccount?> currentAccount() async =>
      const CalendarSyncAccount(email: 'nuel@example.com');

  @override
  Future<CalendarSyncAccount?> signIn() async =>
      const CalendarSyncAccount(email: 'nuel@example.com');

  @override
  Future<void> signOut() async {}

  @override
  Future<Map<TaskCalendar, RemoteCalendar>> fetchAllowedCalendars() async =>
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

  @override
  Future<List<RemoteCalendarEvent>> fetchEventsForRange({
    required DateTime start,
    required DateTime end,
  }) async => List.of(remoteEvents);

  @override
  Future<void> deleteEvent({
    required String eventId,
    required String calendarId,
  }) async {
    deletes.add((eventId, calendarId));
    remoteEvents.removeWhere((event) => event.eventId == eventId);
  }

  @override
  Future<RemoteCalendarEvent> updateExternalEvent({
    required RemoteCalendarEvent existing,
    required String title,
    required DateTime start,
    required DateTime end,
    required TaskCalendar targetCalendar,
  }) async {
    final calendars = await fetchAllowedCalendars();
    final updated = RemoteCalendarEvent(
      eventId: existing.eventId,
      calendarId: calendars[targetCalendar]!.id,
      calendar: targetCalendar,
      title: title.trim(),
      start: start,
      end: end,
      updatedAt: DateTime.now().toUtc(),
    );
    updates.add(updated);
    remoteEvents.removeWhere((event) => event.eventId == existing.eventId);
    remoteEvents.add(updated);
    return updated;
  }

  @override
  Future<
    ({String eventId, String calendarId, bool updated, DateTime updatedAt})
  >
  upsertEvent({
    required CalendarDraftEvent draft,
    required String targetCalendarId,
  }) async {
    if (failUpsertTitlesOnce.remove(draft.title)) {
      throw CalendarSyncException('Simulated failure for ${draft.title}');
    }
    upserts.add((draft, targetCalendarId));
    final ts = DateTime.now().toUtc();
    final existingId = draft.task.googleEventId;
    final wasSameCal =
        existingId != null && draft.task.googleCalendarId == targetCalendarId;
    final eventId = wasSameCal ? existingId : 'evt-${_nextEventId++}';
    if (existingId != null) {
      remoteEvents.removeWhere((event) => event.eventId == existingId);
    }
    remoteEvents.add(
      RemoteCalendarEvent(
        eventId: eventId,
        calendarId: targetCalendarId,
        calendar: draft.calendar,
        title: draft.title,
        start: draft.start,
        end: draft.end,
        updatedAt: ts,
      ),
    );
    return (
      eventId: eventId,
      calendarId: targetCalendarId,
      updated: wasSameCal,
      updatedAt: ts,
    );
  }
}

class _MemoryTaskStore extends TaskStore {
  _MemoryTaskStore([
    List<GridTask> initial = const [],
    PlannerSettings plannerSettings = const PlannerSettings(),
  ]) : _plannerSettings = plannerSettings {
    for (final task in initial) {
      final id = _nextId++;
      _tasks.add(task.copyWith(id: task.id ?? id));
    }
  }

  final List<GridTask> _tasks = [];
  PlannerSettings _plannerSettings;
  int _nextId = 1;

  @override
  Future<List<GridTask>> loadAll() async => List.of(_tasks);

  @override
  Future<GridTask> add(GridTask task) async {
    final ts = (task.updatedAt ?? DateTime.now()).toUtc();
    final created = GridTask(
      id: _nextId++,
      title: task.title.trim(),
      kind: task.kind,
      date: task.date,
      startMinutes: task.kind == TaskKind.fixedClass ? task.startMinutes : null,
      durationMinutes: task.durationMinutes,
      isDone: task.isDone,
      calendar: task.calendar,
      googleEventId: task.googleEventId,
      googleCalendarId: task.googleCalendarId,
      updatedAt: ts,
    );
    _tasks.add(created);
    return created;
  }

  @override
  Future<GridTask> update(GridTask task, {DateTime? updatedAt}) async {
    final ts = (updatedAt ?? DateTime.now()).toUtc();
    final updated = task.copyWith(
      title: task.title.trim(),
      startMinutes: task.kind == TaskKind.fixedClass ? task.startMinutes : null,
      updatedAt: ts,
    );
    for (var index = 0; index < _tasks.length; index++) {
      if (_tasks[index].id == updated.id) {
        _tasks[index] = updated;
        return updated;
      }
    }
    throw StateError('Task not found.');
  }

  @override
  Future<void> setDone(int id, bool isDone) async {
    for (var index = 0; index < _tasks.length; index++) {
      if (_tasks[index].id == id) {
        _tasks[index] = _tasks[index].copyWith(isDone: isDone);
      }
    }
  }

  @override
  Future<void> delete(int id) async {
    _tasks.removeWhere((task) => task.id == id);
  }

  @override
  Future<void> setCalendarSyncLink(
    int id, {
    required String? googleEventId,
    required String? googleCalendarId,
    DateTime? updatedAt,
  }) async {
    for (var index = 0; index < _tasks.length; index++) {
      if (_tasks[index].id == id) {
        final current = _tasks[index];
        _tasks[index] = googleEventId == null || googleCalendarId == null
            ? current.copyWith(
                clearSyncLink: true,
                updatedAt: updatedAt?.toUtc() ?? current.updatedAt,
              )
            : current.copyWith(
                googleEventId: googleEventId,
                googleCalendarId: googleCalendarId,
                updatedAt: updatedAt?.toUtc() ?? current.updatedAt,
              );
      }
    }
  }

  @override
  Future<PlannerSettings> loadPlannerSettings() async => _plannerSettings;

  @override
  Future<void> savePlannerSettings(PlannerSettings settings) async {
    if (settings.dayStartMinutes < 0 || settings.dayStartMinutes > 1380) {
      throw ArgumentError.value(
        settings.dayStartMinutes,
        'dayStartMinutes',
        'Must be between 0 and 1380.',
      );
    }
    if (settings.breakMinutes < 0 || settings.breakMinutes > 60) {
      throw ArgumentError.value(
        settings.breakMinutes,
        'breakMinutes',
        'Must be between 0 and 60.',
      );
    }
    _plannerSettings = settings;
  }

  @override
  Future<void> close() async {}
}

class _FailingAddTaskStore extends _MemoryTaskStore {
  @override
  Future<GridTask> add(GridTask task) async {
    throw StateError('Simulated write failure');
  }
}

String _formatTestShortDate(DateTime date) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${weekdays[date.weekday - 1]}, ${months[date.month - 1]} ${date.day}';
}

void main() {
  testWidgets('shows an empty Today preview and opens the full schedule', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final store = _MemoryTaskStore();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GridDashboard(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No classes or tasks scheduled.'), findsOneWidget);
    expect(find.text('Add a task'), findsOneWidget);
    expect(find.byKey(const Key('grid-calendar-preview')), findsOneWidget);

    final todayPreview = find.byKey(const Key('grid-today-preview'));
    expect(
      tester.getSemantics(todayPreview).label,
      startsWith("Open today's full schedule"),
    );
    await tester.tap(todayPreview);
    await tester.pumpAndSettle();

    expect(find.text("Today's schedule"), findsOneWidget);
    expect(find.text('Nothing on your schedule yet.'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets(
    'adds a flexible task and a fixed class and shows them in Today, list, and schedule',
    (tester) async {
      final store = _MemoryTaskStore();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GridDashboard(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      // Add a flexible task with inline validation check first.
      await tester.tap(find.byKey(const Key('grid-add-task')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('save-task-button')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a title.'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('task-title-input')),
        'Read chapter 4',
      );
      await tester.enterText(
        find.byKey(const Key('task-duration-input')),
        '45',
      );
      await tester.tap(find.byKey(const Key('save-task-button')));
      await tester.pumpAndSettle();

      // Add a fixed class (defaults to 09:00 start time).
      await tester.ensureVisible(find.byKey(const Key('grid-add-task')));
      await tester.tap(find.byKey(const Key('grid-add-task')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('task-title-input')),
        'Algorithms lecture',
      );
      await tester.tap(find.text('Fixed class'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-start-time-button')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('task-duration-input')),
        '90',
      );
      await tester.tap(find.byKey(const Key('save-task-button')));
      await tester.pumpAndSettle();

      // Both appear in Today preview and in the Tasks list.
      expect(find.text('Algorithms lecture'), findsNWidgets(2));
      expect(find.text('Read chapter 4'), findsNWidgets(2));
      expect(find.text('09:00 · 90m'), findsOneWidget);
      expect(find.text('45m'), findsOneWidget);
      expect(find.text('Fixed class · 09:00 · 90m'), findsOneWidget);
      expect(find.text('Flexible task · 45m'), findsOneWidget);

      // Open full schedule and verify both tasks are listed.
      await tester.ensureVisible(find.byKey(const Key('grid-today-preview')));
      await tester.tap(find.byKey(const Key('grid-today-preview')));
      await tester.pumpAndSettle();

      expect(find.text("Today's schedule"), findsOneWidget);
      expect(find.text('Algorithms lecture'), findsOneWidget);
      expect(find.text('Read chapter 4'), findsOneWidget);
    },
  );

  testWidgets('toggles done and deletes tasks from list and full schedule', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final store = _MemoryTaskStore([
      GridTask(
        id: 1,
        title: 'Morning lab',
        kind: TaskKind.fixedClass,
        date: today,
        startMinutes: 540,
        durationMinutes: 60,
      ),
      GridTask(
        id: 2,
        title: 'Draft essay',
        kind: TaskKind.flexibleTask,
        date: today,
        durationMinutes: 30,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GridDashboard(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    // Toggle done and delete in the Tasks list.
    await tester.ensureVisible(find.byKey(const Key('task-done-1')));
    await tester.tap(find.byKey(const Key('task-done-1')));
    await tester.pumpAndSettle();

    expect((await store.loadAll()).first.isDone, isTrue);

    await tester.ensureVisible(find.byKey(const Key('task-delete-2')));
    await tester.tap(find.byKey(const Key('task-delete-2')));
    await tester.pumpAndSettle();

    expect(find.text('Draft essay'), findsNothing);
    expect(find.text('Morning lab'), findsNWidgets(2));

    // Toggle and delete inside _FullDaySchedulePage and verify dashboard updates.
    await tester.ensureVisible(find.byKey(const Key('grid-today-preview')));
    await tester.tap(find.byKey(const Key('grid-today-preview')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('schedule-task-done-1')));
    await tester.pumpAndSettle();
    expect((await store.loadAll()).single.isDone, isFalse);

    await tester.tap(find.byKey(const Key('schedule-task-delete-1')));
    await tester.pumpAndSettle();
    expect(find.text('Nothing on your schedule yet.'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('No classes or tasks scheduled.'), findsOneWidget);
  });

  testWidgets('tapping another day in This week switches the task list', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final otherDay = today == monday
        ? monday.add(const Duration(days: 1))
        : monday;

    final store = _MemoryTaskStore([
      GridTask(
        id: 1,
        title: 'Today study block',
        kind: TaskKind.flexibleTask,
        date: today,
        durationMinutes: 60,
      ),
      GridTask(
        id: 2,
        title: 'Other day seminar',
        kind: TaskKind.fixedClass,
        date: otherDay,
        startMinutes: 600,
        durationMinutes: 90,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GridDashboard(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Today study block'), findsNWidgets(2));
    expect(find.byKey(const Key('task-done-2')), findsNothing);
    if (otherDay.isAfter(today)) {
      expect(find.byKey(const Key('upcoming-task-done-2')), findsOneWidget);
    } else {
      expect(find.text('Other day seminar'), findsNothing);
    }

    final otherDayFinder = find.byKey(Key('grid-day-${otherDay.day}'));
    await tester.scrollUntilVisible(
      otherDayFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(otherDayFinder);
    await tester.pumpAndSettle();
    await tester.tap(otherDayFinder);
    await tester.pumpAndSettle();

    // Tasks list switches to otherDay's task; Today preview keeps today's task.
    expect(find.byKey(const Key('task-done-1')), findsNothing);
    expect(find.byKey(const Key('task-done-2')), findsOneWidget);
    expect(find.text('Other day seminar'), findsOneWidget);
    if (today.isAfter(otherDay)) {
      expect(find.byKey(const Key('upcoming-task-done-1')), findsOneWidget);
      expect(find.text('Today study block'), findsNWidgets(2));
    } else {
      expect(find.byKey(const Key('upcoming-task-done-1')), findsNothing);
      expect(find.text('Today study block'), findsOneWidget);
    }

    // Tapping the Today card always opens Today's schedule.
    await tester.scrollUntilVisible(
      find.byKey(const Key('grid-today-preview')),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const Key('grid-today-preview')));
    await tester.tap(find.byKey(const Key('grid-today-preview')));
    await tester.pumpAndSettle();

    expect(find.text("Today's schedule"), findsOneWidget);
    expect(find.text('Today study block'), findsOneWidget);
    expect(find.text('Other day seminar'), findsNothing);
  });

  testWidgets('shows upcoming tasks with dates and navigates weeks', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    final later = DateTime(today.year, today.month, today.day + 12);
    final todayMonday = DateTime(
      today.year,
      today.month,
      today.day - (today.weekday - 1),
    );
    final nextMonday = DateTime(
      todayMonday.year,
      todayMonday.month,
      todayMonday.day + 7,
    );
    final nextSunday = DateTime(
      nextMonday.year,
      nextMonday.month,
      nextMonday.day + 6,
    );

    final store = _MemoryTaskStore([
      GridTask(
        id: 2,
        title: 'CAD Assignment',
        kind: TaskKind.flexibleTask,
        date: later,
        durationMinutes: 120,
      ),
      GridTask(
        id: 1,
        title: 'FM',
        kind: TaskKind.fixedClass,
        date: tomorrow,
        startMinutes: 930,
        durationMinutes: 110,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GridDashboard(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('grid-upcoming-header')), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('FM'), findsOneWidget);
    expect(find.text('CAD Assignment'), findsOneWidget);
    expect(
      find.text(
        '${_formatTestShortDate(tomorrow)} · Fixed class · 15:30 · 110m',
      ),
      findsOneWidget,
    );
    expect(
      find.text('${_formatTestShortDate(later)} · Flexible task · 120m'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.byKey(const Key('upcoming-task-done-1')));
    await tester.tap(find.byKey(const Key('upcoming-task-done-1')));
    await tester.pumpAndSettle();
    expect((await store.loadAll()).firstWhere((t) => t.id == 1).isDone, isTrue);

    final nextWeekFinder = find.byKey(const Key('grid-next-week'));
    await tester.scrollUntilVisible(
      nextWeekFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(nextWeekFinder);
    await tester.pumpAndSettle();

    expect(find.text('This week'), findsOneWidget);
    await tester.tap(nextWeekFinder);
    await tester.pumpAndSettle();

    expect(find.text('This week'), findsNothing);
    expect(find.byKey(Key('grid-day-${nextMonday.day}')), findsOneWidget);
    expect(find.byKey(Key('grid-day-${nextSunday.day}')), findsOneWidget);

    await tester.tap(find.byKey(const Key('grid-prev-week')));
    await tester.pumpAndSettle();
    expect(find.text('This week'), findsOneWidget);
  });

  testWidgets('shows a retry snackbar if saving a task fails', (tester) async {
    final store = _FailingAddTaskStore();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GridDashboard(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('grid-add-task')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('task-title-input')),
      'Blocked task',
    );
    await tester.tap(find.byKey(const Key('save-task-button')));
    await tester.pumpAndSettle();

    expect(find.text('Could not save task. Please retry.'), findsOneWidget);
  });

  testWidgets(
    'full schedule displays timeboxed blocks, short breaks, and midnight overflow',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore(
        [
          GridTask(
            id: 1,
            title: 'Linear Algebra',
            kind: TaskKind.fixedClass,
            date: today,
            startMinutes: 540, // 09:00–10:00
            durationMinutes: 60,
          ),
          GridTask(
            id: 2,
            title: 'Read paper',
            kind: TaskKind.flexibleTask,
            date: today,
            durationMinutes: 45,
          ),
          GridTask(
            id: 3,
            title: 'Write summary',
            kind: TaskKind.flexibleTask,
            date: today,
            durationMinutes: 60,
          ),
        ],
        const PlannerSettings(
          dayStartMinutes: 480,
          breakMinutes: 15,
          allowPastMidnight: true,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GridDashboard(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-today-preview')));
      await tester.pumpAndSettle();

      expect(find.text('08:00 – 08:45'), findsOneWidget);
      expect(find.text('09:00 – 10:00'), findsOneWidget);
      expect(find.text('10:00 – 10:15'), findsOneWidget);
      expect(find.text('Short break'), findsOneWidget);
      expect(find.text('10:15 – 11:15'), findsOneWidget);
      expect(find.text('Read paper'), findsOneWidget);
      expect(find.text('Linear Algebra'), findsOneWidget);
      expect(find.text('Write summary'), findsOneWidget);
    },
  );

  testWidgets('tapping a task opens Edit task and updates title and calendar', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final store = _MemoryTaskStore([
      GridTask(
        id: 1,
        title: 'CAD Assignment',
        kind: TaskKind.flexibleTask,
        date: today,
        durationMinutes: 120,
        calendar: TaskCalendar.collegeMain,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GridDashboard(store: store)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('task-edit-1')));
    await tester.tap(find.byKey(const Key('task-edit-1')));
    await tester.pumpAndSettle();

    expect(find.text('Edit task'), findsOneWidget);
    expect(find.text('CAD Assignment'), findsWidgets);

    await tester.enterText(
      find.byKey(const Key('task-title-input')),
      'Updated CAD',
    );
    await tester.ensureVisible(find.byKey(const Key('task-calendar-dropdown')));
    await tester.tap(find.byKey(const Key('task-calendar-dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Research').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('save-task-button')));
    await tester.tap(find.byKey(const Key('save-task-button')));
    await tester.pumpAndSettle();

    expect(find.text('Updated CAD'), findsNWidgets(2));
    final updated = (await store.loadAll()).single;
    expect(updated.title, 'Updated CAD');
    expect(updated.calendar, TaskCalendar.research);
  });

  testWidgets(
    'schedule sync sheet publishes checked events and marks local edits Update on next sync',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore([
        GridTask(
          id: 1,
          title: 'FM Lecture',
          kind: TaskKind.fixedClass,
          date: today,
          startMinutes: 540,
          durationMinutes: 60,
          calendar: TaskCalendar.mainSchedule,
        ),
        GridTask(
          id: 2,
          title: 'PSB Project',
          kind: TaskKind.flexibleTask,
          date: today,
          durationMinutes: 60,
          calendar: TaskCalendar.collegeMain,
        ),
      ], const PlannerSettings(dayStartMinutes: 540, breakMinutes: 15));
      final fakeSync = _FakeCalendarSyncService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridDashboard(store: store, calendarSyncService: fakeSync),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-today-preview')));
      await tester.pumpAndSettle();
      expect(find.text('Short break'), findsOneWidget);

      await tester.tap(find.byKey(const Key('schedule-sync-calendar')));
      await tester.pumpAndSettle();

      expect(find.text('Review Google Calendar sync'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Short break'),
        ),
        findsNothing,
      );
      expect(find.text('New'), findsNWidgets(2));

      // Uncheck the second task (id: 2) so only FM Lecture is published.
      await tester.tap(find.byKey(const Key('calendar-draft-check-2')));
      await tester.pumpAndSettle();
      expect(find.text('Publish 1 event'), findsOneWidget);

      await tester.tap(find.byKey(const Key('calendar-confirm-publish')));
      await tester.pumpAndSettle();

      expect(fakeSync.upserts, hasLength(1));
      expect(fakeSync.upserts.single.$1.title, 'FM Lecture');
      expect(fakeSync.upserts.single.$2, 'cal-main');

      final savedTasks = await store.loadAll();
      expect(savedTasks[0].googleEventId, 'evt-1');
      expect(savedTasks[1].googleEventId, isNull);

      // Edit task 1 locally with a newer timestamp so next sync proposes Update.
      await store.update(
        savedTasks[0].copyWith(title: 'FM Lecture Updated'),
        updatedAt: savedTasks[0].updatedAt!.add(const Duration(minutes: 2)),
      );

      await tester.tap(find.byKey(const Key('schedule-sync-calendar')));
      await tester.pumpAndSettle();
      expect(find.text('Update'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
    },
  );

  testWidgets(
    'sync pulls external events into Today & schedule, schedules around them, and excludes from publish',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore([
        GridTask(
          id: 1,
          title: 'Flexible Study',
          kind: TaskKind.flexibleTask,
          date: today,
          durationMinutes: 60,
          calendar: TaskCalendar.collegeMain,
        ),
      ], const PlannerSettings(dayStartMinutes: 480, breakMinutes: 15));
      final fakeSync = _FakeCalendarSyncService(
        remoteEvents: [
          RemoteCalendarEvent(
            eventId: 'ext-1',
            calendarId: 'cal-research',
            calendar: TaskCalendar.research,
            title: 'Nogogeni Meeting',
            start: DateTime(today.year, today.month, today.day, 8, 0),
            end: DateTime(today.year, today.month, today.day, 9, 0),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridDashboard(store: store, calendarSyncService: fakeSync),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-sync-calendar')));
      await tester.pumpAndSettle();

      // Unified sync pulled Nogogeni Meeting and opens review sheet for unlinked Flexible Study.
      expect(find.text('Review Google Calendar sync'), findsOneWidget);
      await tester.tap(find.byKey(const Key('calendar-skip-push')));
      await tester.pumpAndSettle();

      expect(find.text('Nogogeni Meeting'), findsWidgets);

      await tester.tap(find.byKey(const Key('grid-today-preview')));
      await tester.pumpAndSettle();

      expect(find.text('08:00 – 09:00'), findsOneWidget);
      expect(find.text('Nogogeni Meeting'), findsOneWidget);
      expect(find.text('Google Calendar · Research'), findsOneWidget);
      expect(find.text('09:00 – 09:15'), findsOneWidget);
      expect(find.text('09:15 – 10:15'), findsOneWidget);

      await tester.tap(find.byKey(const Key('schedule-sync-calendar')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Nogogeni Meeting'),
        ),
        findsNothing,
      );
      expect(find.text('Publish 1 event'), findsOneWidget);
    },
  );

  testWidgets(
    'tapping external event edits/moves it or deletes it from Google Calendar',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore(const []);
      final fakeSync = _FakeCalendarSyncService(
        remoteEvents: [
          RemoteCalendarEvent(
            eventId: 'ext-1',
            calendarId: 'cal-research',
            calendar: TaskCalendar.research,
            title: 'Lab Sync',
            start: DateTime(today.year, today.month, today.day, 10, 0),
            end: DateTime(today.year, today.month, today.day, 11, 0),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridDashboard(store: store, calendarSyncService: fakeSync),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-sync-calendar')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-today-preview')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('external-event-ext-1')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('external-title-input')),
        'Lab Review',
      );
      await tester.tap(find.byKey(const Key('external-calendar-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('College | Sides').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('external-save-button')));
      await tester.tap(find.byKey(const Key('external-save-button')));
      await tester.pumpAndSettle();

      expect(fakeSync.updates, hasLength(1));
      expect(fakeSync.updates.single.title, 'Lab Review');
      expect(fakeSync.updates.single.calendar, TaskCalendar.collegeSides);
      expect(find.text('Lab Review'), findsOneWidget);
      expect(find.text('Google Calendar · College | Sides'), findsOneWidget);

      await tester.tap(find.byKey(const Key('external-event-ext-1')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('external-delete-button')),
      );
      await tester.tap(find.byKey(const Key('external-delete-button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('external-confirm-delete')));
      await tester.pumpAndSettle();

      expect(fakeSync.deletes, [('ext-1', 'cal-college-sides')]);
      expect(find.text('Lab Review'), findsNothing);
    },
  );

  testWidgets(
    'deleting a synced task prompts to delete from Google Calendar too',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore([
        GridTask(
          id: 1,
          title: 'Synced Lecture',
          kind: TaskKind.fixedClass,
          date: today,
          startMinutes: 540,
          durationMinutes: 60,
          calendar: TaskCalendar.mainSchedule,
          googleEventId: 'evt-synced-1',
          googleCalendarId: 'cal-main',
        ),
      ]);
      final fakeSync = _FakeCalendarSyncService();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridDashboard(store: store, calendarSyncService: fakeSync),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('task-delete-1')));
      await tester.tap(find.byKey(const Key('task-delete-1')));
      await tester.pumpAndSettle();

      expect(find.text('Delete from Google Calendar too?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete-both-calendar')));
      await tester.pumpAndSettle();

      expect(fakeSync.deletes, [('evt-synced-1', 'cal-main')]);
      expect(await store.loadAll(), isEmpty);
    },
  );

  testWidgets(
    'Tasks header omits schedule button and Calendar shows day schedule button only for non-today dates',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final monday = today.subtract(Duration(days: today.weekday - 1));
      final otherDay = today == monday
          ? monday.add(const Duration(days: 1))
          : monday;

      final store = _MemoryTaskStore([
        GridTask(
          id: 1,
          title: 'Other day lab',
          kind: TaskKind.fixedClass,
          date: otherDay,
          startMinutes: 600,
          durationMinutes: 60,
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GridDashboard(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('grid-open-selected-schedule')),
        findsNothing,
      );
      expect(find.byKey(const Key('calendar-open-day-schedule')), findsNothing);

      final calendarFinder = find.byKey(const Key('grid-calendar-preview'));
      await tester.scrollUntilVisible(
        calendarFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('calendar-open-day-schedule')), findsNothing);

      final otherDayFinder = find.byKey(Key('grid-day-${otherDay.day}'));
      await tester.ensureVisible(otherDayFinder);
      await tester.tap(otherDayFinder);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('grid-open-selected-schedule')),
        findsNothing,
      );
      final openDayScheduleFinder = find.byKey(
        const Key('calendar-open-day-schedule'),
      );
      await tester.scrollUntilVisible(
        openDayScheduleFinder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(openDayScheduleFinder);
      expect(openDayScheduleFinder, findsOneWidget);

      await tester.tap(openDayScheduleFinder);
      await tester.pumpAndSettle();

      expect(find.text('Other day lab'), findsOneWidget);
      expect(find.byKey(const Key('schedule-sync-calendar')), findsOneWidget);
    },
  );

  testWidgets(
    'sync shows external event in Calendar section and allows editing and deleting it directly',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore(const []);
      final fakeSync = _FakeCalendarSyncService(
        remoteEvents: [
          RemoteCalendarEvent(
            eventId: 'ext-1',
            calendarId: 'cal-research',
            calendar: TaskCalendar.research,
            title: 'Lab Sync',
            start: DateTime(today.year, today.month, today.day, 10, 0),
            end: DateTime(today.year, today.month, today.day, 11, 0),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridDashboard(store: store, calendarSyncService: fakeSync),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-sync-calendar')));
      await tester.pumpAndSettle();

      final calendarCard = find.byKey(
        const Key('calendar-external-event-ext-1'),
      );
      await tester.scrollUntilVisible(
        calendarCard,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(calendarCard);
      await tester.pumpAndSettle();

      expect(calendarCard, findsOneWidget);
      expect(
        find.descendant(of: calendarCard, matching: find.text('10:00 – 11:00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: calendarCard, matching: find.text('Lab Sync')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: calendarCard,
          matching: find.text('Google Calendar · Research'),
        ),
        findsOneWidget,
      );

      await tester.tap(calendarCard);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('external-title-input')),
        'Lab Review',
      );
      await tester.tap(find.byKey(const Key('external-calendar-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('College | Sides').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('external-save-button')));
      await tester.tap(find.byKey(const Key('external-save-button')));
      await tester.pumpAndSettle();

      expect(fakeSync.updates, hasLength(1));
      expect(fakeSync.updates.single.title, 'Lab Review');
      expect(fakeSync.updates.single.calendar, TaskCalendar.collegeSides);
      expect(
        find.descendant(of: calendarCard, matching: find.text('Lab Review')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: calendarCard,
          matching: find.text('Google Calendar · College | Sides'),
        ),
        findsOneWidget,
      );
      expect(
        find.text('Updated "Lab Review" in Google Calendar.'),
        findsOneWidget,
      );

      await tester.ensureVisible(calendarCard);
      await tester.tap(calendarCard);
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('external-delete-button')),
      );
      await tester.tap(find.byKey(const Key('external-delete-button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('external-confirm-delete')));
      await tester.pumpAndSettle();

      expect(fakeSync.deletes, [('ext-1', 'cal-college-sides')]);
      expect(calendarCard, findsNothing);
      expect(
        find.text('Deleted "Lab Review" from Google Calendar.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Paste list parses batch lines, lets user switch calendar, and saves checked tasks',
    (tester) async {
      final store = _MemoryTaskStore();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GridDashboard(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-batch-plan')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('batch-plan-input')),
        'CAD Assignment for 3h tonight\nLab Report 90m',
      );
      await tester.tap(find.byKey(const Key('batch-plan-parse')));
      await tester.pumpAndSettle();

      expect(find.text('CAD Assignment'), findsOneWidget);
      expect(find.text('Lab Report'), findsOneWidget);
      expect(find.text('Add 2 tasks'), findsOneWidget);

      await tester.tap(find.byKey(const Key('batch-draft-calendar-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('College | Sides').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('batch-draft-check-0')));
      await tester.pumpAndSettle();
      expect(find.text('Add 1 task'), findsOneWidget);

      await tester.tap(find.byKey(const Key('batch-plan-save')));
      await tester.pumpAndSettle();

      final saved = await store.loadAll();
      expect(saved, hasLength(1));
      expect(saved.single.title, 'Lab Report');
      expect(saved.single.durationMinutes, 90);
      expect(saved.single.calendar, TaskCalendar.collegeSides);
    },
  );

  testWidgets(
    'editing synced task calendar preserves sync link and plotted start time',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore([
        GridTask(
          id: 1,
          title: 'CAD Assignment',
          kind: TaskKind.fixedClass,
          date: today,
          startMinutes: 19 * 60,
          durationMinutes: 180,
          calendar: TaskCalendar.mainSchedule,
          googleEventId: 'evt-cad',
          googleCalendarId: 'cal-main',
          updatedAt: DateTime.utc(2026, 12, 7, 1, 0),
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GridDashboard(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('task-edit-1')));
      await tester.tap(find.byKey(const Key('task-edit-1')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('task-calendar-dropdown')),
      );
      await tester.tap(find.byKey(const Key('task-calendar-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('College | Main').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('save-task-button')));
      await tester.tap(find.byKey(const Key('save-task-button')));
      await tester.pumpAndSettle();

      final saved = (await store.loadAll()).single;
      expect(saved.calendar, TaskCalendar.collegeMain);
      expect(saved.startMinutes, 19 * 60);
      expect(saved.googleEventId, 'evt-cad');
      expect(saved.googleCalendarId, 'cal-main');
    },
  );

  testWidgets(
    'unified sync pulls remote-newer event into schedule and Calendar card without publish sheet',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore([
        GridTask(
          id: 1,
          title: 'Co Work PSB Project',
          kind: TaskKind.flexibleTask,
          date: today,
          durationMinutes: 120,
          calendar: TaskCalendar.collegeMain,
          googleEventId: 'evt-psb',
          googleCalendarId: 'cal-college-main',
          updatedAt: DateTime.utc(2026, 12, 7, 1, 0),
        ),
      ]);
      final fakeSync = _FakeCalendarSyncService(
        remoteEvents: [
          RemoteCalendarEvent(
            eventId: 'evt-psb',
            calendarId: 'cal-college-main',
            calendar: TaskCalendar.collegeMain,
            title: 'Co Work PSB Project',
            start: DateTime(today.year, today.month, today.day, 10, 0),
            end: DateTime(today.year, today.month, today.day, 12, 0),
            updatedAt: DateTime.utc(2026, 12, 7, 2, 0),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridDashboard(store: store, calendarSyncService: fakeSync),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-sync-calendar')));
      await tester.pumpAndSettle();

      // Everything is already in sync after pulling remote-newer time, so no publish modal opens.
      expect(find.byType(BottomSheet), findsNothing);
      final updated = (await store.loadAll()).single;
      expect(updated.kind, TaskKind.fixedClass);
      expect(updated.startMinutes, 10 * 60);

      // Calendar card still shows linked Google Calendar event so view matches Google Calendar.
      final calCard = find.byKey(const Key('calendar-external-event-evt-psb'));
      await tester.scrollUntilVisible(
        calCard,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(calCard, findsOneWidget);

      // Editing it from Calendar card also updates the linked local task.
      await tester.ensureVisible(calCard);
      await tester.tap(calCard);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('external-title-input')),
        'PSB Final Sprint',
      );
      await tester.ensureVisible(find.byKey(const Key('external-save-button')));
      await tester.tap(find.byKey(const Key('external-save-button')));
      await tester.pumpAndSettle();

      expect((await store.loadAll()).single.title, 'PSB Final Sprint');
    },
  );

  testWidgets(
    'editing a flexible task allows picking a start time and promotes it to fixed',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore([
        GridTask(
          id: 1,
          title: 'CAD Assignment',
          kind: TaskKind.flexibleTask,
          date: today,
          durationMinutes: 180,
          calendar: TaskCalendar.collegeMain,
        ),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: GridDashboard(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('task-edit-1')));
      await tester.tap(find.byKey(const Key('task-edit-1')));
      await tester.pumpAndSettle();

      expect(find.text('Set time'), findsOneWidget);

      await tester.tap(find.byKey(const Key('task-start-time-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.text('09:00'), findsOneWidget);

      // Switching back to Flexible task restores 'Set time'.
      await tester.tap(find.text('Flexible task'));
      await tester.pumpAndSettle();
      expect(find.text('Set time'), findsOneWidget);

      // Pick a time again and save as a pinned task.
      await tester.tap(find.byKey(const Key('task-start-time-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('save-task-button')));
      await tester.tap(find.byKey(const Key('save-task-button')));
      await tester.pumpAndSettle();

      final saved = (await store.loadAll()).single;
      expect(saved.kind, TaskKind.fixedClass);
      expect(saved.startMinutes, 9 * 60);
    },
  );

  testWidgets(
    'partial failure in CalendarReviewSheet removes succeeded draft before retry',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore([
        GridTask(
          id: 1,
          title: 'FM Lecture',
          kind: TaskKind.fixedClass,
          date: today,
          startMinutes: 540,
          durationMinutes: 60,
          calendar: TaskCalendar.mainSchedule,
        ),
        GridTask(
          id: 2,
          title: 'PSB Project',
          kind: TaskKind.flexibleTask,
          date: today,
          durationMinutes: 60,
          calendar: TaskCalendar.collegeMain,
        ),
      ], const PlannerSettings(dayStartMinutes: 540, breakMinutes: 15));
      final fakeSync = _FakeCalendarSyncService()
        ..failUpsertTitlesOnce.add('PSB Project');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridDashboard(store: store, calendarSyncService: fakeSync),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-sync-calendar')));
      await tester.pumpAndSettle();

      expect(find.text('Review Google Calendar sync'), findsOneWidget);
      expect(find.textContaining(_formatTestShortDate(today)), findsWidgets);
      expect(find.text('Publish 2 events'), findsOneWidget);

      await tester.tap(find.byKey(const Key('calendar-confirm-publish')));
      await tester.pumpAndSettle();

      // FM Lecture succeeded and was removed; PSB Project remains for retry.
      expect(find.text('Review Google Calendar sync'), findsOneWidget);
      expect(find.text('Simulated failure for PSB Project'), findsOneWidget);
      expect(find.byKey(const Key('calendar-draft-check-1')), findsNothing);
      expect(find.byKey(const Key('calendar-draft-check-2')), findsOneWidget);
      expect(find.text('Publish 1 event'), findsOneWidget);
      expect(fakeSync.upserts, hasLength(1));
      expect(fakeSync.upserts.single.$1.title, 'FM Lecture');

      // Retry publishes only PSB Project without duplicating FM Lecture.
      await tester.tap(find.byKey(const Key('calendar-confirm-publish')));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(fakeSync.upserts.map((u) => u.$1.title).toList(), [
        'FM Lecture',
        'PSB Project',
      ]);
    },
  );

  testWidgets(
    'deleting synced task Local only in FullDaySchedulePage immediately shows its Google Calendar event',
    (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = _MemoryTaskStore([
        GridTask(
          id: 1,
          title: 'Synced Lecture',
          kind: TaskKind.fixedClass,
          date: today,
          startMinutes: 540,
          durationMinutes: 60,
          calendar: TaskCalendar.mainSchedule,
          googleEventId: 'evt-synced-1',
          googleCalendarId: 'cal-main',
          updatedAt: DateTime.utc(2026, 12, 7, 1, 0),
        ),
      ]);
      final fakeSync = _FakeCalendarSyncService(
        remoteEvents: [
          RemoteCalendarEvent(
            eventId: 'evt-synced-1',
            calendarId: 'cal-main',
            calendar: TaskCalendar.mainSchedule,
            title: 'Synced Lecture',
            start: DateTime(today.year, today.month, today.day, 9, 0),
            end: DateTime(today.year, today.month, today.day, 10, 0),
            updatedAt: DateTime.utc(2026, 12, 7, 1, 0),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GridDashboard(store: store, calendarSyncService: fakeSync),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-sync-calendar')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('grid-today-preview')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('schedule-task-delete-1')), findsOneWidget);
      expect(
        find.byKey(const Key('external-event-evt-synced-1')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('schedule-task-delete-1')));
      await tester.pumpAndSettle();

      expect(find.text('Delete from Google Calendar too?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('delete-local-only')));
      await tester.pumpAndSettle();

      expect(fakeSync.deletes, isEmpty);
      expect(await store.loadAll(), isEmpty);
      expect(
        find.byKey(const Key('external-event-evt-synced-1')),
        findsOneWidget,
      );
      expect(find.text('Synced Lecture'), findsOneWidget);
      expect(find.text('Google Calendar · Main Schedule'), findsOneWidget);
    },
  );
}
