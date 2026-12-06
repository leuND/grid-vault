import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

enum TaskKind { fixedClass, flexibleTask }

class GridTask {
  GridTask({
    this.id,
    required this.title,
    required this.kind,
    required DateTime date,
    this.startMinutes,
    required this.durationMinutes,
    this.isDone = false,
  }) : date = DateTime(date.year, date.month, date.day);

  final int? id;
  final String title;
  final TaskKind kind;
  final DateTime date;
  final int? startMinutes;
  final int durationMinutes;
  final bool isDone;

  GridTask copyWith({
    int? id,
    String? title,
    TaskKind? kind,
    DateTime? date,
    int? startMinutes,
    bool clearStartMinutes = false,
    int? durationMinutes,
    bool? isDone,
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
    return _database!;
  }

  Future<List<GridTask>> loadAll() async {
    final db = await _db;
    final rows = await db.query(
      'tasks',
      orderBy: 'task_date, CASE WHEN start_minutes IS NULL THEN 1 ELSE 0 END, start_minutes, id',
    );
    return rows.map((row) {
      return GridTask(
        id: row['id'] as int,
        title: row['title'] as String,
        kind: TaskKind.values.byName(row['kind'] as String),
        date: DateTime.parse(row['task_date'] as String),
        startMinutes: row['start_minutes'] as int?,
        durationMinutes: row['duration_minutes'] as int,
        isDone: (row['is_done'] as int) != 0,
      );
    }).toList();
  }

  Future<GridTask> add(GridTask task) async {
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

    final storedStartMinutes = task.kind == TaskKind.fixedClass
        ? task.startMinutes
        : null;
    final normalizedDate = DateTime(
      task.date.year,
      task.date.month,
      task.date.day,
    );

    final db = await _db;
    final id = await db.insert('tasks', {
      'title': trimmedTitle,
      'kind': task.kind.name,
      'task_date': _formatDateKey(normalizedDate),
      'start_minutes': storedStartMinutes,
      'duration_minutes': task.durationMinutes,
      'is_done': task.isDone ? 1 : 0,
    });

    return GridTask(
      id: id,
      title: trimmedTitle,
      kind: task.kind,
      date: normalizedDate,
      startMinutes: storedStartMinutes,
      durationMinutes: task.durationMinutes,
      isDone: task.isDone,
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
