import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class Commitment {
  const Commitment({required this.category, required this.amount});

  final String category;
  final int amount;
}

enum BudgetCategoryKind { adjustable, normal }

class BudgetCategory {
  const BudgetCategory({
    this.id,
    required this.category,
    required this.amount,
    this.kind = BudgetCategoryKind.adjustable,
  });

  final int? id;
  final String category;
  final int amount;
  final BudgetCategoryKind kind;
}

class DailyExpense {
  const DailyExpense({
    required this.id,
    required this.categoryId,
    required this.amount,
    required this.spentOn,
  });

  final int id;
  final int categoryId;
  final int amount;
  final DateTime spentOn;
}

class CycleData {
  const CycleData({
    this.funds,
    this.defaultFunds,
    this.cycle2PayoutDay = 14,
    this.h1RuleEnabled = true,
    this.commitments = const [],
    this.budgetCategories = const [],
    this.expenses = const [],
  });

  final int? funds;
  final int? defaultFunds;
  final int cycle2PayoutDay;
  final bool h1RuleEnabled;
  final List<Commitment> commitments;
  final List<BudgetCategory> budgetCategories;
  final List<DailyExpense> expenses;
}

class CycleStore {
  CycleStore({this.databasePath});

  final String? databasePath;
  Database? _database;

  Future<Database> get _db async {
    if (_database != null) return _database!;
    final path =
        databasePath ?? join(await getDatabasesPath(), 'grid_vault.db');
    _database = await openDatabase(
      path,
      version: 4,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: _createSchema,
      onUpgrade: _upgradeSchema,
    );
    return _database!;
  }

  Future<void> _createSchema(Database db, int version) async {
    await db.execute(
      'CREATE TABLE cycle ('
      'id INTEGER PRIMARY KEY, '
      'funds INTEGER NOT NULL, '
      'default_funds INTEGER, '
      'cycle2_payout_day INTEGER NOT NULL DEFAULT 14, '
      'h1_rule_enabled INTEGER NOT NULL DEFAULT 1)',
    );
    await db.execute(
      'CREATE TABLE commitments ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'category TEXT NOT NULL, amount INTEGER NOT NULL, position INTEGER NOT NULL)',
    );
    await _createBudgetSchema(db);
  }

  Future<void> _createBudgetSchema(DatabaseExecutor db) async {
    await db.execute(
      'CREATE TABLE budget_categories ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'category TEXT NOT NULL, amount INTEGER NOT NULL, '
      "kind TEXT NOT NULL DEFAULT 'adjustable', position INTEGER NOT NULL)",
    );
    await db.execute(
      'CREATE TABLE daily_expenses ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'category_id INTEGER NOT NULL, amount INTEGER NOT NULL, spent_on TEXT NOT NULL, '
      'FOREIGN KEY(category_id) REFERENCES budget_categories(id) ON DELETE RESTRICT)',
    );
  }

  Future<void> _upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await _createBudgetSchema(db);
      await db.execute(
        'INSERT INTO budget_categories (id, category, amount, position) '
        'SELECT id, category, amount, position FROM commitments '
        'WHERE lower(trim(category)) IN (?, ?) ORDER BY position',
        ['food', 'gojek'],
      );
      await db.delete(
        'commitments',
        where: 'lower(trim(category)) IN (?, ?)',
        whereArgs: ['food', 'gojek'],
      );
    }
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE cycle ADD COLUMN default_funds INTEGER');
      final columns = await db.rawQuery('PRAGMA table_info(budget_categories)');
      final hasKind = columns.any((col) => col['name'] == 'kind');
      if (!hasKind) {
        await db.execute(
          'ALTER TABLE budget_categories '
          "ADD COLUMN kind TEXT NOT NULL DEFAULT 'adjustable'",
        );
      }
    }
    if (oldVersion < 4) {
      final cycleColumns = await db.rawQuery('PRAGMA table_info(cycle)');
      final hasPayoutDay = cycleColumns.any(
        (col) => col['name'] == 'cycle2_payout_day',
      );
      if (!hasPayoutDay) {
        await db.execute(
          'ALTER TABLE cycle '
          'ADD COLUMN cycle2_payout_day INTEGER NOT NULL DEFAULT 14',
        );
      }
      final hasH1Rule = cycleColumns.any(
        (col) => col['name'] == 'h1_rule_enabled',
      );
      if (!hasH1Rule) {
        await db.execute(
          'ALTER TABLE cycle '
          'ADD COLUMN h1_rule_enabled INTEGER NOT NULL DEFAULT 1',
        );
      }
    }
  }

  Future<CycleData> load() async {
    final db = await _db;
    final cycleRows = await db.query('cycle', where: 'id = ?', whereArgs: [1]);
    final commitmentRows = await db.query('commitments', orderBy: 'position');
    final categoryRows = await db.query(
      'budget_categories',
      orderBy: 'position',
    );
    final expenseRows = await db.query(
      'daily_expenses',
      orderBy: 'spent_on DESC, id DESC',
    );
    return CycleData(
      funds: cycleRows.isEmpty ? null : cycleRows.first['funds'] as int,
      defaultFunds: cycleRows.isEmpty
          ? null
          : cycleRows.first['default_funds'] as int?,
      cycle2PayoutDay: cycleRows.isEmpty
          ? 14
          : (cycleRows.first['cycle2_payout_day'] as int?) ?? 14,
      h1RuleEnabled: cycleRows.isEmpty
          ? true
          : ((cycleRows.first['h1_rule_enabled'] as int?) ?? 1) != 0,
      commitments: commitmentRows
          .map(
            (row) => Commitment(
              category: row['category'] as String,
              amount: row['amount'] as int,
            ),
          )
          .toList(),
      budgetCategories: categoryRows
          .map(
            (row) => BudgetCategory(
              id: row['id'] as int,
              category: row['category'] as String,
              amount: row['amount'] as int,
              kind: _parseCategoryKind(row['kind']),
            ),
          )
          .toList(),
      expenses: expenseRows
          .map(
            (row) => DailyExpense(
              id: row['id'] as int,
              categoryId: row['category_id'] as int,
              amount: row['amount'] as int,
              spentOn: DateTime.parse(row['spent_on'] as String),
            ),
          )
          .toList(),
    );
  }

  Future<CycleData> save(CycleData cycle) async {
    final funds = cycle.funds;
    if (funds == null || funds < 0) {
      throw ArgumentError.value(funds, 'funds', 'Must be non-negative.');
    }
    if (cycle.defaultFunds != null && cycle.defaultFunds! < 0) {
      throw ArgumentError.value(
        cycle.defaultFunds,
        'defaultFunds',
        'Must be non-negative.',
      );
    }
    if (cycle.cycle2PayoutDay < 2 || cycle.cycle2PayoutDay > 27) {
      throw ArgumentError.value(
        cycle.cycle2PayoutDay,
        'cycle2PayoutDay',
        'Must be between 2 and 27.',
      );
    }
    final reserved = _sum(cycle.commitments.map((entry) => entry.amount));
    if (reserved > funds) {
      throw ArgumentError('Commitments cannot exceed cycle funds.');
    }
    final categoryTotal = _sum(
      cycle.budgetCategories
          .where((entry) => entry.kind == BudgetCategoryKind.adjustable)
          .map((entry) => entry.amount),
    );
    if (categoryTotal > funds - reserved) {
      throw ArgumentError('Category budgets cannot exceed available funds.');
    }
    final categoryNames = <String>{};
    for (final category in cycle.budgetCategories) {
      final name = category.category.trim();
      if (name.isEmpty || !categoryNames.add(name.toLowerCase())) {
        throw ArgumentError(
          'Budget category names must be unique and non-empty.',
        );
      }
    }
    final ids = cycle.budgetCategories
        .map((category) => category.id)
        .whereType<int>()
        .toSet();
    if (ids.length !=
        cycle.budgetCategories
            .where((category) => category.id != null)
            .length) {
      throw ArgumentError('Budget category IDs must be unique.');
    }

    final db = await _db;
    await db.transaction((transaction) async {
      final existingCategories = await transaction.query(
        'budget_categories',
        columns: ['id'],
      );
      for (final row in existingCategories) {
        final id = row['id'] as int;
        if (!ids.contains(id)) {
          await transaction.delete(
            'budget_categories',
            where: 'id = ?',
            whereArgs: [id],
          );
        }
      }

      for (final category in cycle.budgetCategories) {
        if (category.id != null) {
          final existing = await transaction.query(
            'budget_categories',
            columns: ['id'],
            where: 'id = ?',
            whereArgs: [category.id],
          );
          if (existing.isEmpty) {
            throw StateError('Budget category no longer exists.');
          }
          if (category.kind == BudgetCategoryKind.adjustable) {
            final spent = await _spentFor(transaction, category.id!);
            if (category.amount < spent) {
              throw ArgumentError(
                'A category budget cannot be lower than its recorded spending.',
              );
            }
          }
        }
      }

      final totalSpent = await _totalSpent(transaction);
      if (totalSpent > funds - reserved) {
        throw ArgumentError(
          'Available funds after commitments cannot be lower than recorded spending.',
        );
      }

      await transaction.insert('cycle', {
        'id': 1,
        'funds': funds,
        'default_funds': cycle.defaultFunds,
        'cycle2_payout_day': cycle.cycle2PayoutDay,
        'h1_rule_enabled': cycle.h1RuleEnabled ? 1 : 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await transaction.delete('commitments');
      for (var index = 0; index < cycle.commitments.length; index++) {
        final commitment = cycle.commitments[index];
        if (commitment.category.trim().isEmpty || commitment.amount < 0) {
          throw ArgumentError('Commitments need a category and valid amount.');
        }
        await transaction.insert('commitments', {
          'category': commitment.category.trim(),
          'amount': commitment.amount,
          'position': index,
        });
      }

      for (var index = 0; index < cycle.budgetCategories.length; index++) {
        final category = cycle.budgetCategories[index];
        final values = {
          'category': category.category.trim(),
          'amount': category.kind == BudgetCategoryKind.normal
              ? 0
              : category.amount,
          'kind': category.kind.name,
          'position': index,
        };
        if (category.id == null) {
          await transaction.insert('budget_categories', values);
        } else {
          await transaction.update(
            'budget_categories',
            values,
            where: 'id = ?',
            whereArgs: [category.id],
          );
        }
      }
    });
    return load();
  }

  Future<DailyExpense> recordExpense({
    required int categoryId,
    required int amount,
    required DateTime spentOn,
  }) async {
    if (amount <= 0) {
      throw ArgumentError.value(amount, 'amount', 'Must be greater than zero.');
    }
    final db = await _db;
    late int expenseId;
    await db.transaction((transaction) async {
      final cycleRows = await transaction.query(
        'cycle',
        columns: ['funds'],
        where: 'id = ?',
        whereArgs: [1],
      );
      if (cycleRows.isEmpty) {
        throw StateError('Cycle has not been set up.');
      }
      final funds = cycleRows.first['funds'] as int;
      final commitmentRows = await transaction.query(
        'commitments',
        columns: ['amount'],
      );
      final reserved = _sum(commitmentRows.map((row) => row['amount'] as int));
      final totalSpent = await _totalSpent(transaction);
      if (amount > (funds - reserved) - totalSpent) {
        throw ArgumentError(
          'Expense exceeds the available cycle funds remaining.',
        );
      }

      final categoryRows = await transaction.query(
        'budget_categories',
        columns: ['amount', 'kind'],
        where: 'id = ?',
        whereArgs: [categoryId],
      );
      if (categoryRows.isEmpty) {
        throw StateError('Budget category no longer exists.');
      }
      final kind = _parseCategoryKind(categoryRows.first['kind']);
      if (kind == BudgetCategoryKind.adjustable) {
        final budget = categoryRows.first['amount'] as int;
        final spent = await _spentFor(transaction, categoryId);
        if (amount > budget - spent) {
          throw ArgumentError('Expense exceeds the category budget remaining.');
        }
      }
      expenseId = await transaction.insert('daily_expenses', {
        'category_id': categoryId,
        'amount': amount,
        'spent_on': spentOn.toIso8601String(),
      });
    });
    return DailyExpense(
      id: expenseId,
      categoryId: categoryId,
      amount: amount,
      spentOn: spentOn,
    );
  }

  Future<void> deleteExpense(int expenseId) async {
    final db = await _db;
    final deleted = await db.delete(
      'daily_expenses',
      where: 'id = ?',
      whereArgs: [expenseId],
    );
    if (deleted == 0) {
      throw StateError('Expense no longer exists.');
    }
  }

  BudgetCategoryKind _parseCategoryKind(Object? raw) {
    return switch (raw) {
      'normal' => BudgetCategoryKind.normal,
      _ => BudgetCategoryKind.adjustable,
    };
  }

  Future<int> _totalSpent(DatabaseExecutor db) async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS spent FROM daily_expenses',
    );
    return rows.single['spent'] as int;
  }

  Future<int> _spentFor(DatabaseExecutor db, int categoryId) async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(amount), 0) AS spent '
      'FROM daily_expenses WHERE category_id = ?',
      [categoryId],
    );
    return rows.single['spent'] as int;
  }

  int _sum(Iterable<int> amounts) {
    const maxInt = 0x7fffffffffffffff;
    var total = 0;
    for (final amount in amounts) {
      if (amount < 0 || amount > maxInt - total) {
        throw ArgumentError('Amount totals must be non-negative and in range.');
      }
      total += amount;
    }
    return total;
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
