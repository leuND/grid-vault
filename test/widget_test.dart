import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:grid_vault/app_theme.dart';
import 'package:grid_vault/cycle_store.dart';
import 'package:grid_vault/day_planner.dart';
import 'package:grid_vault/vault_page.dart';
import 'package:grid_vault/settings_page.dart';
import 'package:grid_vault/task_store.dart';

void main() {
  testWidgets('formats amounts, totals commitments and saves the cycle', (
    tester,
  ) async {
    final store = _MemoryCycleStore();
    await tester.pumpWidget(
      MaterialApp(
        home: VaultPage(key: UniqueKey(), store: store),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Money left this cycle'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('money-left-this-cycle'))).data,
      '-',
    );
    await _ensureAndTap(tester, find.byKey(const Key('open-cycle-setup')));

    await _ensureAndTap(tester, find.text('Add fixed commitment'));
    await _ensureAndEnterText(
      tester,
      find.byKey(const Key('cycle-funds')),
      '1000000',
    );
    await _ensureAndEnterText(
      tester,
      find.byKey(const Key('commitment-category-0')),
      'Rent',
    );
    await _ensureAndEnterText(
      tester,
      find.byKey(const Key('commitment-amount-0')),
      '250000',
    );

    expect(find.text('1.000.000'), findsWidgets);
    expect(
      tester.widget<Text>(find.byKey(const Key('available-to-plan'))).data,
      '750.000',
    );

    await _ensureAndTap(tester, find.text('Save cycle'));

    expect(find.byKey(const Key('open-cycle-setup')), findsNothing);
    expect(find.text('Saved on this device.'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('commitments-total'))).data,
      '250.000',
    );
    await _ensureVisible(
      tester,
      find.byKey(const Key('money-left-this-cycle')),
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('money-left-this-cycle'))).data,
      '750.000',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildLabBenchTheme(),
        home: _VaultWithSettingsHarness(key: UniqueKey(), store: store),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open-cycle-setup')), findsNothing);
    expect(
      tester.widget<Text>(find.byKey(const Key('commitments-total'))).data,
      '250.000',
    );

    await tester.tap(find.byKey(const Key('app-settings-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-vault-cycle')));
    await tester.pumpAndSettle();
    expect(find.text('Rent'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('commitment-amount-0')))
          .controller!
          .text,
      '250.000',
    );
  });

  testWidgets('rejects commitments above the available cycle funds', (
    tester,
  ) async {
    final store = _MemoryCycleStore();
    await tester.pumpWidget(MaterialApp(home: VaultPage(store: store)));
    await tester.pumpAndSettle();

    await _ensureAndTap(tester, find.byKey(const Key('open-cycle-setup')));

    await _ensureAndTap(tester, find.text('Add fixed commitment'));
    await _ensureAndEnterText(
      tester,
      find.byKey(const Key('cycle-funds')),
      '120',
    );
    await _ensureAndEnterText(
      tester,
      find.byKey(const Key('commitment-category-0')),
      'Rent',
    );
    await _ensureAndEnterText(
      tester,
      find.byKey(const Key('commitment-amount-0')),
      '121',
    );

    expect(find.text('Commitments cannot exceed cycle funds.'), findsOneWidget);
    expect(find.text('Fix the commitment amounts above.'), findsOneWidget);
    await _ensureAndTap(tester, find.text('Save cycle'));
    expect(find.text('Enter a valid amount.'), findsNothing);
    expect(find.text('Cycle settings'), findsOneWidget);
  });

  testWidgets('shows flexible cycle budgets as separate sliders', (
    tester,
  ) async {
    final store = _MemoryCycleStore(
      cycle: const CycleData(
        funds: 1000000,
        commitments: [Commitment(category: 'Gallon water', amount: 100000)],
        budgetCategories: [
          BudgetCategory(id: 1, category: 'Food', amount: 500000),
          BudgetCategory(id: 2, category: 'Gojek', amount: 200000),
        ],
      ),
    );
    await tester.pumpWidget(MaterialApp(home: VaultPage(store: store)));
    await tester.pumpAndSettle();

    await _ensureAndTap(tester, find.text('Adjust budgets'));
    await _ensureVisible(tester, find.text('Food'));
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('Gojek'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(2));
    expect(
      tester.widget<Slider>(find.byKey(const Key('budget-slider-1'))).value,
      500000,
    );
    expect(
      tester.widget<Slider>(find.byKey(const Key('budget-slider-2'))).value,
      200000,
    );
    expect(
      tester.widget<Slider>(find.byKey(const Key('budget-slider-1'))).max,
      900000,
    );
    expect(
      tester.widget<Slider>(find.byKey(const Key('budget-slider-2'))).max,
      900000,
    );
    expect(find.text('Allocated to categories: 700.000'), findsOneWidget);

    tester.widget<Slider>(find.byKey(const Key('budget-slider-1'))).onChanged!(
      900000,
    );
    await tester.pump();
    expect(find.text('Allocated to categories: 900.000'), findsOneWidget);
    expect(find.text('Unallocated: 0'), findsOneWidget);
    expect(
      tester.widget<Slider>(find.byKey(const Key('budget-slider-2'))).max,
      900000,
    );
    expect(
      tester.widget<Slider>(find.byKey(const Key('budget-slider-2'))).value,
      200000,
    );

    await _ensureAndTap(tester, find.byKey(const Key('save-budgets')));
    expect(find.text('Saved on this device.'), findsOneWidget);

    await _ensureAndTap(tester, find.text('Log spending'));
    await _ensureAndEnterText(
      tester,
      find.byKey(const Key('daily-expense-amount')),
      '50000',
    );
    await _ensureAndTap(tester, find.text('Add spending'));

    expect(find.byKey(const Key('daily-expense-1')), findsOneWidget);
    await _ensureAndTap(tester, find.text('Adjust budgets'));
    await _ensureVisible(tester, find.byKey(const Key('budget-remaining-1')));
    expect(
      tester.widget<Text>(find.byKey(const Key('budget-remaining-1'))).data,
      'Budget 700.000 | Spent 50.000 | Remaining 650.000',
    );
  });

  testWidgets(
    'money-left hero subtracts commitments and spending, not budgets',
    (tester) async {
      final store = _MemoryCycleStore(
        cycle: CycleData(
          funds: 1000000,
          commitments: const [
            Commitment(category: 'Gallon water', amount: 100000),
          ],
          budgetCategories: const [
            BudgetCategory(id: 1, category: 'Food', amount: 700000),
            BudgetCategory(id: 2, category: 'Transport', amount: 200000),
          ],
          expenses: [
            DailyExpense(
              id: 1,
              categoryId: 1,
              amount: 50000,
              spentOn: DateTime(2026, 12, 6),
            ),
          ],
        ),
      );
      await tester.pumpWidget(MaterialApp(home: VaultPage(store: store)));
      await tester.pumpAndSettle();

      expect(find.text('Money left this cycle'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('money-left-this-cycle')))
            .data,
        '850.000',
      );

      await tester.scrollUntilVisible(
        find.byKey(const Key('daily-expense-amount')),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.byKey(const Key('daily-expense-amount')),
        '25000',
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Add spending'),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add spending'));
      await tester.pumpAndSettle();

      await tester.dragUntilVisible(
        find.byKey(const Key('money-left-this-cycle')),
        find.byType(Scrollable).first,
        const Offset(0, 500),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('money-left-this-cycle')))
            .data,
        '825.000',
      );
    },
  );

  testWidgets('visible mode buttons switch spending and budget controls', (
    tester,
  ) async {
    final store = _MemoryCycleStore(
      cycle: const CycleData(
        funds: 1000000,
        budgetCategories: [
          BudgetCategory(id: 1, category: 'Food', amount: 500000),
        ],
      ),
    );
    await tester.pumpWidget(MaterialApp(home: VaultPage(store: store)));
    await tester.pumpAndSettle();

    await _ensureVisible(tester, find.byKey(const Key('vault-mode-selector')));
    expect(find.byKey(const Key('daily-expense-amount')), findsOneWidget);
    expect(find.byKey(const Key('budget-slider-1')), findsNothing);

    await _ensureAndTap(tester, find.text('Adjust budgets'));
    await _ensureVisible(tester, find.byKey(const Key('budget-slider-1')));
    expect(find.byKey(const Key('budget-slider-1')), findsOneWidget);
    expect(find.byKey(const Key('daily-expense-amount')), findsNothing);

    await _ensureAndTap(tester, find.text('Log spending'));
    await _ensureVisible(tester, find.byKey(const Key('daily-expense-amount')));
    expect(find.byKey(const Key('daily-expense-amount')), findsOneWidget);
    expect(find.byKey(const Key('budget-slider-1')), findsNothing);
  });

  testWidgets(
    'settings edits default funds, cycle funds, and commitments while keeping budgets',
    (tester) async {
      final store = _MemoryCycleStore(
        cycle: const CycleData(
          funds: 1000000,
          budgetCategories: [
            BudgetCategory(id: 1, category: 'Food', amount: 400000),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLabBenchTheme(),
          home: _VaultWithSettingsHarness(store: store),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('app-settings-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-vault-cycle')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('default-cycle-funds')),
        '1500000',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use default for new cycle'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('cycle-funds')))
            .controller!
            .text,
        '1.500.000',
      );

      await tester.tap(find.text('Add fixed commitment'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('commitment-category-0')),
        'Internet',
      );
      await tester.enterText(
        find.byKey(const Key('commitment-amount-0')),
        '300000',
      );
      await tester.pump();

      await _ensureAndTap(tester, find.text('Save cycle'));
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(find.byKey(const Key('money-left-this-cycle')))
            .data,
        '1.200.000',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('commitments-total'))).data,
        '300.000',
      );
      await _ensureVisible(tester, find.text('Food (400.000 left)'));
      expect(find.text('Food (400.000 left)'), findsOneWidget);
      final persisted = await store.load();
      expect(persisted.defaultFunds, 1500000);
    },
  );

  testWidgets('deletes a logged expense and restores money left this cycle', (
    tester,
  ) async {
    final store = _MemoryCycleStore(
      cycle: CycleData(
        funds: 1000000,
        budgetCategories: const [
          BudgetCategory(id: 1, category: 'Food', amount: 500000),
        ],
        expenses: [
          DailyExpense(
            id: 1,
            categoryId: 1,
            amount: 150000,
            spentOn: DateTime(2026, 12, 6),
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: VaultPage(store: store, clock: () => DateTime(2026, 12, 6)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('money-left-this-cycle'))).data,
      '850.000',
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('delete-expense-1')),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-expense-1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('daily-expense-1')), findsNothing);
    await tester.dragUntilVisible(
      find.byKey(const Key('money-left-this-cycle')),
      find.byType(Scrollable).first,
      const Offset(0, 500),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('money-left-this-cycle'))).data,
      '1.000.000',
    );
  });

  testWidgets(
    'Today spending shows only today while All cycle sheet shows full cycle',
    (tester) async {
      final store = _MemoryCycleStore(
        cycle: CycleData(
          funds: 1000000,
          budgetCategories: const [
            BudgetCategory(id: 1, category: 'Food', amount: 500000),
          ],
          expenses: [
            DailyExpense(
              id: 1,
              categoryId: 1,
              amount: 50000,
              spentOn: DateTime(2026, 12, 8),
            ),
            DailyExpense(
              id: 2,
              categoryId: 1,
              amount: 75000,
              spentOn: DateTime(2026, 12, 6),
            ),
          ],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: VaultPage(store: store, clock: () => DateTime(2026, 12, 8)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('daily-expense-1')), findsOneWidget);
      expect(find.byKey(const Key('daily-expense-2')), findsNothing);

      await _ensureAndTap(
        tester,
        find.byKey(const Key('vault-all-cycle-spending')),
      );
      expect(find.text("This cycle's spending"), findsOneWidget);
      expect(find.byKey(const Key('daily-expense-2')), findsOneWidget);
    },
  );

  testWidgets(
    'changing category in Log spending works after moving a budget slider without saving',
    (tester) async {
      final store = _MemoryCycleStore(
        cycle: const CycleData(
          funds: 1000000,
          budgetCategories: [
            BudgetCategory(id: 1, category: 'Food', amount: 500000),
            BudgetCategory(id: 2, category: 'Gojek', amount: 200000),
          ],
        ),
      );
      await tester.pumpWidget(MaterialApp(home: VaultPage(store: store)));
      await tester.pumpAndSettle();

      await _ensureAndTap(tester, find.text('Adjust budgets'));
      await _ensureVisible(tester, find.byKey(const Key('budget-slider-1')));

      tester
          .widget<Slider>(find.byKey(const Key('budget-slider-1')))
          .onChanged!(600000);
      await tester.pump();

      await _ensureAndTap(tester, find.text('Log spending'));

      await _ensureAndTap(tester, find.byType(DropdownButtonFormField<int>));
      await tester.tap(find.text('Gojek (200.000 left)').last);
      await tester.pumpAndSettle();

      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('daily-expense-amount')),
        '50000',
      );
      await _ensureAndTap(tester, find.text('Add spending'));

      expect(find.byKey(const Key('daily-expense-1')), findsOneWidget);
    },
  );

  testWidgets(
    'typing exact amount in budget-amount-0 updates budget and slider precisely',
    (tester) async {
      final store = _MemoryCycleStore(
        cycle: const CycleData(
          funds: 1000000,
          budgetCategories: [
            BudgetCategory(id: 1, category: 'Food', amount: 500000),
            BudgetCategory(id: 2, category: 'Gojek', amount: 200000),
          ],
        ),
      );
      await tester.pumpWidget(MaterialApp(home: VaultPage(store: store)));
      await tester.pumpAndSettle();

      await _ensureAndTap(tester, find.text('Adjust budgets'));

      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('budget-amount-0')),
        '625500',
      );

      await _ensureVisible(tester, find.byKey(const Key('budget-slider-2')));
      expect(
        tester.widget<Text>(find.byKey(const Key('budget-remaining-1'))).data,
        'Budget 625.500 | Spent 0 | Remaining 625.500',
      );
      expect(
        tester.widget<Slider>(find.byKey(const Key('budget-slider-1'))).value,
        625500,
      );
      expect(
        tester.widget<Slider>(find.byKey(const Key('budget-slider-2'))).max,
        1000000,
      );
      expect(
        tester.widget<Slider>(find.byKey(const Key('budget-slider-2'))).value,
        200000,
      );
    },
  );

  testWidgets(
    'switches a category to Normal and logs spending up to remaining cycle money',
    (tester) async {
      final store = _MemoryCycleStore(
        cycle: const CycleData(
          funds: 1000000,
          commitments: [Commitment(category: 'Rent', amount: 200000)],
          budgetCategories: [
            BudgetCategory(id: 1, category: 'Food', amount: 300000),
            BudgetCategory(id: 2, category: 'Gojek', amount: 100000),
          ],
        ),
      );
      await tester.pumpWidget(MaterialApp(home: VaultPage(store: store)));
      await tester.pumpAndSettle();

      await _ensureAndTap(tester, find.text('Adjust budgets'));

      await _ensureAndTap(
        tester,
        find.descendant(
          of: find.byKey(const Key('budget-kind-1')),
          matching: find.text('Normal'),
        ),
      );

      expect(find.byKey(const Key('budget-slider-2')), findsNothing);
      expect(find.byKey(const Key('budget-amount-1')), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('budget-remaining-2'))).data,
        'Spent 0 | No category cap',
      );

      await _ensureAndTap(tester, find.byKey(const Key('save-budgets')));

      await _ensureAndTap(tester, find.text('Log spending'));

      await _ensureAndTap(tester, find.byType(DropdownButtonFormField<int>));
      await tester.tap(find.text('Gojek (Normal)').last);
      await tester.pumpAndSettle();

      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('daily-expense-amount')),
        '600000',
      );
      await _ensureAndTap(tester, find.text('Add spending'));

      expect(find.byKey(const Key('daily-expense-1')), findsOneWidget);
      await tester.dragUntilVisible(
        find.byKey(const Key('money-left-this-cycle')),
        find.byType(Scrollable).first,
        const Offset(0, 500),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('money-left-this-cycle')))
            .data,
        '200.000',
      );
    },
  );

  testWidgets(
    'SettingsPage shows Vault and Grid sections and invokes save callbacks',
    (tester) async {
      final store = _MemoryCycleStore();
      final taskStore = _MemoryTaskStore();
      var savedCount = 0;
      var gridSavedCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildLabBenchTheme(),
          home: SettingsPage(
            cycleStore: store,
            taskStore: taskStore,
            onVaultSaved: () => savedCount++,
            onGridSaved: () => gridSavedCount++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Vault'), findsOneWidget);
      expect(find.text('Grid'), findsOneWidget);
      expect(find.text('Cycle & fixed commitments'), findsOneWidget);
      expect(
        tester
            .widget<ListTile>(find.byKey(const Key('settings-vault-dates')))
            .enabled,
        isTrue,
      );
      expect(
        tester
            .widget<ListTile>(find.byKey(const Key('settings-grid-planner')))
            .enabled,
        isTrue,
      );
      expect(
        tester
            .widget<ListTile>(
              find.byKey(const Key('settings-grid-calendar-sync')),
            )
            .enabled,
        isTrue,
      );

      final durationPresetTile = find.ancestor(
        of: find.text('Duration presets'),
        matching: find.byType(ListTile),
      );
      expect(durationPresetTile, findsOneWidget);
      expect(tester.widget<ListTile>(durationPresetTile).enabled, isFalse);

      await tester.tap(find.byKey(const Key('settings-vault-cycle')));
      await tester.pumpAndSettle();

      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('cycle-funds')),
        '500000',
      );
      await _ensureAndTap(tester, find.text('Save cycle'));

      expect(savedCount, 1);

      await tester.tap(find.byKey(const Key('settings-vault-dates')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('h1-rule-switch')));
      await tester.pumpAndSettle();
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('cycle2-payout-day')),
        '15',
      );
      await _ensureAndTap(tester, find.byKey(const Key('save-cycle-rules')));

      expect(savedCount, 2);
      final persisted = await store.load();
      expect(persisted.h1RuleEnabled, isFalse);
      expect(persisted.cycle2PayoutDay, 15);

      await tester.tap(find.byKey(const Key('settings-grid-planner')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('planner-day-start')), findsOneWidget);
      expect(find.text('08:00'), findsOneWidget);
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('planner-break-minutes')),
        '20',
      );
      await _ensureAndTap(
        tester,
        find.byKey(const Key('planner-past-midnight')),
      );
      await _ensureAndTap(
        tester,
        find.byKey(const Key('save-planner-settings')),
      );

      expect(gridSavedCount, 1);
      final persistedPlanner = await taskStore.loadPlannerSettings();
      expect(persistedPlanner.dayStartMinutes, 480);
      expect(persistedPlanner.breakMinutes, 20);
      expect(persistedPlanner.allowPastMidnight, isFalse);
    },
  );

  testWidgets('Vault hero shows daily allowance and H-1 status', (
    tester,
  ) async {
    final store = _MemoryCycleStore(
      cycle: const CycleData(
        funds: 1650000,
        commitments: [Commitment(category: 'Rent', amount: 327995)],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VaultPage(store: store, clock: () => DateTime(2026, 12, 6)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('vault-daily-allowance'))).data,
      '165.250 / day',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('vault-cycle-status'))).data,
      'Cycle 1 · 8 days to Dec 14',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VaultPage(store: store, clock: () => DateTime(2026, 12, 14)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('vault-cycle-status'))).data,
      'Cycle 2 (H-1) · 1 dinner today · 17 days to Dec 31',
    );
  });

  test('buildLabBenchTheme uses Stoic Lab Bench light and dark palettes', () {
    final light = buildLabBenchTheme();
    final dark = buildStoicDarkTheme();

    expect(light.colorScheme.brightness, Brightness.light);
    expect(light.colorScheme.primary, LabBenchColors.fieldOlive);
    expect(light.colorScheme.surface, LabBenchColors.labPaper);
    expect(light.scaffoldBackgroundColor, LabBenchColors.labPaper);
    expect(light.appBarTheme.backgroundColor, LabBenchColors.labPaper);
    expect(light.cardTheme.color, LabBenchColors.cardSurface);
    expect(
      light.navigationBarTheme.backgroundColor,
      LabBenchColors.labPaper,
    );

    expect(dark.colorScheme.brightness, Brightness.dark);
    expect(dark.colorScheme.primary, LabBenchColors.mossLight);
    expect(dark.scaffoldBackgroundColor, LabBenchColors.benchBlack);
    expect(dark.cardTheme.color, LabBenchColors.benchCard);
  });

  testWidgets(
    'starts a new cycle with leftover rollover without extra pockets card',
    (tester) async {
      final store = _MemoryCycleStore(
        cycle: CycleData(
          funds: 1000000,
          defaultFunds: 1650000,
          commitments: const [Commitment(category: 'Laundry', amount: 40000)],
          budgetCategories: const [
            BudgetCategory(id: 1, category: 'Food', amount: 500000),
          ],
          expenses: [
            DailyExpense(
              id: 1,
              categoryId: 1,
              amount: 100000,
              spentOn: DateTime(2026, 12, 6),
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VaultPage(store: store, clock: () => DateTime(2026, 12, 6)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('vault-pocket-guide')), findsNothing);

      await _ensureAndTap(
        tester,
        find.byKey(const Key('vault-new-cycle-button')),
      );
      expect(find.byKey(const Key('confirm-new-cycle')), findsOneWidget);

      await tester.tap(find.byKey(const Key('new-cycle-carry-over')));
      await tester.pumpAndSettle();
      expect(find.text('2.510.000'), findsOneWidget); // 1.650.000 + 860.000

      await tester.tap(find.byKey(const Key('confirm-new-cycle')));
      await tester.pumpAndSettle();

      // Commitments remain (40.000), expenses cleared => 2.510.000 - 40.000 = 2.470.000.
      expect(
        tester
            .widget<Text>(find.byKey(const Key('money-left-this-cycle')))
            .data,
        '2.470.000',
      );
      expect((await store.load()).expenses, isEmpty);
    },
  );

  testWidgets(
    'CycleSettingsPage separates Cycle 1 Jago pockets and per-cycle commitments',
    (tester) async {
      final store = _MemoryCycleStore(
        cycle: const CycleData(funds: 1650000, defaultFunds: 1650000),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CycleSettingsPage(
            store: store,
            initialFunds: 1650000,
            initialDefaultFunds: 1650000,
            activeCycleNumber: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Fixed commitment 0: Claude pinned to Cycle 1.
      await _ensureAndTap(tester, find.text('Add fixed commitment'));
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('commitment-category-0')),
        'Claude',
      );
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('commitment-amount-0')),
        '117000',
      );
      await _ensureAndTap(
        tester,
        find.byKey(const Key('commitment-cycle-0-cycle1')),
      );

      // Fixed commitment 1: Laundry moved to Cycle 2.
      await _ensureAndTap(tester, find.text('Add fixed commitment'));
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('commitment-category-1')),
        'Laundry',
      );
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('commitment-amount-1')),
        '40000',
      );
      await _ensureAndTap(
        tester,
        find.byKey(const Key('commitment-cycle-1-cycle2')),
      );

      // Separate Jago pockets (Cycle 1) section: Monthly saving + Emergency fund.
      expect(find.text('Jago pockets (Cycle 1)'), findsOneWidget);
      await _ensureAndTap(tester, find.byKey(const Key('add-jago-pocket')));
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('jago-pocket-category-0')),
        'Monthly saving',
      );
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('jago-pocket-amount-0')),
        '50000',
      );

      await _ensureAndTap(tester, find.byKey(const Key('add-jago-pocket')));
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('jago-pocket-category-1')),
        'Emergency fund',
      );
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('jago-pocket-amount-1')),
        '100000',
      );

      // Cycle 1 reserves Claude (117k) + Jago (150k) = 267k -> 1.383.000 available.
      await _ensureVisible(tester, find.byKey(const Key('available-to-plan')));
      expect(
        tester.widget<Text>(find.byKey(const Key('available-to-plan'))).data,
        '1.383.000',
      );

      await _ensureAndTap(tester, find.text('Save cycle'));

      // Verify VaultPage in Cycle 1 (Dec 6): reserves 267.000 (Includes 150.000 Jago).
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
            body: VaultPage(store: store, clock: () => DateTime(2026, 12, 6)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('commitments-total'))).data,
        '267.000',
      );
      expect(find.text('Includes 150.000 Jago'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('money-left-this-cycle')))
            .data,
        '1.383.000',
      );

      // Verify VaultPage in Cycle 2 (Dec 20): reserves only Laundry (40.000), skips Cycle 1 Claude & Jago pockets.
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
            body: VaultPage(
              key: UniqueKey(),
              store: store,
              clock: () => DateTime(2026, 12, 20),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('commitments-total'))).data,
        '40.000',
      );
      expect(find.text('Includes 150.000 Jago'), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('money-left-this-cycle')))
            .data,
        '1.610.000',
      );
    },
  );

  testWidgets(
    'VaultPage unsaved blank budget draft does not break Set up this cycle',
    (tester) async {
      final store = _MemoryCycleStore();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: VaultPage(store: store)),
        ),
      );
      await tester.pumpAndSettle();

      await _ensureAndTap(tester, find.text('Adjust budgets'));
      await _ensureAndTap(tester, find.text('Add budget category'));
      expect(find.byKey(const Key('budget-category-0')), findsOneWidget);

      await _ensureAndTap(tester, find.byKey(const Key('open-cycle-setup')));
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('cycle-funds')),
        '1000000',
      );
      await _ensureAndTap(tester, find.text('Save cycle'));

      final persisted = await store.load();
      expect(persisted.funds, 1000000);
      expect(persisted.budgetCategories, isEmpty);
      expect(find.text('Saved on this device.'), findsOneWidget);
    },
  );

  testWidgets(
    'CycleDatesSettingsPage saves cleanly in Cycle 2 despite Cycle 1 Jago pockets',
    (tester) async {
      const initialCycle = CycleData(
        funds: 200000,
        defaultFunds: 1650000,
        cycle2PayoutDay: 14,
        h1RuleEnabled: true,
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
      );
      final store = _MemoryCycleStore(cycle: initialCycle);

      await tester.pumpWidget(
        MaterialApp(
          home: CycleDatesSettingsPage(
            store: store,
            initialCycle: initialCycle,
            clock: () => DateTime(2026, 12, 20),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('h1-rule-switch')));
      await tester.pumpAndSettle();
      await _ensureAndEnterText(
        tester,
        find.byKey(const Key('cycle2-payout-day')),
        '16',
      );
      await _ensureAndTap(tester, find.byKey(const Key('save-cycle-rules')));

      final persisted = await store.load();
      expect(persisted.cycle2PayoutDay, 16);
      expect(persisted.h1RuleEnabled, isFalse);
      expect(persisted.funds, 200000);
      expect(persisted.commitments, hasLength(3));
    },
  );
}

class _VaultWithSettingsHarness extends StatefulWidget {
  const _VaultWithSettingsHarness({super.key, required this.store});

  final CycleStore store;

  @override
  State<_VaultWithSettingsHarness> createState() =>
      _VaultWithSettingsHarnessState();
}

class _VaultWithSettingsHarnessState extends State<_VaultWithSettingsHarness> {
  int _reloadToken = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            key: const Key('app-settings-button'),
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () {
              Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => SettingsPage(
                    cycleStore: widget.store,
                    onVaultSaved: () {
                      if (mounted) {
                        setState(() => _reloadToken++);
                      }
                    },
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: VaultPage(store: widget.store, reloadToken: _reloadToken),
    );
  }
}

class _MemoryCycleStore extends CycleStore {
  _MemoryCycleStore({this._cycle});

  CycleData? _cycle;

  @override
  Future<CycleData> load() async => _cycle ?? const CycleData();

  @override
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
    final reserved = reservedTotalForCycle(
      cycle.commitments,
      cycleNumber: activeCycleNumber,
    );
    if (reserved > funds) {
      throw ArgumentError('Commitments cannot exceed cycle funds.');
    }
    final adjustableTotal = cycle.budgetCategories
        .where((entry) => entry.kind == BudgetCategoryKind.adjustable)
        .fold<int>(0, (sum, entry) => sum + entry.amount);
    if (adjustableTotal > funds - reserved) {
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
    final existingExpenses = _cycle?.expenses ?? const <DailyExpense>[];
    final totalSpent = existingExpenses.fold<int>(
      0,
      (sum, entry) => sum + entry.amount,
    );
    if (totalSpent > funds - reserved) {
      throw ArgumentError(
        'Available funds after commitments cannot be lower than recorded spending.',
      );
    }

    var nextId = 1;
    for (final category in cycle.budgetCategories) {
      if (category.id != null && category.id! >= nextId) {
        nextId = category.id! + 1;
      }
    }
    final normalizedCategories = cycle.budgetCategories.map((category) {
      final id = category.id ?? nextId++;
      if (category.kind == BudgetCategoryKind.adjustable) {
        final spent = existingExpenses
            .where((expense) => expense.categoryId == id)
            .fold<int>(0, (sum, expense) => sum + expense.amount);
        if (category.amount < spent) {
          throw ArgumentError(
            'A category budget cannot be lower than its recorded spending.',
          );
        }
      }
      return BudgetCategory(
        id: id,
        category: category.category,
        amount: category.kind == BudgetCategoryKind.normal
            ? 0
            : category.amount,
        kind: category.kind,
      );
    }).toList();

    final saved = CycleData(
      funds: funds,
      defaultFunds: cycle.defaultFunds,
      cycle2PayoutDay: cycle.cycle2PayoutDay,
      h1RuleEnabled: cycle.h1RuleEnabled,
      commitments: cycle.commitments,
      budgetCategories: normalizedCategories,
      expenses: existingExpenses,
    );
    _cycle = saved;
    return saved;
  }

  @override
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
    final current = _cycle;
    if (current == null || current.funds == null) {
      throw StateError('Cycle has not been set up.');
    }
    final saved = CycleData(
      funds: current.funds,
      defaultFunds: current.defaultFunds,
      cycle2PayoutDay: cycle2PayoutDay,
      h1RuleEnabled: h1RuleEnabled,
      commitments: current.commitments,
      budgetCategories: current.budgetCategories,
      expenses: current.expenses,
    );
    _cycle = saved;
    return saved;
  }

  @override
  Future<DailyExpense> recordExpense({
    required int categoryId,
    required int amount,
    required DateTime spentOn,
    int activeCycleNumber = 1,
  }) async {
    final current = _cycle;
    if (current == null || current.funds == null) {
      throw StateError('Cycle has not been set up.');
    }
    final reserved = reservedTotalForCycle(
      current.commitments,
      cycleNumber: activeCycleNumber,
    );
    final totalSpent = current.expenses.fold<int>(
      0,
      (sum, entry) => sum + entry.amount,
    );
    if (amount > (current.funds! - reserved) - totalSpent) {
      throw ArgumentError(
        'Expense exceeds the available cycle funds remaining.',
      );
    }
    final category = current.budgetCategories
        .where((entry) => entry.id == categoryId)
        .firstOrNull;
    if (category == null) {
      throw StateError('Budget category no longer exists.');
    }
    if (category.kind == BudgetCategoryKind.adjustable) {
      final spent = current.expenses
          .where((entry) => entry.categoryId == categoryId)
          .fold<int>(0, (sum, entry) => sum + entry.amount);
      if (amount > category.amount - spent) {
        throw ArgumentError('Expense exceeds the category budget remaining.');
      }
    }
    final nextExpenseId =
        current.expenses.fold<int>(
          0,
          (maxId, e) => e.id > maxId ? e.id : maxId,
        ) +
        1;
    final expense = DailyExpense(
      id: nextExpenseId,
      categoryId: categoryId,
      amount: amount,
      spentOn: spentOn,
    );
    _cycle = CycleData(
      funds: current.funds,
      defaultFunds: current.defaultFunds,
      cycle2PayoutDay: current.cycle2PayoutDay,
      h1RuleEnabled: current.h1RuleEnabled,
      commitments: current.commitments,
      budgetCategories: current.budgetCategories,
      expenses: [expense, ...current.expenses],
    );
    return expense;
  }

  @override
  Future<void> deleteExpense(int expenseId) async {
    final current = _cycle;
    if (current == null ||
        !current.expenses.any((entry) => entry.id == expenseId)) {
      throw StateError('Expense no longer exists.');
    }
    _cycle = CycleData(
      funds: current.funds,
      defaultFunds: current.defaultFunds,
      cycle2PayoutDay: current.cycle2PayoutDay,
      h1RuleEnabled: current.h1RuleEnabled,
      commitments: current.commitments,
      budgetCategories: current.budgetCategories,
      expenses: current.expenses
          .where((entry) => entry.id != expenseId)
          .toList(),
    );
  }

  @override
  Future<CycleData> startNewCycle({
    required int newFunds,
    int activeCycleNumber = 1,
  }) async {
    final current = _cycle;
    if (current == null || current.funds == null) {
      throw StateError('Cycle has not been set up.');
    }
    final reserved = reservedTotalForCycle(
      current.commitments,
      cycleNumber: activeCycleNumber,
    );
    if (reserved > newFunds) {
      throw ArgumentError(
        'New cycle funds must cover existing fixed commitments.',
      );
    }
    final adjustableTotal = current.budgetCategories
        .where((c) => c.kind == BudgetCategoryKind.adjustable)
        .fold<int>(0, (sum, c) => sum + c.amount);
    final categories = adjustableTotal > newFunds - reserved
        ? current.budgetCategories
              .map(
                (c) => BudgetCategory(
                  id: c.id,
                  category: c.category,
                  amount: 0,
                  kind: c.kind,
                ),
              )
              .toList()
        : current.budgetCategories;
    _cycle = CycleData(
      funds: newFunds,
      defaultFunds: current.defaultFunds,
      cycle2PayoutDay: current.cycle2PayoutDay,
      h1RuleEnabled: current.h1RuleEnabled,
      commitments: current.commitments,
      budgetCategories: categories,
      expenses: const [],
    );
    return _cycle!;
  }
}

class _MemoryTaskStore extends TaskStore {
  PlannerSettings _plannerSettings = const PlannerSettings();

  @override
  Future<List<GridTask>> loadAll() async => const [];

  @override
  Future<PlannerSettings> loadPlannerSettings() async => _plannerSettings;

  @override
  Future<void> savePlannerSettings(PlannerSettings settings) async {
    _plannerSettings = settings;
  }

  @override
  Future<void> close() async {}
}

Future<void> _ensureVisible(WidgetTester tester, Finder finder) async {
  final scrollable = find.byType(Scrollable).first;
  if (finder.evaluate().isEmpty) {
    try {
      await tester.scrollUntilVisible(finder, 300, scrollable: scrollable);
    } on StateError {
      await tester.scrollUntilVisible(finder, -300, scrollable: scrollable);
    }
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _ensureAndTap(WidgetTester tester, Finder finder) async {
  await _ensureVisible(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _ensureAndEnterText(
  WidgetTester tester,
  Finder finder,
  String text,
) async {
  await _ensureVisible(tester, finder);
  await tester.enterText(finder, text);
  await tester.pump();
}
