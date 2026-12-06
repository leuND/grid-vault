import 'package:flutter_test/flutter_test.dart';
import 'package:grid_vault/day_planner.dart';
import 'package:grid_vault/grid_dashboard.dart';
import 'package:grid_vault/task_store.dart';
import 'package:material_ui/material_ui.dart';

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
    final created = GridTask(
      id: _nextId++,
      title: task.title.trim(),
      kind: task.kind,
      date: task.date,
      startMinutes: task.kind == TaskKind.fixedClass ? task.startMinutes : null,
      durationMinutes: task.durationMinutes,
      isDone: task.isDone,
      calendar: task.calendar,
    );
    _tasks.add(created);
    return created;
  }

  @override
  Future<GridTask> update(GridTask task) async {
    final updated = task.copyWith(
      title: task.title.trim(),
      startMinutes: task.kind == TaskKind.fixedClass ? task.startMinutes : null,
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
}
