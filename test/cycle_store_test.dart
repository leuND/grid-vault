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

  test('startNewCycle clears expenses, preserves rules & commitments, and resets budgets only when needed', () async {
    final directory = await Directory.systemTemp.createTemp(
      'grid-vault-rollover-',
    );
    final store = CycleStore(databasePath: join(directory.path, 'cycle.db'));
    try {
      final saved = await store.save(
        const CycleData(
          funds: 1650000,
          defaultFunds: 1650000,
          cycle2PayoutDay: 15,
          h1RuleEnabled: false,
          commitments: [Commitment(category: 'Claude', amount: 117000)],
          budgetCategories: [
            BudgetCategory(category: 'Food', amount: 900000),
            BudgetCategory(
              category: 'Gojek',
              amount: 0,
              kind: BudgetCategoryKind.normal,
            ),
          ],
        ),
      );
      await store.recordExpense(
        categoryId: saved.budgetCategories.first.id!,
        amount: 200000,
        spentOn: DateTime(2026, 12, 6),
      );

      // Same/enough funds keeps existing adjustable budgets intact while clearing expenses.
      final rolled = await store.startNewCycle(newFunds: 1650000);
      expect(rolled.funds, 1650000);
      expect(rolled.defaultFunds, 1650000);
      expect(rolled.cycle2PayoutDay, 15);
      expect(rolled.h1RuleEnabled, isFalse);
      expect(rolled.commitments, hasLength(1));
      expect(rolled.expenses, isEmpty);
      expect(rolled.budgetCategories[0].amount, 900000);

      // Lower new funds (still >= commitments) resets adjustable budgets to 0 cleanly.
      final shrunk = await store.startNewCycle(newFunds: 500000);
      expect(shrunk.funds, 500000);
      expect(shrunk.budgetCategories[0].amount, 0);

      // Below commitments is rejected.
      await expectLater(
        store.startNewCycle(newFunds: 100000),
        throwsArgumentError,
      );
    } finally {
      await store.close();
      await directory.delete(recursive: true);
    }
  });

  test('migrates v4 database to v5 and applies per-cycle commitments and Jago pockets', () async {
    final directory = await Directory.systemTemp.createTemp(
      'grid-vault-v4-v5-',
    );
    final databasePath = join(directory.path, 'cycle.db');

    try {
      final v4Db = await openDatabase(
        databasePath,
        version: 4,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE cycle ('
            'id INTEGER PRIMARY KEY, funds INTEGER NOT NULL, '
            'default_funds INTEGER, '
            'cycle2_payout_day INTEGER NOT NULL DEFAULT 14, '
            'h1_rule_enabled INTEGER NOT NULL DEFAULT 1)',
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
      await v4Db.insert('cycle', {'id': 1, 'funds': 1650000});
      await v4Db.insert('commitments', {
        'category': 'Water',
        'amount': 22000,
        'position': 0,
      });
      await v4Db.close();

      final store = CycleStore(databasePath: databasePath);
      final migrated = await store.load();
      expect(migrated.commitments, hasLength(1));
      expect(migrated.commitments.single.kind, CommitmentKind.fixedCommitment);
      expect(migrated.commitments.single.cycle, CommitmentCycle.everyCycle);

      final saved = await store.save(
        const CycleData(
          funds: 500000,
          commitments: [
            Commitment(
              category: 'Claude',
              amount: 117000,
              kind: CommitmentKind.fixedCommitment,
              cycle: CommitmentCycle.cycle1,
            ),
            Commitment(
              category: 'Laundry',
              amount: 40000,
              kind: CommitmentKind.fixedCommitment,
              cycle: CommitmentCycle.cycle2,
            ),
            Commitment(
              category: 'Monthly saving',
              amount: 50000,
              kind: CommitmentKind.jagoPocket,
              cycle: CommitmentCycle.cycle1,
            ),
            Commitment(
              category: 'Emergency fund',
              amount: 100000,
              kind: CommitmentKind.jagoPocket,
              cycle: CommitmentCycle.cycle1,
            ),
          ],
          budgetCategories: [
            BudgetCategory(
              category: 'Food',
              amount: 0,
              kind: BudgetCategoryKind.normal,
            ),
          ],
        ),
        activeCycleNumber: 1,
      );
      expect(reservedTotalForCycle(saved.commitments, cycleNumber: 1), 267000);
      expect(reservedTotalForCycle(saved.commitments, cycleNumber: 2), 40000);

      // On Cycle 1 (267k reserved), spending 250k out of 500k fails (only 233k left).
      await expectLater(
        store.recordExpense(
          categoryId: saved.budgetCategories.single.id!,
          amount: 250000,
          spentOn: DateTime(2026, 12, 6),
          activeCycleNumber: 1,
        ),
        throwsArgumentError,
      );

      // On Cycle 2 (only 40k reserved), spending 250k succeeds (460k left).
      await store.recordExpense(
        categoryId: saved.budgetCategories.single.id!,
        amount: 250000,
        spentOn: DateTime(2026, 12, 20),
        activeCycleNumber: 2,
      );

      // Rollover on Cycle 2 only requires covering Cycle 2 commitments (40k).
      final rolled = await store.startNewCycle(
        newFunds: 100000,
        activeCycleNumber: 2,
      );
      expect(rolled.funds, 100000);
      expect(rolled.commitments, hasLength(4));
      await store.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('saveCycleRules updates payout day and H-1 rule in Cycle 2 without tripping on Cycle 1 commitments', () async {
    final directory = await Directory.systemTemp.createTemp(
      'grid-vault-save-rules-',
    );
    final store = CycleStore(databasePath: join(directory.path, 'cycle.db'));
    try {
      await expectLater(
        store.saveCycleRules(cycle2PayoutDay: 15, h1RuleEnabled: false),
        throwsStateError,
      );
      await expectLater(
        store.saveCycleRules(cycle2PayoutDay: 1, h1RuleEnabled: true),
        throwsArgumentError,
      );
      await expectLater(
        store.saveCycleRules(cycle2PayoutDay: 28, h1RuleEnabled: true),
        throwsArgumentError,
      );

      await store.save(
        const CycleData(
          funds: 200000,
          defaultFunds: 1650000,
          commitments: [
            Commitment(
              category: 'Claude',
              amount: 117000,
              kind: CommitmentKind.fixedCommitment,
              cycle: CommitmentCycle.cycle1,
            ),
            Commitment(
              category: 'Emergency fund',
              amount: 150000,
              kind: CommitmentKind.jagoPocket,
              cycle: CommitmentCycle.cycle1,
            ),
            Commitment(
              category: 'Laundry',
              amount: 40000,
              kind: CommitmentKind.fixedCommitment,
              cycle: CommitmentCycle.cycle2,
            ),
          ],
          budgetCategories: [
            BudgetCategory(
              category: 'Food',
              amount: 0,
              kind: BudgetCategoryKind.normal,
            ),
          ],
        ),
        activeCycleNumber: 2,
      );

      final updated = await store.saveCycleRules(
        cycle2PayoutDay: 16,
        h1RuleEnabled: false,
      );
      expect(updated.cycle2PayoutDay, 16);
      expect(updated.h1RuleEnabled, isFalse);
      expect(updated.funds, 200000);
      expect(updated.defaultFunds, 1650000);
      expect(updated.commitments, hasLength(3));
      expect(updated.budgetCategories, hasLength(1));
    } finally {
      await store.close();
      await directory.delete(recursive: true);
    }
  });

  test('supports next-cycle deferral and limited cycle repetitions on rollover', () async {
    final directory = await Directory.systemTemp.createTemp('cycle_store_v6_');
    final store = CycleStore(databasePath: '${directory.path}/grid_vault.db');
    try {
      await store.save(
        const CycleData(
          funds: 500000,
          commitments: [
            Commitment(
              category: 'Cloud',
              amount: 44000,
              cycle: CommitmentCycle.cycle1,
              startsNextCycle: true,
            ),
            Commitment(
              category: 'One-off repair',
              amount: 50000,
              cycle: CommitmentCycle.everyCycle,
              remainingCycles: 1,
            ),
            Commitment(
              category: 'Installment',
              amount: 100000,
              cycle: CommitmentCycle.everyCycle,
              remainingCycles: 2,
            ),
          ],
        ),
        activeCycleNumber: 1,
      );

      final initial = await store.load();
      // Cloud is deferred so it does not apply to current Cycle 1.
      expect(reservedTotalForCycle(initial.commitments, cycleNumber: 1), 150000);

      // Rollover to Cycle 2: One-off expires, Installment decrements to 1, Cloud activates for future Cycle 1.
      final cycle2 = await store.startNewCycle(newFunds: 500000, activeCycleNumber: 2);
      expect(cycle2.commitments.map((c) => c.category).toList(), ['Cloud', 'Installment']);
      expect(cycle2.commitments[0].startsNextCycle, isFalse);
      expect(cycle2.commitments[1].remainingCycles, 1);
      expect(reservedTotalForCycle(cycle2.commitments, cycleNumber: 2), 100000);

      // Rollover to next month's Cycle 1: Installment expires, Cloud now deducts 44k.
      final nextCycle1 = await store.startNewCycle(newFunds: 500000, activeCycleNumber: 1);
      expect(nextCycle1.commitments.map((c) => c.category).toList(), ['Cloud']);
      expect(reservedTotalForCycle(nextCycle1.commitments, cycleNumber: 1), 44000);
    } finally {
      await store.close();
      await directory.delete(recursive: true);
    }
  });

  test('tracks commitment envelope spending without double-deducting and resets on rollover', () async {
    final directory = await Directory.systemTemp.createTemp('cycle_store_v7_');
    final store = CycleStore(databasePath: '${directory.path}/grid_vault.db');
    try {
      await store.save(
        const CycleData(
          funds: 500000,
          commitments: [Commitment(category: 'Water', amount: 40000)],
        ),
      );
      final exp = await store.recordCommitmentExpense(
        commitmentCategory: 'Water',
        amount: 5000,
        spentOn: DateTime(2026, 12, 7),
      );
      final loaded = await store.load();
      expect(loaded.commitmentExpenses, hasLength(1));
      expect(loaded.commitmentExpenses.single.amount, 5000);
      expect(loaded.expenses, isEmpty);

      await expectLater(
        () => store.recordCommitmentExpense(
          commitmentCategory: 'Water',
          amount: 40000,
          spentOn: DateTime(2026, 12, 7),
        ),
        throwsArgumentError,
      );

      await store.deleteCommitmentExpense(exp.id);
      expect((await store.load()).commitmentExpenses, isEmpty);

      await store.recordCommitmentExpense(
        commitmentCategory: 'Water',
        amount: 5000,
        spentOn: DateTime(2026, 12, 7),
      );
      final rolled = await store.startNewCycle(newFunds: 500000);
      expect(rolled.commitmentExpenses, isEmpty);
    } finally {
      await store.close();
      await directory.delete(recursive: true);
    }
  });
}
