import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grid_vault/cycle_store.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'stores cycle funds and commitment entries across store instances',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'grid-vault-test-',
      );
      final databasePath = join(directory.path, 'cycle.db');
      final firstStore = CycleStore(databasePath: databasePath);
      const cycle = CycleData(
        funds: 9007199254740993,
        commitments: [
          Commitment(category: 'Rent', amount: 1250000),
          Commitment(category: 'Internet', amount: 250000),
        ],
      );

      try {
        await firstStore.save(cycle);
        await firstStore.close();

        final secondStore = CycleStore(databasePath: databasePath);
        final restored = await secondStore.load();
        expect(restored.funds, cycle.funds);
        expect(
          restored.commitments
              .map((entry) => (entry.category, entry.amount))
              .toList(),
          [('Rent', 1250000), ('Internet', 250000)],
        );
        await secondStore.close();
      } finally {
        await firstStore.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test('migrates only Food and Gojek commitments into cycle budgets', () async {
    final directory = await Directory.systemTemp.createTemp(
      'grid-vault-migration-',
    );
    final databasePath = join(directory.path, 'cycle.db');

    try {
      final legacyDatabase = await openDatabase(
        databasePath,
        version: 1,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE cycle (id INTEGER PRIMARY KEY, funds INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE commitments ('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, '
            'amount INTEGER NOT NULL, position INTEGER NOT NULL)',
          );
        },
      );
      await legacyDatabase.insert('cycle', {'id': 1, 'funds': 1000000});
      for (final (position, category, amount) in [
        (0, 'Food', 400000),
        (1, 'Gojek', 150000),
        (2, 'Gallon water', 50000),
      ]) {
        await legacyDatabase.insert('commitments', {
          'category': category,
          'amount': amount,
          'position': position,
        });
      }
      await legacyDatabase.close();

      final store = CycleStore(databasePath: databasePath);
      final restored = await store.load();
      expect(
        restored.budgetCategories
            .map((category) => (category.category, category.amount))
            .toList(),
        [('Food', 400000), ('Gojek', 150000)],
      );
      expect(
        restored.commitments
            .map((commitment) => (commitment.category, commitment.amount))
            .toList(),
        [('Gallon water', 50000)],
      );
      await store.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'spending cannot exceed a budget or let a budget fall below spending',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'grid-vault-budget-',
      );
      final store = CycleStore(databasePath: join(directory.path, 'cycle.db'));
      try {
        final saved = await store.save(
          const CycleData(
            funds: 1000,
            budgetCategories: [BudgetCategory(category: 'Food', amount: 800)],
          ),
        );
        final categoryId = saved.budgetCategories.single.id!;
        await store.recordExpense(
          categoryId: categoryId,
          amount: 300,
          spentOn: DateTime(2026, 12, 6),
        );
        final afterSpending = await store.load();
        expect(afterSpending.expenses.single.amount, 300);
        expect(afterSpending.expenses.single.categoryId, categoryId);
        await expectLater(
          store.recordExpense(
            categoryId: categoryId,
            amount: 501,
            spentOn: DateTime(2026, 12, 6),
          ),
          throwsArgumentError,
        );
        await expectLater(
          store.save(
            const CycleData(
              funds: 1000,
              commitments: [Commitment(category: 'Water', amount: 300)],
              budgetCategories: [BudgetCategory(category: 'Food', amount: 701)],
            ),
          ),
          throwsArgumentError,
        );
        await expectLater(
          store.save(
            CycleData(
              funds: 1000,
              budgetCategories: [
                BudgetCategory(id: categoryId, category: 'Food', amount: 299),
              ],
            ),
          ),
          throwsArgumentError,
        );
      } finally {
        await store.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test('migrates v2 database to v3 preserving data and defaulting kind to adjustable', () async {
    final directory = await Directory.systemTemp.createTemp(
      'grid-vault-v2-v3-',
    );
    final databasePath = join(directory.path, 'cycle.db');

    try {
      final v2Db = await openDatabase(
        databasePath,
        version: 2,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE cycle (id INTEGER PRIMARY KEY, funds INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE commitments ('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, '
            'amount INTEGER NOT NULL, position INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE budget_categories ('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, '
            'amount INTEGER NOT NULL, position INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE daily_expenses ('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, category_id INTEGER NOT NULL, '
            'amount INTEGER NOT NULL, spent_on TEXT NOT NULL)',
          );
        },
      );
      await v2Db.insert('cycle', {'id': 1, 'funds': 1000000});
      await v2Db.insert('commitments', {
        'category': 'Rent',
        'amount': 200000,
        'position': 0,
      });
      final foodId = await v2Db.insert('budget_categories', {
        'category': 'Food',
        'amount': 500000,
        'position': 0,
      });
      await v2Db.insert('daily_expenses', {
        'category_id': foodId,
        'amount': 75000,
        'spent_on': DateTime(2026, 12, 6).toIso8601String(),
      });
      await v2Db.close();

      final store = CycleStore(databasePath: databasePath);
      final restored = await store.load();
      expect(restored.funds, 1000000);
      expect(restored.defaultFunds, isNull);
      expect(restored.commitments.single.category, 'Rent');
      expect(restored.commitments.single.amount, 200000);
      expect(restored.budgetCategories.single.category, 'Food');
      expect(restored.budgetCategories.single.amount, 500000);
      expect(
        restored.budgetCategories.single.kind,
        BudgetCategoryKind.adjustable,
      );
      expect(restored.expenses.single.amount, 75000);
      await store.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test(
    'deleteExpense removes an expense and frees budget and balance',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'grid-vault-delete-expense-',
      );
      final store = CycleStore(databasePath: join(directory.path, 'cycle.db'));
      try {
        final saved = await store.save(
          const CycleData(
            funds: 1000,
            budgetCategories: [BudgetCategory(category: 'Food', amount: 800)],
          ),
        );
        final categoryId = saved.budgetCategories.single.id!;
        final expense = await store.recordExpense(
          categoryId: categoryId,
          amount: 300,
          spentOn: DateTime(2026, 12, 6),
        );
        await expectLater(
          store.recordExpense(
            categoryId: categoryId,
            amount: 501,
            spentOn: DateTime(2026, 12, 6),
          ),
          throwsArgumentError,
        );

        await store.deleteExpense(expense.id);
        final afterDelete = await store.load();
        expect(afterDelete.expenses, isEmpty);

        final replacement = await store.recordExpense(
          categoryId: categoryId,
          amount: 501,
          spentOn: DateTime(2026, 12, 6),
        );
        expect(replacement.amount, 501);

        await expectLater(store.deleteExpense(9999), throwsStateError);
      } finally {
        await store.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test('normal category spends freely up to remaining cycle money without a category cap', () async {
    final directory = await Directory.systemTemp.createTemp(
      'grid-vault-normal-kind-',
    );
    final store = CycleStore(databasePath: join(directory.path, 'cycle.db'));
    try {
      final saved = await store.save(
        const CycleData(
          funds: 1000,
          commitments: [Commitment(category: 'Rent', amount: 200)],
          budgetCategories: [
            BudgetCategory(
              category: 'Food',
              amount: 300,
              kind: BudgetCategoryKind.adjustable,
            ),
            BudgetCategory(
              category: 'Gojek',
              amount: 999,
              kind: BudgetCategoryKind.normal,
            ),
          ],
        ),
      );
      final foodId = saved.budgetCategories[0].id!;
      final gojek = saved.budgetCategories[1];
      expect(gojek.kind, BudgetCategoryKind.normal);
      expect(gojek.amount, 0);

      await store.recordExpense(
        categoryId: foodId,
        amount: 100,
        spentOn: DateTime(2026, 12, 6),
      );

      final gojekExpense = await store.recordExpense(
        categoryId: gojek.id!,
        amount: 700,
        spentOn: DateTime(2026, 12, 6),
      );
      expect(gojekExpense.amount, 700);

      await expectLater(
        store.recordExpense(
          categoryId: gojek.id!,
          amount: 1,
          spentOn: DateTime(2026, 12, 6),
        ),
        throwsArgumentError,
      );

      await expectLater(
        store.save(
          CycleData(
            funds: 999,
            commitments: const [Commitment(category: 'Rent', amount: 200)],
            budgetCategories: saved.budgetCategories,
          ),
        ),
        throwsArgumentError,
      );

      final resaved = await store.save(
        CycleData(
          funds: 1000,
          commitments: const [Commitment(category: 'Rent', amount: 200)],
          budgetCategories: saved.budgetCategories,
        ),
      );
      expect(resaved.expenses, hasLength(2));
    } finally {
      await store.close();
      await directory.delete(recursive: true);
    }
  });

  test('persists defaultFunds across store instances', () async {
    final directory = await Directory.systemTemp.createTemp(
      'grid-vault-default-funds-',
    );
    final databasePath = join(directory.path, 'cycle.db');
    final firstStore = CycleStore(databasePath: databasePath);
    try {
      await firstStore.save(
        const CycleData(funds: 1200000, defaultFunds: 1500000),
      );
      await firstStore.close();

      final secondStore = CycleStore(databasePath: databasePath);
      final restored = await secondStore.load();
      expect(restored.funds, 1200000);
      expect(restored.defaultFunds, 1500000);

      await expectLater(
        secondStore.save(const CycleData(funds: 1000, defaultFunds: -1)),
        throwsArgumentError,
      );
      await secondStore.close();
    } finally {
      await firstStore.close();
      await directory.delete(recursive: true);
    }
  });

  test('migrates v3 database to v4 preserving data and defaulting cycle rules', () async {
    final directory = await Directory.systemTemp.createTemp(
      'grid-vault-v3-v4-',
    );
    final databasePath = join(directory.path, 'cycle.db');

    try {
      final v3Db = await openDatabase(
        databasePath,
        version: 3,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE cycle ('
            'id INTEGER PRIMARY KEY, funds INTEGER NOT NULL, '
            'default_funds INTEGER)',
          );
          await db.execute(
            'CREATE TABLE commitments ('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, '
            'amount INTEGER NOT NULL, position INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE budget_categories ('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, '
            "amount INTEGER NOT NULL, kind TEXT NOT NULL DEFAULT 'adjustable', "
            'position INTEGER NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE daily_expenses ('
            'id INTEGER PRIMARY KEY AUTOINCREMENT, category_id INTEGER NOT NULL, '
            'amount INTEGER NOT NULL, spent_on TEXT NOT NULL)',
          );
        },
      );
      await v3Db.insert('cycle', {
        'id': 1,
        'funds': 1650000,
        'default_funds': 1650000,
      });
      await v3Db.close();

      final store = CycleStore(databasePath: databasePath);
      final restored = await store.load();
      expect(restored.funds, 1650000);
      expect(restored.defaultFunds, 1650000);
      expect(restored.cycle2PayoutDay, 14);
      expect(restored.h1RuleEnabled, isTrue);

      await store.save(
        const CycleData(
          funds: 1650000,
          defaultFunds: 1650000,
          cycle2PayoutDay: 15,
          h1RuleEnabled: false,
        ),
      );
      final updated = await store.load();
      expect(updated.cycle2PayoutDay, 15);
      expect(updated.h1RuleEnabled, isFalse);

      await expectLater(
        store.save(const CycleData(funds: 1000, cycle2PayoutDay: 1)),
        throwsArgumentError,
      );
      await expectLater(
        store.save(const CycleData(funds: 1000, cycle2PayoutDay: 28)),
        throwsArgumentError,
      );
      await store.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });
}
