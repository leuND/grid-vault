import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
}
