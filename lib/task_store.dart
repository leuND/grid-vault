import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'day_planner.dart';

enum TaskKind { fixedClass, flexibleTask }

enum TaskCalendar { mainSchedule, collegeMain, collegeSides, research }

class GridTask {
  GridTask({
    this.id,
    required this.title,
    required this.kind,
    required DateTime date,
    this.startMinutes,
    required this.durationMinutes,
    this.isDone = false,
    this.calendar = TaskCalendar.collegeMain,
    this.googleEventId,
    this.googleCalendarId,
    DateTime? updatedAt,
  }) : date = DateTime(date.year, date.month, date.day),
       updatedAt = updatedAt?.toUtc();

  final int? id;
  final String title;
  final TaskKind kind;
  final DateTime date;
  final int? startMinutes;
  final int durationMinutes;
  final bool isDone;
  final TaskCalendar calendar;
  final String? googleEventId;
  final String? googleCalendarId;
  final DateTime? updatedAt;

  GridTask copyWith({
    int? id,
    String? title,
    TaskKind? kind,
    DateTime? date,
    int? startMinutes,
    bool clearStartMinutes = false,
    int? durationMinutes,
    bool? isDone,
    TaskCalendar? calendar,
    String? googleEventId,
    String? googleCalendarId,
    bool clearSyncLink = false,
    DateTime? updatedAt,
    bool clearUpdatedAt = false,
  }) {
    final nextKind = kind ?? this.kind;
    return GridTask(
      id: id ?? this.id,
      title: title ?? this.title,
      kind: nextKind,
      date: date ?? this.date,
      startMinutes: clearStartMinutes || nextKind == TaskKind.flexibleTask
          ? null
          : (startMinutes ?? this.startMinutes),
      durationMinutes: durationMinutes ?? this.durationMinutes,
      isDone: isDone ?? this.isDone,
      calendar: calendar ?? this.calendar,
      googleEventId: clearSyncLink
          ? null
          : (googleEventId ?? this.googleEventId),
      googleCalendarId: clearSyncLink
          ? null
          : (googleCalendarId ?? this.googleCalendarId),
      updatedAt: clearUpdatedAt ? null : (updatedAt ?? this.updatedAt),
    );
  }
}

class TaskStore {
  TaskStore({this.databasePath});

  final String? databasePath;
  Database? _database;

  Future<Database> get _db async {
    if (_database != null) return _database!;
    final path =
        databasePath ?? join(await getDatabasesPath(), 'grid_tasks.db');
    _database = await openDatabase(
      path,
      version: 5,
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
          'google_calendar_id TEXT, '
          'updated_at TEXT)',
        );
        await _createPlannerSettingsTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createPlannerSettingsTable(db);
        }
        if (oldVersion < 5) {
          final columns = await db.rawQuery('PRAGMA table_info(tasks)');
          final columnNames = columns
              .map((col) => col['name'] as String?)
              .toSet();
          if (oldVersion < 4) {
            if (!columnNames.contains('calendar')) {
              await db.execute(
                "ALTER TABLE tasks ADD COLUMN calendar TEXT NOT NULL DEFAULT 'collegeMain'",
              );
            }
            if (!columnNames.contains('google_event_id')) {
              await db.execute(
                'ALTER TABLE tasks ADD COLUMN google_event_id TEXT',
              );
            }
            if (!columnNames.contains('google_calendar_id')) {
              await db.execute(
                'ALTER TABLE tasks ADD COLUMN google_calendar_id TEXT',
              );
            }
          }
          if (!columnNames.contains('updated_at')) {
            await db.execute('ALTER TABLE tasks ADD COLUMN updated_at TEXT');
          }
        }
      },
    );
    return _database!;
  }

  static Future<void> _createPlannerSettingsTable(Database db) {
    return db.execute(
      'CREATE TABLE IF NOT EXISTS planner_settings ('
      'id INTEGER PRIMARY KEY, '
      'day_start_minutes INTEGER NOT NULL DEFAULT 480, '
      'break_minutes INTEGER NOT NULL DEFAULT 15, '
      'allow_past_midnight INTEGER NOT NULL DEFAULT 1)',
    );
  }

  Future<List<GridTask>> loadAll() async {
    final db = await _db;
    final rows = await db.query(
      'tasks',
      orderBy: 'task_date, CASE WHEN start_minutes IS NULL THEN 1 ELSE 0 END, start_minutes, id',
    );
    return rows.map(_rowToTask).toList();
  }

  GridTask _rowToTask(Map<String, Object?> row) {
    final rawUpdatedAt = row['updated_at'] as String?;
    return GridTask(
      id: row['id'] as int,
      title: row['title'] as String,
      kind: TaskKind.values.byName(row['kind'] as String),
      date: DateTime.parse(row['task_date'] as String),
      startMinutes: row['start_minutes'] as int?,
      durationMinutes: row['duration_minutes'] as int,
      isDone: (row['is_done'] as int) != 0,
      calendar: TaskCalendar.values.byName(
        (row['calendar'] as String?) ?? 'collegeMain',
      ),
      googleEventId: row['google_event_id'] as String?,
      googleCalendarId: row['google_calendar_id'] as String?,
      updatedAt: rawUpdatedAt != null
          ? DateTime.tryParse(rawUpdatedAt)?.toUtc()
          : null,
    );
  }

  ({String title, DateTime date, int? startMinutes}) _prepareTask(
    GridTask task,
  ) {
    final trimmedTitle = task.title.trim();
    if (trimmedTitle.isEmpty) {
      throw ArgumentError.value(task.title, 'title', 'Must not be empty.');
    }
    if (task.durationMinutes <= 0) {
      throw ArgumentError.value(
        task.durationMinutes,
        'durationMinutes',
        'Must be greater than zero.',
      );
    }
    if (task.kind == TaskKind.fixedClass || task.startMinutes != null) {
      final start = task.startMinutes;
      if (start == null || start < 0 || start >= 1440) {
        throw ArgumentError.value(
          start,
          'startMinutes',
          'Must be between 0 and 1439.',
        );
      }
    }
    return (
      title: trimmedTitle,
      date: DateTime(task.date.year, task.date.month, task.date.day),
      startMinutes: task.kind == TaskKind.fixedClass ? task.startMinutes : null,
    );
  }

  Future<GridTask> add(GridTask task) async {
    final prepared = _prepareTask(task);
    final ts = (task.updatedAt ?? DateTime.now()).toUtc();
    final db = await _db;
    final id = await db.insert('tasks', {
      'title': prepared.title,
      'kind': task.kind.name,
      'task_date': _formatDateKey(prepared.date),
      'start_minutes': prepared.startMinutes,
      'duration_minutes': task.durationMinutes,
      'is_done': task.isDone ? 1 : 0,
      'calendar': task.calendar.name,
      'google_event_id': task.googleEventId,
      'google_calendar_id': task.googleCalendarId,
      'updated_at': ts.toIso8601String(),
    });

    return GridTask(
      id: id,
      title: prepared.title,
      kind: task.kind,
      date: prepared.date,
      startMinutes: prepared.startMinutes,
      durationMinutes: task.durationMinutes,
      isDone: task.isDone,
      calendar: task.calendar,
      googleEventId: task.googleEventId,
      googleCalendarId: task.googleCalendarId,
      updatedAt: ts,
    );
  }

  Future<GridTask> update(GridTask task, {DateTime? updatedAt}) async {
    final id = task.id;
    if (id == null) {
      throw ArgumentError('Cannot update a task without an id.');
    }
    final prepared = _prepareTask(task);
    final ts = (updatedAt ?? DateTime.now()).toUtc();
    final db = await _db;
    await db.update(
      'tasks',
      {
        'title': prepared.title,
        'kind': task.kind.name,
        'calendar': task.calendar.name,
        'task_date': _formatDateKey(prepared.date),
        'start_minutes': prepared.startMinutes,
        'duration_minutes': task.durationMinutes,
        'is_done': task.isDone ? 1 : 0,
        'google_event_id': task.googleEventId,
        'google_calendar_id': task.googleCalendarId,
        'updated_at': ts.toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    return task.copyWith(
      title: prepared.title,
      date: prepared.date,
      startMinutes: prepared.startMinutes,
      updatedAt: ts,
    );
  }

  Future<void> setCalendarSyncLink(
    int id, {
    required String? googleEventId,
    required String? googleCalendarId,
    DateTime? updatedAt,
  }) async {
    final db = await _db;
    await db.update(
      'tasks',
      {
        'google_event_id': googleEventId,
        'google_calendar_id': googleCalendarId,
        if (updatedAt != null)
          'updated_at': updatedAt.toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setDone(int id, bool isDone) async {
    final db = await _db;
    await db.update(
      'tasks',
      {'is_done': isDone ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> delete(int id) async {
    final db = await _db;
    await db.delete('tasks', where: 'id = ?', whereArgs: [id]);
  }

  Future<PlannerSettings> loadPlannerSettings() async {
    final db = await _db;
    final rows = await db.query(
      'planner_settings',
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );
    if (rows.isEmpty) {
      return const PlannerSettings();
    }
    final row = rows.first;
    return PlannerSettings(
      dayStartMinutes: row['day_start_minutes'] as int,
      breakMinutes: row['break_minutes'] as int,
      allowPastMidnight: (row['allow_past_midnight'] as int) != 0,
    );
  }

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
    final db = await _db;
    await db.insert('planner_settings', {
      'id': 1,
      'day_start_minutes': settings.dayStartMinutes,
      'break_minutes': settings.breakMinutes,
      'allow_past_midnight': settings.allowPastMidnight ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }

  static String _formatDateKey(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}
