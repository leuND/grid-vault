import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

enum CommitmentKind { fixedCommitment, jagoPocket }

enum CommitmentCycle { everyCycle, cycle1, cycle2 }

class Commitment {
  const Commitment({
    required this.category,
    required this.amount,
    this.kind = CommitmentKind.fixedCommitment,
    this.cycle = CommitmentCycle.everyCycle,
    this.startsNextCycle = false,
    this.remainingCycles,
  });

  final String category;
  final int amount;
  final CommitmentKind kind;
  final CommitmentCycle cycle;
  final bool startsNextCycle;
  final int? remainingCycles;

  bool appliesToCycle(int cycleNumber) {
    if (startsNextCycle) return false;
    return switch (cycle) {
      CommitmentCycle.everyCycle => true,
      CommitmentCycle.cycle1 => cycleNumber == 1,
      CommitmentCycle.cycle2 => cycleNumber == 2,
    };
  }
}

int reservedTotalForCycle(
  Iterable<Commitment> commitments, {
  required int cycleNumber,
}) {
  return commitments
      .where((entry) => entry.appliesToCycle(cycleNumber))
      .fold<int>(0, (sum, entry) => sum + entry.amount);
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

class CommitmentExpense {
  const CommitmentExpense({
    required this.id,
    required this.commitmentCategory,
    required this.amount,
    required this.spentOn,
  });

  final int id;
  final String commitmentCategory;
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
    this.commitmentExpenses = const [],
  });

  final int? funds;
  final int? defaultFunds;
  final int cycle2PayoutDay;
  final bool h1RuleEnabled;
  final List<Commitment> commitments;
  final List<BudgetCategory> budgetCategories;
  final List<DailyExpense> expenses;
  final List<CommitmentExpense> commitmentExpenses;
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
      version: 7,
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
      'category TEXT NOT NULL, amount INTEGER NOT NULL, '
      "kind TEXT NOT NULL DEFAULT 'fixedCommitment', "
      "cycle_scope TEXT NOT NULL DEFAULT 'everyCycle', "
      'starts_next_cycle INTEGER NOT NULL DEFAULT 0, '
      'remaining_cycles INTEGER, '
      'position INTEGER NOT NULL)',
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
    await db.execute(
      'CREATE TABLE commitment_expenses ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'commitment_category TEXT NOT NULL, amount INTEGER NOT NULL, spent_on TEXT NOT NULL)',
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
    if (oldVersion < 5) {
      final commitmentColumns = await db.rawQuery(
        'PRAGMA table_info(commitments)',
      );
      final hasKind = commitmentColumns.any((col) => col['name'] == 'kind');
      if (!hasKind) {
        await db.execute(
          'ALTER TABLE commitments '
          "ADD COLUMN kind TEXT NOT NULL DEFAULT 'fixedCommitment'",
        );
      }
      final hasCycleScope = commitmentColumns.any(
        (col) => col['name'] == 'cycle_scope',
      );
      if (!hasCycleScope) {
        await db.execute(
          'ALTER TABLE commitments '
          "ADD COLUMN cycle_scope TEXT NOT NULL DEFAULT 'everyCycle'",
        );
      }
    }
    if (oldVersion < 6) {
      final commitmentColumns = await db.rawQuery(
        'PRAGMA table_info(commitments)',
      );
      if (!commitmentColumns.any((col) => col['name'] == 'starts_next_cycle')) {
        await db.execute(
          'ALTER TABLE commitments '
          'ADD COLUMN starts_next_cycle INTEGER NOT NULL DEFAULT 0',
        );
      }
      if (!commitmentColumns.any((col) => col['name'] == 'remaining_cycles')) {
        await db.execute(
          'ALTER TABLE commitments '
          'ADD COLUMN remaining_cycles INTEGER',
        );
      }
    }
    if (oldVersion < 7) {
      await db.execute(
        'CREATE TABLE IF NOT EXISTS commitment_expenses ('
        'id INTEGER PRIMARY KEY AUTOINCREMENT, '
        'commitment_category TEXT NOT NULL, amount INTEGER NOT NULL, spent_on TEXT NOT NULL)',
      );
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
    final commitmentExpenseRows = await db.query(
      'commitment_expenses',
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
              kind: _parseCommitmentKind(row['kind']),
              cycle: _parseCommitmentCycle(row['cycle_scope']),
              startsNextCycle: ((row['starts_next_cycle'] as int?) ?? 0) != 0,
              remainingCycles: row['remaining_cycles'] as int?,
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
      commitmentExpenses: commitmentExpenseRows
          .map(
            (row) => CommitmentExpense(
              id: row['id'] as int,
              commitmentCategory: row['commitment_category'] as String,
              amount: row['amount'] as int,
              spentOn: DateTime.parse(row['spent_on'] as String),
            ),
          )
          .toList(),
    );
  }

  Future<CycleData> save(CycleData cycle, {int activeCycleNumber = 1}) async {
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
    final reserved = _sum(
      cycle.commitments
          .where((entry) => entry.appliesToCycle(activeCycleNumber))
          .map((entry) => entry.amount),
    );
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
          'kind': commitment.kind.name,
          'cycle_scope': commitment.cycle.name,
          'starts_next_cycle': commitment.startsNextCycle ? 1 : 0,
          'remaining_cycles': commitment.remainingCycles,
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

  Future<CycleData> saveCycleRules({
    required int cycle2PayoutDay,
    required bool h1RuleEnabled,
  }) async {
    if (cycle2PayoutDay < 2 || cycle2PayoutDay > 27) {
      throw ArgumentError.value(
        cycle2PayoutDay,
        'cycle2PayoutDay',
        'Must be between 2 and 27.',
      );
    }
    final db = await _db;
    final updated = await db.update(
      'cycle',
      {
        'cycle2_payout_day': cycle2PayoutDay,
        'h1_rule_enabled': h1RuleEnabled ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: [1],
    );
    if (updated == 0) {
      throw StateError('Cycle has not been set up.');
    }
    return load();
  }

  Future<DailyExpense> recordExpense({
    required int categoryId,
    required int amount,
    required DateTime spentOn,
    int activeCycleNumber = 1,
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
        columns: ['amount', 'cycle_scope', 'starts_next_cycle'],
      );
      final reserved = _sum(
        commitmentRows
            .where(
              (row) =>
                  ((row['starts_next_cycle'] as int?) ?? 0) == 0 &&
                  _appliesCycleScope(row['cycle_scope'], activeCycleNumber),
            )
            .map((row) => row['amount'] as int),
      );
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

  Future<CommitmentExpense> recordCommitmentExpense({
    required String commitmentCategory,
    required int amount,
    required DateTime spentOn,
    int activeCycleNumber = 1,
  }) async {
    final name = commitmentCategory.trim();
    if (name.isEmpty || amount <= 0) {
      throw ArgumentError('Enter a valid commitment and positive amount.');
    }
    final db = await _db;
    late int id;
    await db.transaction((transaction) async {
      final rows = await transaction.query(
        'commitments',
        columns: ['category', 'amount', 'cycle_scope', 'starts_next_cycle'],
      );
      final limit = _sum(
        rows
            .where(
              (row) =>
                  (row['category'] as String).trim().toLowerCase() ==
                      name.toLowerCase() &&
                  ((row['starts_next_cycle'] as int?) ?? 0) == 0 &&
                  _appliesCycleScope(row['cycle_scope'], activeCycleNumber),
            )
            .map((row) => row['amount'] as int),
      );
      if (limit <= 0) {
        throw StateError('Commitment is not active this cycle.');
      }
      final spentRows = await transaction.rawQuery(
        'SELECT COALESCE(SUM(amount), 0) AS spent '
        'FROM commitment_expenses WHERE lower(trim(commitment_category)) = ?',
        [name.toLowerCase()],
      );
      final alreadySpent = spentRows.single['spent'] as int;
      if (amount > limit - alreadySpent) {
        throw ArgumentError('Expense exceeds the commitment amount remaining.');
      }
      id = await transaction.insert('commitment_expenses', {
        'commitment_category': name,
        'amount': amount,
        'spent_on': spentOn.toIso8601String(),
      });
    });
    return CommitmentExpense(
      id: id,
      commitmentCategory: name,
      amount: amount,
      spentOn: spentOn,
    );
  }

  Future<void> deleteCommitmentExpense(int id) async {
    final db = await _db;
    final deleted = await db.delete(
      'commitment_expenses',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (deleted == 0) {
      throw StateError('Commitment expense no longer exists.');
    }
  }

  Future<CycleData> startNewCycle({
    required int newFunds,
    int activeCycleNumber = 1,
  }) async {
    if (newFunds < 0) {
      throw ArgumentError.value(newFunds, 'newFunds', 'Must be non-negative.');
    }
    final db = await _db;
    await db.transaction((transaction) async {
      final cycleRows = await transaction.query(
        'cycle',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [1],
      );
      if (cycleRows.isEmpty) {
        throw StateError('Cycle has not been set up.');
      }
      final previousCycleNumber = activeCycleNumber == 1 ? 2 : 1;
      final commitmentRows = await transaction.query(
        'commitments',
        columns: [
          'id',
          'amount',
          'cycle_scope',
          'starts_next_cycle',
          'remaining_cycles',
        ],
      );
      var reserved = 0;
      for (final row in commitmentRows) {
        final id = row['id'] as int;
        final amount = row['amount'] as int;
        final scope = row['cycle_scope'];
        final startsNext = ((row['starts_next_cycle'] as int?) ?? 0) != 0;
        final remaining = row['remaining_cycles'] as int?;

        var keep = true;
        if (startsNext) {
          await transaction.update(
            'commitments',
            {'starts_next_cycle': 0},
            where: 'id = ?',
            whereArgs: [id],
          );
        } else if (remaining != null &&
            _appliesCycleScope(scope, previousCycleNumber)) {
          if (remaining <= 1) {
            await transaction.delete(
              'commitments',
              where: 'id = ?',
              whereArgs: [id],
            );
            keep = false;
          } else {
            await transaction.update(
              'commitments',
              {'remaining_cycles': remaining - 1},
              where: 'id = ?',
              whereArgs: [id],
            );
          }
        }
        if (keep && _appliesCycleScope(scope, activeCycleNumber)) {
          reserved = _sum([reserved, amount]);
        }
      }
      if (reserved > newFunds) {
        throw ArgumentError(
          'New cycle funds must cover existing fixed commitments.',
        );
      }

      await transaction.update(
        'cycle',
        {'funds': newFunds},
        where: 'id = ?',
        whereArgs: [1],
      );
      await transaction.delete('daily_expenses');
      await transaction.delete('commitment_expenses');

      final categoryRows = await transaction.query(
        'budget_categories',
        columns: ['amount', 'kind'],
      );
      final adjustableTotal = _sum(
        categoryRows
            .where(
              (row) =>
                  _parseCategoryKind(row['kind']) ==
                  BudgetCategoryKind.adjustable,
            )
            .map((row) => row['amount'] as int),
      );
      if (adjustableTotal > newFunds - reserved) {
        await transaction.update(
          'budget_categories',
          {'amount': 0},
          where: 'kind = ?',
          whereArgs: [BudgetCategoryKind.adjustable.name],
        );
      }
    });
    return load();
  }

  BudgetCategoryKind _parseCategoryKind(Object? raw) {
    return switch (raw) {
      'normal' => BudgetCategoryKind.normal,
      _ => BudgetCategoryKind.adjustable,
    };
  }

  CommitmentKind _parseCommitmentKind(Object? raw) {
    return switch (raw) {
      'jagoPocket' => CommitmentKind.jagoPocket,
      _ => CommitmentKind.fixedCommitment,
    };
  }

  CommitmentCycle _parseCommitmentCycle(Object? raw) {
    return switch (raw) {
      'cycle1' => CommitmentCycle.cycle1,
      'cycle2' => CommitmentCycle.cycle2,
      _ => CommitmentCycle.everyCycle,
    };
  }

  bool _appliesCycleScope(Object? rawScope, int cycleNumber) {
    return switch (_parseCommitmentCycle(rawScope)) {
      CommitmentCycle.everyCycle => true,
      CommitmentCycle.cycle1 => cycleNumber == 1,
      CommitmentCycle.cycle2 => cycleNumber == 2,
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
