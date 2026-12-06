import 'package:flutter_test/flutter_test.dart';
import 'package:grid_vault/grid_dashboard.dart';
import 'package:grid_vault/task_store.dart';
import 'package:material_ui/material_ui.dart';

class _MemoryTaskStore extends TaskStore {
  _MemoryTaskStore([List<GridTask> initial = const []]) {
    for (final task in initial) {
      final id = _nextId++;
      _tasks.add(task.copyWith(id: task.id ?? id));
    }
  }

  final List<GridTask> _tasks = [];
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
    );
    _tasks.add(created);
    return created;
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
  Future<void> close() async {}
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
    expect(find.text('Other day seminar'), findsNothing);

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

    // Today preview keeps today's task; Tasks list switches to otherDay's task.
    expect(find.text('Today study block'), findsOneWidget);
    expect(find.text('Other day seminar'), findsOneWidget);
  });
}
