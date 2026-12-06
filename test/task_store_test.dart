import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grid_vault/day_planner.dart';
import 'package:grid_vault/task_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late String dbPath;

  setUp(() async {
    final tempDir = await Directory.systemTemp.createTemp('task_store_test_');
    dbPath = p.join(tempDir.path, 'grid_tasks.db');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
  });

  TaskStore openStore() {
    final store = TaskStore(databasePath: dbPath);
    addTearDown(store.close);
    return store;
  }

  test(
    'persists fixed classes and flexible tasks across store instances',
    () async {
      final store = openStore();
      final createdClass = await store.add(
        GridTask(
          title: '  Linear Algebra  ',
          kind: TaskKind.fixedClass,
          date: DateTime(2026, 12, 7, 14, 30),
          startMinutes: 540,
          durationMinutes: 90,
        ),
      );
      final createdTask = await store.add(
        GridTask(
          title: 'Problem set',
          kind: TaskKind.flexibleTask,
          date: DateTime(2026, 12, 7, 21, 0),
          startMinutes: 600,
          durationMinutes: 45,
        ),
      );

      expect(createdClass.id, isNotNull);
      expect(createdClass.title, 'Linear Algebra');
      expect(createdClass.date, DateTime(2026, 12, 7));
      expect(createdClass.startMinutes, 540);
      expect(createdTask.startMinutes, isNull);

      await store.close();

      final reopened = openStore();
      final loaded = await reopened.loadAll();

      expect(loaded, hasLength(2));
      expect(loaded[0].id, createdClass.id);
      expect(loaded[0].title, 'Linear Algebra');
      expect(loaded[0].kind, TaskKind.fixedClass);
      expect(loaded[0].date, DateTime(2026, 12, 7));
      expect(loaded[0].startMinutes, 540);
      expect(loaded[0].durationMinutes, 90);
      expect(loaded[0].isDone, isFalse);

      expect(loaded[1].id, createdTask.id);
      expect(loaded[1].title, 'Problem set');
      expect(loaded[1].kind, TaskKind.flexibleTask);
      expect(loaded[1].startMinutes, isNull);
      expect(loaded[1].durationMinutes, 45);
      expect(loaded[1].isDone, isFalse);
    },
  );

  test('updates done state and deletes tasks persistently', () async {
    final store = openStore();
    final first = await store.add(
      GridTask(
        title: 'Physics lab',
        kind: TaskKind.fixedClass,
        date: DateTime(2026, 12, 8),
        startMinutes: 630,
        durationMinutes: 120,
      ),
    );
    final second = await store.add(
      GridTask(
        title: 'Read notes',
        kind: TaskKind.flexibleTask,
        date: DateTime(2026, 12, 8),
        durationMinutes: 30,
      ),
    );

    await store.setDone(first.id!, true);
    await store.delete(second.id!);
    await store.close();

    final reopened = openStore();
    final loaded = await reopened.loadAll();
    expect(loaded, hasLength(1));
    expect(loaded.single.id, first.id);
    expect(loaded.single.isDone, isTrue);

    await reopened.setDone(first.id!, false);
    final updated = await reopened.loadAll();
    expect(updated.single.isDone, isFalse);
  });

  test('validates title, duration, and startMinutes', () async {
    final store = openStore();
    final day = DateTime(2026, 12, 9);

    await expectLater(
      store.add(
        GridTask(
          title: '   ',
          kind: TaskKind.flexibleTask,
          date: day,
          durationMinutes: 60,
        ),
      ),
      throwsArgumentError,
    );

    await expectLater(
      store.add(
        GridTask(
          title: 'Valid title',
          kind: TaskKind.flexibleTask,
          date: day,
          durationMinutes: 0,
        ),
      ),
      throwsArgumentError,
    );

    await expectLater(
      store.add(
        GridTask(
          title: 'Valid title',
          kind: TaskKind.flexibleTask,
          date: day,
          durationMinutes: -15,
        ),
      ),
      throwsArgumentError,
    );

    await expectLater(
      store.add(
        GridTask(
          title: 'Calculus',
          kind: TaskKind.fixedClass,
          date: day,
          durationMinutes: 60,
        ),
      ),
      throwsArgumentError,
    );

    await expectLater(
      store.add(
        GridTask(
          title: 'Calculus',
          kind: TaskKind.fixedClass,
          date: day,
          startMinutes: -1,
          durationMinutes: 60,
        ),
      ),
      throwsArgumentError,
    );

    await expectLater(
      store.add(
        GridTask(
          title: 'Calculus',
          kind: TaskKind.fixedClass,
          date: day,
          startMinutes: 1440,
          durationMinutes: 60,
        ),
      ),
      throwsArgumentError,
    );

    await expectLater(
      store.add(
        GridTask(
          title: 'Invalid flex start',
          kind: TaskKind.flexibleTask,
          date: day,
          startMinutes: 1440,
          durationMinutes: 60,
        ),
      ),
      throwsArgumentError,
    );
  });

  test('migrates v1 database to v2 while preserving existing tasks', () async {
    final v1Db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE tasks ('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'title TEXT NOT NULL, '
          'kind TEXT NOT NULL, '
          'task_date TEXT NOT NULL, '
          'start_minutes INTEGER, '
          'duration_minutes INTEGER NOT NULL, '
          'is_done INTEGER NOT NULL DEFAULT 0)',
        );
      },
    );
    await v1Db.insert('tasks', {
      'title': 'Existing v1 task',
      'kind': TaskKind.fixedClass.name,
      'task_date': '2026-12-06',
      'start_minutes': 600,
      'duration_minutes': 90,
      'is_done': 0,
    });
    await v1Db.close();

    final store = openStore();
    final tasks = await store.loadAll();
    expect(tasks, hasLength(1));
    expect(tasks.single.title, 'Existing v1 task');
    expect(tasks.single.startMinutes, 600);

    final settings = await store.loadPlannerSettings();
    expect(settings.dayStartMinutes, 480);
    expect(settings.breakMinutes, 15);
    expect(settings.allowPastMidnight, isTrue);
  });

  test('persists and validates planner settings', () async {
    final store = openStore();
    final initial = await store.loadPlannerSettings();
    expect(initial.dayStartMinutes, 480);
    expect(initial.breakMinutes, 15);
    expect(initial.allowPastMidnight, isTrue);

    await store.savePlannerSettings(
      const PlannerSettings(
        dayStartMinutes: 510,
        breakMinutes: 20,
        allowPastMidnight: false,
      ),
    );
    await store.close();

    final reopened = openStore();
    final loaded = await reopened.loadPlannerSettings();
    expect(loaded.dayStartMinutes, 510);
    expect(loaded.breakMinutes, 20);
    expect(loaded.allowPastMidnight, isFalse);

    await expectLater(
      reopened.savePlannerSettings(const PlannerSettings(dayStartMinutes: -1)),
      throwsArgumentError,
    );
    await expectLater(
      reopened.savePlannerSettings(
        const PlannerSettings(dayStartMinutes: 1381),
      ),
      throwsArgumentError,
    );
    await expectLater(
      reopened.savePlannerSettings(const PlannerSettings(breakMinutes: -1)),
      throwsArgumentError,
    );
    await expectLater(
      reopened.savePlannerSettings(const PlannerSettings(breakMinutes: 61)),
      throwsArgumentError,
    );
  });

  test(
    'persists TaskCalendar, updates existing tasks, and migrates v2 to v3',
    () async {
      final v2Db = await openDatabase(
        dbPath,
        version: 2,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE tasks ('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'title TEXT NOT NULL, '
            'kind TEXT NOT NULL, '
            'task_date TEXT NOT NULL, '
            'start_minutes INTEGER, '
            'duration_minutes INTEGER NOT NULL, '
            'is_done INTEGER NOT NULL DEFAULT 0)',
          );
          await db.execute(
            'CREATE TABLE planner_settings ('
            'id INTEGER PRIMARY KEY, '
            'day_start_minutes INTEGER NOT NULL DEFAULT 480, '
            'break_minutes INTEGER NOT NULL DEFAULT 15, '
            'allow_past_midnight INTEGER NOT NULL DEFAULT 1)',
          );
        },
      );
      await v2Db.insert('tasks', {
        'title': 'Legacy v2 task',
        'kind': TaskKind.flexibleTask.name,
        'task_date': '2026-12-06',
        'duration_minutes': 45,
        'is_done': 0,
      });
      await v2Db.close();

      final store = openStore();
      final migrated = await store.loadAll();
      expect(migrated.single.calendar, TaskCalendar.collegeMain);

      final added = await store.add(
        GridTask(
          title: 'Nogogeni telemetry',
          kind: TaskKind.flexibleTask,
          date: DateTime(2026, 12, 7),
          durationMinutes: 90,
          calendar: TaskCalendar.research,
        ),
      );
      expect(added.calendar, TaskCalendar.research);

      final edited = await store.update(
        added.copyWith(
          title: 'FM Lecture',
          kind: TaskKind.fixedClass,
          date: DateTime(2026, 12, 8),
          startMinutes: 930,
          durationMinutes: 110,
          calendar: TaskCalendar.mainSchedule,
        ),
      );
      expect(edited.title, 'FM Lecture');
      expect(edited.calendar, TaskCalendar.mainSchedule);

      await store.close();
      final reopened = openStore();
      final reloaded = (await reopened.loadAll()).firstWhere(
        (task) => task.id == added.id,
      );
      expect(reloaded.title, 'FM Lecture');
      expect(reloaded.kind, TaskKind.fixedClass);
      expect(reloaded.startMinutes, 930);
      expect(reloaded.durationMinutes, 110);
      expect(reloaded.calendar, TaskCalendar.mainSchedule);
    },
  );

  test('persists google_event_id and google_calendar_id via setCalendarSyncLink and migrates v3 to v4', () async {
    final v3Db = await openDatabase(
      dbPath,
      version: 3,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE tasks ('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'title TEXT NOT NULL, '
          'kind TEXT NOT NULL, '
          'task_date TEXT NOT NULL, '
          'start_minutes INTEGER, '
          'duration_minutes INTEGER NOT NULL, '
          'is_done INTEGER NOT NULL DEFAULT 0, '
          "calendar TEXT NOT NULL DEFAULT 'collegeMain')",
        );
        await db.execute(
          'CREATE TABLE planner_settings ('
          'id INTEGER PRIMARY KEY, '
          'day_start_minutes INTEGER NOT NULL DEFAULT 480, '
          'break_minutes INTEGER NOT NULL DEFAULT 15, '
          'allow_past_midnight INTEGER NOT NULL DEFAULT 1)',
        );
      },
    );
    final legacyId = await v3Db.insert('tasks', {
      'title': 'Legacy v3 task',
      'kind': TaskKind.flexibleTask.name,
      'task_date': '2026-12-06',
      'duration_minutes': 60,
      'is_done': 0,
      'calendar': TaskCalendar.research.name,
    });
    await v3Db.close();

    final store = openStore();
    final migrated = (await store.loadAll()).single;
    expect(migrated.id, legacyId);
    expect(migrated.googleEventId, isNull);
    expect(migrated.googleCalendarId, isNull);

    await store.setCalendarSyncLink(
      legacyId,
      googleEventId: 'evt-42',
      googleCalendarId: 'cal-research',
    );
    await store.close();

    final reopened = openStore();
    final linked = (await reopened.loadAll()).single;
    expect(linked.googleEventId, 'evt-42');
    expect(linked.googleCalendarId, 'cal-research');
  });

  test('tracks UTC updatedAt on add/update/link, preserves it on setDone, supports unlinking, and migrates v4 to v5', () async {
    final v4Db = await openDatabase(
      dbPath,
      version: 4,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE tasks ('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'title TEXT NOT NULL, '
          'kind TEXT NOT NULL, '
          'task_date TEXT NOT NULL, '
          'start_minutes INTEGER, '
          'duration_minutes INTEGER NOT NULL, '
          'is_done INTEGER NOT NULL DEFAULT 0, '
          "calendar TEXT NOT NULL DEFAULT 'collegeMain', "
          'google_event_id TEXT, '
          'google_calendar_id TEXT)',
        );
        await db.execute(
          'CREATE TABLE planner_settings ('
          'id INTEGER PRIMARY KEY, '
          'day_start_minutes INTEGER NOT NULL DEFAULT 480, '
          'break_minutes INTEGER NOT NULL DEFAULT 15, '
          'allow_past_midnight INTEGER NOT NULL DEFAULT 1)',
        );
      },
    );
    final legacyV4Id = await v4Db.insert('tasks', {
      'title': 'Legacy v4 task',
      'kind': TaskKind.fixedClass.name,
      'task_date': '2026-12-06',
      'start_minutes': 540,
      'duration_minutes': 60,
      'is_done': 0,
      'calendar': TaskCalendar.mainSchedule.name,
      'google_event_id': 'evt-legacy',
      'google_calendar_id': 'cal-main',
    });
    await v4Db.close();

    final store = openStore();
    final migrated = (await store.loadAll()).single;
    expect(migrated.id, legacyV4Id);
    expect(migrated.updatedAt, isNull);

    final t1 = DateTime.utc(2026, 12, 6, 8, 0, 0);
    final added = await store.add(
      GridTask(
        title: 'CAD Assignment',
        kind: TaskKind.flexibleTask,
        date: DateTime(2026, 12, 6),
        durationMinutes: 120,
        updatedAt: t1,
      ),
    );
    expect(added.updatedAt, t1);
    expect(added.updatedAt!.isUtc, isTrue);

    // setDone must NOT change updated_at.
    await store.setDone(added.id!, true);
    final afterDone = (await store.loadAll()).firstWhere(
      (t) => t.id == added.id,
    );
    expect(afterDone.isDone, isTrue);
    expect(afterDone.updatedAt, t1);

    // update writes explicit updatedAt in UTC.
    final t2 = DateTime.utc(2026, 12, 6, 9, 30, 0);
    final updated = await store.update(
      afterDone.copyWith(title: 'CAD Assignment v2'),
      updatedAt: t2,
    );
    expect(updated.updatedAt, t2);

    // setCalendarSyncLink updates updated_at when passed, and can unlink with nulls.
    final t3 = DateTime.utc(2026, 12, 6, 10, 0, 0);
    await store.setCalendarSyncLink(
      added.id!,
      googleEventId: 'evt-cad',
      googleCalendarId: 'cal-college-main',
      updatedAt: t3,
    );
    final afterLink = (await store.loadAll()).firstWhere(
      (t) => t.id == added.id,
    );
    expect(afterLink.googleEventId, 'evt-cad');
    expect(afterLink.googleCalendarId, 'cal-college-main');
    expect(afterLink.updatedAt, t3);

    await store.setCalendarSyncLink(
      added.id!,
      googleEventId: null,
      googleCalendarId: null,
    );
    await store.close();

    final reopened = openStore();
    final afterUnlink = (await reopened.loadAll()).firstWhere(
      (t) => t.id == added.id,
    );
    expect(afterUnlink.googleEventId, isNull);
    expect(afterUnlink.googleCalendarId, isNull);
    expect(afterUnlink.updatedAt, t3);

    final cleared = afterUnlink.copyWith(clearUpdatedAt: true);
    expect(cleared.updatedAt, isNull);
  });
}
