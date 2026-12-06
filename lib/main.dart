import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'cycle_store.dart';
import 'grid_dashboard.dart';
import 'money.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Grid & Vault',
      theme: ThemeData(colorScheme: .fromSeed(seedColor: Colors.deepPurple)),
      home: const MyHomePage(title: 'Grid & Vault'),
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});

  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: Text(widget.title),
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: const [VaultPage(), GridDashboard()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet),
            label: 'Vault',
          ),
          NavigationDestination(icon: Icon(Icons.grid_view), label: 'Grid'),
        ],
      ),
    );
  }
}

class VaultPage extends StatefulWidget {
  const VaultPage({super.key, this.store});

  final CycleStore? store;

  @override
  State<VaultPage> createState() => _VaultPageState();
}

enum _VaultMode { logSpending, adjustBudgets }

class _VaultPageState extends State<VaultPage> {
  final _expenseAmountController = TextEditingController();
  late final CycleStore _store;
  int? _cycleFunds;
  int? _defaultFunds;
  List<Commitment> _commitments = [];
  late List<_BudgetInput> _budgetCategories;
  List<DailyExpense> _expenses = [];
  int? _selectedBudgetCategoryId;
  _VaultMode _mode = _VaultMode.logSpending;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _submitted = false;
  bool _cycleSavedFeedback = false;
  bool _budgetsSavedFeedback = false;
  String? _loadError;
  String? _saveError;
  String? _expenseError;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? CycleStore();
    _budgetCategories = [];
    unawaited(_loadCycle());
  }

  void _applyCycleData(CycleData cycle) {
    for (final entry in _budgetCategories) {
      entry.dispose();
    }
    _cycleFunds = cycle.funds;
    _defaultFunds = cycle.defaultFunds;
    _commitments = cycle.commitments;
    _budgetCategories = cycle.budgetCategories
        .map(
          (entry) => _BudgetInput(
            id: entry.id,
            category: entry.category,
            amount: entry.amount,
            kind: entry.kind,
          ),
        )
        .toList();
    _expenses = cycle.expenses;
    _selectedBudgetCategoryId = _validSelectedCategoryId();
  }

  int? _validSelectedCategoryId() {
    final saved = _budgetCategories.where((entry) => entry.id != null);
    if (saved.any((entry) => entry.id == _selectedBudgetCategoryId)) {
      return _selectedBudgetCategoryId;
    }
    return saved.firstOrNull?.id;
  }

  Future<void> _loadCycle() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final cycle = await _store.load();
      if (!mounted) return;
      setState(() {
        _applyCycleData(cycle);
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      debugPrint('Failed to load saved cycle: $error');
      setState(() {
        _isLoading = false;
        _loadError = 'Could not load your saved cycle. Retry before saving.';
      });
    }
  }

  Future<void> _openCycleSettings() async {
    final currentBudgets = _budgetCategories
        .map(
          (entry) => BudgetCategory(
            id: entry.id,
            category: entry.categoryController.text.trim(),
            amount: entry.kind == BudgetCategoryKind.normal ? 0 : entry.amount,
            kind: entry.kind,
          ),
        )
        .toList();
    final saved = await Navigator.of(context).push<CycleData>(
      MaterialPageRoute(
        builder: (_) => CycleSettingsPage(
          store: _store,
          initialFunds: _cycleFunds,
          initialDefaultFunds: _defaultFunds,
          initialCommitments: _commitments,
          budgetCategories: currentBudgets,
          totalSpent: sumRupiah(_expenses.map((entry) => entry.amount)) ?? 0,
        ),
      ),
    );
    if (!mounted || saved == null) return;
    setState(() {
      _applyCycleData(saved);
      _cycleSavedFeedback = true;
      _budgetsSavedFeedback = false;
      _saveError = null;
    });
  }

  void _onBudgetChanged() {
    setState(() {
      _budgetsSavedFeedback = false;
      _cycleSavedFeedback = false;
      _saveError = null;
    });
  }

  void _addBudgetCategory() {
    setState(() {
      _budgetCategories.add(_BudgetInput(category: '', amount: 0));
      _budgetsSavedFeedback = false;
      _cycleSavedFeedback = false;
      _saveError = null;
    });
  }

  void _removeBudgetCategory(_BudgetInput entry) {
    if (_spentFor(entry.id) > 0) return;
    setState(() {
      _budgetCategories.remove(entry);
      _selectedBudgetCategoryId = _validSelectedCategoryId();
      _budgetsSavedFeedback = false;
      _cycleSavedFeedback = false;
      _saveError = null;
    });
    entry.dispose();
  }

  int _spentFor(int? categoryId) {
    if (categoryId == null) return 0;
    return sumRupiah(
          _expenses
              .where((expense) => expense.categoryId == categoryId)
              .map((expense) => expense.amount),
        ) ??
        0;
  }

  int? get _reservedTotal =>
      sumRupiah(_commitments.map((entry) => entry.amount));

  int? get _availableToPlan =>
      availableRupiah(_cycleFunds, _commitments.map((entry) => entry.amount));

  int? get _moneyLeftThisCycle {
    final available = _availableToPlan;
    final spending = sumRupiah(_expenses.map((entry) => entry.amount));
    if (available == null || spending == null || spending > available) {
      return null;
    }
    return available - spending;
  }

  int? get _budgetTotal => sumRupiah(
    _budgetCategories
        .where((entry) => entry.kind == BudgetCategoryKind.adjustable)
        .map((entry) => entry.amount),
  );

  bool get _hasValidBudgetCategories {
    final names = <String>{};
    return _budgetCategories.every((entry) {
      final name = entry.categoryController.text.trim().toLowerCase();
      if (name.isEmpty || !names.add(name)) return false;
      if (entry.kind == BudgetCategoryKind.adjustable) {
        final parsed = parseRupiah(entry.amountController.text);
        return parsed != null && entry.amount >= _spentFor(entry.id);
      }
      return true;
    });
  }

  Future<void> _saveBudgets() async {
    setState(() {
      _submitted = true;
      _budgetsSavedFeedback = false;
      _cycleSavedFeedback = false;
      _saveError = null;
    });
    if (_isLoading || _loadError != null) return;
    if (_cycleFunds == null) {
      setState(() => _saveError = 'Set up your cycle in Settings first.');
      return;
    }
    final available = _availableToPlan;
    final budgets = _budgetTotal;
    if (available == null ||
        budgets == null ||
        budgets > available ||
        !_hasValidBudgetCategories) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      final saved = await _store.save(
        CycleData(
          funds: _cycleFunds,
          defaultFunds: _defaultFunds,
          commitments: _commitments,
          budgetCategories: _budgetCategories
              .map(
                (entry) => BudgetCategory(
                  id: entry.id,
                  category: entry.categoryController.text.trim(),
                  amount: entry.kind == BudgetCategoryKind.normal
                      ? 0
                      : entry.amount,
                  kind: entry.kind,
                ),
              )
              .toList(),
        ),
      );
      if (!mounted) return;
      setState(() {
        for (var index = 0; index < _budgetCategories.length; index++) {
          final updated = saved.budgetCategories[index];
          final input = _budgetCategories[index];
          input.id = updated.id;
          input.amount = updated.amount;
          input.kind = updated.kind;
          input.amountController.text = formatRupiah(updated.amount);
        }
        _expenses = saved.expenses;
        _selectedBudgetCategoryId = _validSelectedCategoryId();
        _budgetsSavedFeedback = true;
      });
    } catch (error) {
      debugPrint('Failed to save budgets: $error');
      if (mounted) {
        setState(
          () => _saveError = 'Could not save your budgets. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _recordExpense() async {
    final amount = parseRupiah(_expenseAmountController.text);
    final categoryId = _validSelectedCategoryId();
    final category = _budgetCategories
        .where((entry) => entry.id == categoryId)
        .firstOrNull;
    if (category == null ||
        category.id == null ||
        amount == null ||
        amount <= 0) {
      setState(
        () => _expenseError = 'Enter a positive amount and select a category.',
      );
      return;
    }
    if (category.kind == BudgetCategoryKind.adjustable) {
      if (amount > category.amount - _spentFor(category.id)) {
        setState(
          () =>
              _expenseError = 'Expense exceeds this category budget remaining.',
        );
        return;
      }
    } else {
      final left = _moneyLeftThisCycle;
      if (left == null || amount > left) {
        setState(
          () => _expenseError = 'Expense exceeds remaining cycle money.',
        );
        return;
      }
    }

    try {
      final expense = await _store.recordExpense(
        categoryId: category.id!,
        amount: amount,
        spentOn: DateTime.now(),
      );
      if (!mounted) return;
      setState(() {
        _expenses = [expense, ..._expenses];
        _expenseAmountController.clear();
        _expenseError = null;
      });
    } catch (error) {
      debugPrint('Failed to record daily spending: $error');
      if (mounted) {
        setState(
          () => _expenseError = 'Could not record this spending. Please retry.',
        );
      }
    }
  }

  Future<void> _deleteExpense(DailyExpense expense) async {
    try {
      await _store.deleteExpense(expense.id);
      if (!mounted) return;
      setState(() {
        _expenses = _expenses.where((entry) => entry.id != expense.id).toList();
        _expenseError = null;
      });
    } catch (error) {
      debugPrint('Failed to delete spending: $error');
      if (mounted) {
        setState(
          () => _expenseError = 'Could not remove this spending. Please retry.',
        );
      }
    }
  }

  @override
  void dispose() {
    _expenseAmountController.dispose();
    for (final entry in _budgetCategories) {
      entry.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reservedTotal = _reservedTotal;
    final availableToPlan = _availableToPlan;
    final budgetTotal = _budgetTotal;
    final moneyLeftThisCycle = _moneyLeftThisCycle;
    final budgetsExceedAvailable =
        availableToPlan != null &&
        budgetTotal != null &&
        budgetTotal > availableToPlan;
    final recentSpending = sumRupiah(_expenses.map((entry) => entry.amount));
    final savedCategories = _budgetCategories
        .where((entry) => entry.id != null)
        .toList();
    final selectedCategoryId = _validSelectedCategoryId();
    final selectedCategory = savedCategories
        .where((entry) => entry.id == selectedCategoryId)
        .firstOrNull;
    final expenseAmount = parseRupiah(_expenseAmountController.text);
    final canRecordExpense =
        selectedCategory != null &&
        selectedCategory.id != null &&
        expenseAmount != null &&
        expenseAmount > 0 &&
        (selectedCategory.kind == BudgetCategoryKind.adjustable
            ? expenseAmount <=
                  selectedCategory.amount - _spentFor(selectedCategory.id)
            : moneyLeftThisCycle != null &&
                  expenseAmount <= moneyLeftThisCycle);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Icon(Icons.account_balance_wallet),
            const SizedBox(width: 8),
            Text('Vault', style: Theme.of(context).textTheme.titleLarge),
            const Spacer(),
            IconButton(
              key: const Key('vault-settings-button'),
              icon: const Icon(Icons.settings),
              tooltip: 'Cycle settings',
              onPressed: _isLoading || _loadError != null
                  ? null
                  : _openCycleSettings,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_isLoading) const Text('Loading saved cycle...'),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Money left this cycle'),
              const SizedBox(height: 8),
              Text(
                moneyLeftThisCycle == null
                    ? '-'
                    : formatRupiah(moneyLeftThisCycle),
                key: const Key('money-left-this-cycle'),
                style: Theme.of(context).textTheme.headlineLarge,
              ),
              const SizedBox(height: 4),
              const Text('After fixed commitments and recorded spending'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _SummaryCard(
                title: 'Commitments',
                amount: reservedTotal == null
                    ? '-'
                    : formatRupiah(reservedTotal),
                amountKey: const Key('commitments-total'),
              ),
            ),
            Expanded(
              child: _SummaryCard(
                title: 'Recent spending',
                amount: recentSpending == null
                    ? '-'
                    : formatRupiah(recentSpending),
              ),
            ),
          ],
        ),
        if (_loadError != null) ...[
          const SizedBox(height: 12),
          Text(
            _loadError!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          TextButton(onPressed: _loadCycle, child: const Text('Retry loading')),
        ],
        if (!_isLoading && _loadError == null && _cycleFunds == null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Set up this cycle',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Set your cycle funds and fixed commitments to start planning.',
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('open-cycle-setup'),
                      onPressed: _openCycleSettings,
                      child: const Text('Set up this cycle'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_cycleSavedFeedback)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 4),
            child: Text('Saved on this device.'),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<_VaultMode>(
                  key: const Key('vault-mode-selector'),
                  segments: const [
                    ButtonSegment(
                      value: _VaultMode.logSpending,
                      label: Text('Log spending'),
                      icon: Icon(Icons.edit_note),
                    ),
                    ButtonSegment(
                      value: _VaultMode.adjustBudgets,
                      label: Text('Adjust budgets'),
                      icon: Icon(Icons.tune),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (selection) {
                    setState(() => _mode = selection.first);
                  },
                ),
                const SizedBox(height: 16),
                if (_mode == _VaultMode.logSpending)
                  _buildSpendingContent(
                    savedCategories,
                    selectedCategoryId,
                    canRecordExpense,
                  )
                else
                  _buildBudgetContent(
                    availableToPlan,
                    budgetTotal,
                    budgetsExceedAvailable,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSpendingContent(
    List<_BudgetInput> savedCategories,
    int? selectedCategoryId,
    bool canRecordExpense,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context, 'Daily spending'),
        const Text('Each entry reduces its category budget for this cycle.'),
        const SizedBox(height: 8),
        TextField(
          key: const Key('daily-expense-amount'),
          controller: _expenseAmountController,
          onChanged: (_) => setState(() => _expenseError = null),
          keyboardType: const TextInputType.numberWithOptions(
            decimal: false,
            signed: false,
          ),
          inputFormatters: [RupiahInputFormatter()],
          decoration: const InputDecoration(labelText: 'Amount spent'),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          key: ValueKey('expense-category-${selectedCategoryId ?? 'none'}'),
          initialValue: selectedCategoryId,
          decoration: const InputDecoration(labelText: 'Category'),
          items: savedCategories
              .map(
                (entry) => DropdownMenuItem(
                  value: entry.id,
                  child: Text(_categoryDropdownLabel(entry)),
                ),
              )
              .toList(),
          onChanged: savedCategories.isNotEmpty
              ? (value) => setState(() {
                  _selectedBudgetCategoryId = value;
                  _expenseError = null;
                })
              : null,
        ),
        if (_expenseError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _expenseError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        SizedBox(
          width: double.infinity,
          child: FilledButton.tonal(
            onPressed: canRecordExpense ? _recordExpense : null,
            child: const Text('Add spending'),
          ),
        ),
        if (_expenses.isEmpty)
          const Text('No spending recorded this cycle yet.')
        else
          for (final expense in _expenses) _buildExpenseRow(expense),
      ],
    );
  }

  String _categoryDropdownLabel(_BudgetInput entry) {
    final name = entry.categoryController.text.trim();
    if (entry.kind == BudgetCategoryKind.normal) {
      return '$name (Normal)';
    }
    final remaining = entry.amount - _spentFor(entry.id);
    return '$name (${formatRupiah(remaining)} left)';
  }

  Widget _buildBudgetContent(
    int? availableToPlan,
    int? budgetTotal,
    bool budgetsExceedAvailable,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(context, 'Flexible category budgets'),
        const Text(
          'Fixed bills live in Settings. Adjustable categories have a cap; '
          'Normal categories spend freely from remaining cycle money.',
        ),
        if (_budgetCategories.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('No category budgets yet.'),
          )
        else
          for (var index = 0; index < _budgetCategories.length; index++)
            _buildBudgetCategory(
              _budgetCategories[index],
              index,
              availableToPlan,
            ),
        TextButton.icon(
          onPressed: _addBudgetCategory,
          icon: const Icon(Icons.add),
          label: const Text('Add budget category'),
        ),
        if (budgetsExceedAvailable)
          const Text(
            'Category budgets cannot exceed funds after commitments.',
            style: TextStyle(color: Colors.red),
          ),
        const SizedBox(height: 8),
        Text(
          'Allocated to categories: '
          '${budgetTotal == null ? '-' : formatRupiah(budgetTotal)}',
        ),
        Text(
          'Unallocated: ${availableToPlan == null || budgetTotal == null || budgetTotal > availableToPlan ? '-' : formatRupiah(availableToPlan - budgetTotal)}',
          key: const Key('unallocated-budget'),
        ),
        if (_saveError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _saveError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_budgetsSavedFeedback)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Saved on this device.'),
          ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const Key('save-budgets'),
            onPressed: _isLoading || _isSaving || _loadError != null
                ? null
                : _saveBudgets,
            child: Text(_isSaving ? 'Saving...' : 'Save budgets'),
          ),
        ),
      ],
    );
  }

  Widget _buildBudgetCategory(
    _BudgetInput entry,
    int index,
    int? availableToPlan,
  ) {
    final spent = _spentFor(entry.id);
    final categoryName = entry.categoryController.text.trim();
    final duplicate =
        categoryName.isNotEmpty &&
        _budgetCategories
            .where(
              (other) =>
                  other != entry &&
                  other.categoryController.text.trim().toLowerCase() ==
                      categoryName.toLowerCase(),
            )
            .isNotEmpty;

    final otherAdjustableBudgets = _budgetCategories
        .where(
          (other) =>
              other != entry && other.kind == BudgetCategoryKind.adjustable,
        )
        .fold<int>(0, (sum, other) => sum + other.amount);
    final maxAllowed = availableToPlan == null
        ? spent
        : availableToPlan - otherAdjustableBudgets;
    final sliderScale = max(availableToPlan ?? 0, entry.amount);
    final sliderMax = sliderScale == 0 ? 1.0 : sliderScale.toDouble();
    final sliderValue = sliderScale == 0
        ? 0.0
        : entry.amount.clamp(0, sliderScale).toDouble();
    final canAdjust =
        sliderScale > 0 && availableToPlan != null && maxAllowed >= spent;

    final amountInput = entry.amountController.text;
    final parsedAmount = parseRupiah(amountInput);
    final invalidAmount =
        (amountInput.trim().isNotEmpty && parsedAmount == null) ||
        (_submitted && parsedAmount == null);

    return Card(
      key: Key('budget-category-$index'),
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: Key('budget-name-$index'),
                    controller: entry.categoryController,
                    onChanged: (_) => _onBudgetChanged(),
                    decoration: InputDecoration(
                      labelText: 'Budget category',
                      errorText: _submitted && categoryName.isEmpty
                          ? 'Enter a category.'
                          : duplicate
                          ? 'Category names must be unique.'
                          : null,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: spent > 0
                      ? 'Cannot remove a category with spending'
                      : 'Remove budget category',
                  onPressed: spent > 0
                      ? null
                      : () => _removeBudgetCategory(entry),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SegmentedButton<BudgetCategoryKind>(
              key: Key('budget-kind-$index'),
              segments: const [
                ButtonSegment(
                  value: BudgetCategoryKind.adjustable,
                  label: Text('Adjustable'),
                ),
                ButtonSegment(
                  value: BudgetCategoryKind.normal,
                  label: Text('Normal'),
                ),
              ],
              selected: {entry.kind},
              onSelectionChanged: (selection) {
                setState(() {
                  entry.kind = selection.first;
                  if (entry.kind == BudgetCategoryKind.normal) {
                    entry.amount = 0;
                    entry.amountController.text = '0';
                  }
                  _budgetsSavedFeedback = false;
                  _cycleSavedFeedback = false;
                  _saveError = null;
                });
              },
            ),
            if (entry.kind == BudgetCategoryKind.adjustable) ...[
              const SizedBox(height: 8),
              TextField(
                key: Key('budget-amount-$index'),
                controller: entry.amountController,
                onChanged: (value) {
                  final parsed = parseRupiah(value);
                  setState(() {
                    if (parsed != null) {
                      entry.amount = parsed;
                    }
                    _budgetsSavedFeedback = false;
                    _cycleSavedFeedback = false;
                    _saveError = null;
                  });
                },
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: false,
                  signed: false,
                ),
                inputFormatters: [RupiahInputFormatter()],
                decoration: InputDecoration(
                  labelText: 'Budget amount',
                  errorText: invalidAmount ? 'Enter a valid amount.' : null,
                ),
              ),
              Slider(
                key: Key('budget-slider-${entry.id ?? 'new-$index'}'),
                value: sliderValue,
                min: 0,
                max: sliderMax,
                onChanged: canAdjust
                    ? (value) {
                        final step = sliderScale >= 50000
                            ? 5000
                            : sliderScale >= 10000
                            ? 1000
                            : 1;
                        final raw = value.round();
                        final int nextAmount;
                        if (raw <= spent) {
                          nextAmount = spent;
                        } else if (raw >= maxAllowed) {
                          nextAmount = maxAllowed;
                        } else {
                          final snapped = ((raw + step ~/ 2) ~/ step) * step;
                          nextAmount = snapped.clamp(spent, maxAllowed);
                        }
                        setState(() {
                          entry.amount = nextAmount;
                          entry.amountController.text = formatRupiah(
                            nextAmount,
                          );
                          _budgetsSavedFeedback = false;
                          _cycleSavedFeedback = false;
                          _saveError = null;
                        });
                      }
                    : null,
              ),
              Text(
                'Budget ${formatRupiah(entry.amount)} | '
                'Spent ${formatRupiah(spent)} | '
                'Remaining ${formatRupiah(entry.amount - spent)}',
                key: Key('budget-remaining-${entry.id ?? 'new-$index'}'),
              ),
              if (entry.amount < spent)
                const Text(
                  'Budget cannot be lower than recorded spending.',
                  style: TextStyle(color: Colors.red),
                ),
            ] else ...[
              const SizedBox(height: 8),
              Text(
                'Spent ${formatRupiah(spent)} | No category cap',
                key: Key('budget-remaining-${entry.id ?? 'new-$index'}'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExpenseRow(DailyExpense expense) {
    final category = _budgetCategories
        .where((entry) => entry.id == expense.categoryId)
        .firstOrNull;
    return ListTile(
      key: Key('daily-expense-${expense.id}'),
      contentPadding: EdgeInsets.zero,
      title: Text(category?.categoryController.text.trim() ?? 'Category'),
      subtitle: Text(_dateLabel(expense.spentOn)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(formatRupiah(expense.amount)),
          IconButton(
            key: Key('delete-expense-${expense.id}'),
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Remove spending',
            onPressed: () => _deleteExpense(expense),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
    );
  }

  String _dateLabel(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}

class CycleSettingsPage extends StatefulWidget {
  const CycleSettingsPage({
    super.key,
    required this.store,
    this.initialFunds,
    this.initialDefaultFunds,
    this.initialCommitments = const [],
    this.budgetCategories = const [],
    this.totalSpent = 0,
  });

  final CycleStore store;
  final int? initialFunds;
  final int? initialDefaultFunds;
  final List<Commitment> initialCommitments;
  final List<BudgetCategory> budgetCategories;
  final int totalSpent;

  @override
  State<CycleSettingsPage> createState() => _CycleSettingsPageState();
}

class _CycleSettingsPageState extends State<CycleSettingsPage> {
  late final TextEditingController _defaultFundsController;
  late final TextEditingController _cycleFundsController;
  late List<_CommitmentInput> _commitments;
  bool _isSaving = false;
  bool _submitted = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _defaultFundsController = TextEditingController(
      text: widget.initialDefaultFunds == null
          ? ''
          : formatRupiah(widget.initialDefaultFunds!),
    );
    _cycleFundsController = TextEditingController(
      text: widget.initialFunds == null
          ? ''
          : formatRupiah(widget.initialFunds!),
    );
    _commitments = widget.initialCommitments
        .map(
          (entry) => _CommitmentInput(
            category: entry.category,
            amount: formatRupiah(entry.amount),
          ),
        )
        .toList();
  }

  int? get _defaultFunds => _defaultFundsController.text.trim().isEmpty
      ? null
      : parseRupiah(_defaultFundsController.text);

  bool get _hasValidDefaultFunds =>
      _defaultFundsController.text.trim().isEmpty || _defaultFunds != null;

  int? get _cycleFunds => parseRupiah(_cycleFundsController.text);

  int? get _reservedTotal => sumRupiah(
    _commitments.map((entry) => parseRupiah(entry.amountController.text)),
  );

  int? get _availableToPlan => availableRupiah(
    _cycleFunds,
    _commitments.map((entry) => parseRupiah(entry.amountController.text)),
  );

  bool get _hasValidCommitments {
    return _commitments.every(
      (entry) =>
          entry.categoryController.text.trim().isNotEmpty &&
          parseRupiah(entry.amountController.text) != null,
    );
  }

  int get _adjustableBudgetTotal =>
      sumRupiah(
        widget.budgetCategories
            .where((entry) => entry.kind == BudgetCategoryKind.adjustable)
            .map((entry) => entry.amount),
      ) ??
      0;

  void _onChanged() {
    setState(() => _saveError = null);
  }

  void _addCommitment() {
    setState(() {
      _commitments.add(_CommitmentInput(category: '', amount: ''));
      _saveError = null;
    });
  }

  void _removeCommitment(_CommitmentInput entry) {
    setState(() {
      _commitments.remove(entry);
      _saveError = null;
    });
    entry.dispose();
  }

  Future<void> _saveCycle() async {
    setState(() {
      _submitted = true;
      _saveError = null;
    });
    final funds = _cycleFunds;
    final reserved = _reservedTotal;
    final available = _availableToPlan;
    if (!_hasValidDefaultFunds ||
        funds == null ||
        reserved == null ||
        reserved > funds ||
        !_hasValidCommitments ||
        available == null ||
        available < widget.totalSpent ||
        available < _adjustableBudgetTotal) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      final saved = await widget.store.save(
        CycleData(
          funds: funds,
          defaultFunds: _defaultFunds,
          commitments: _commitments
              .map(
                (entry) => Commitment(
                  category: entry.categoryController.text.trim(),
                  amount: parseRupiah(entry.amountController.text)!,
                ),
              )
              .toList(),
          budgetCategories: widget.budgetCategories,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (error) {
      debugPrint('Failed to save cycle: $error');
      if (mounted) {
        setState(() => _saveError = 'Could not save your cycle. Please retry.');
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  void dispose() {
    _defaultFundsController.dispose();
    _cycleFundsController.dispose();
    for (final entry in _commitments) {
      entry.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final defaultFundsInput = _defaultFundsController.text;
    final defaultFunds = _defaultFunds;
    final hasInvalidDefaultFunds =
        defaultFundsInput.trim().isNotEmpty && defaultFunds == null;

    final fundsInput = _cycleFundsController.text;
    final cycleFunds = _cycleFunds;
    final reservedTotal = _reservedTotal;
    final availableToPlan = _availableToPlan;
    final hasInvalidFunds = fundsInput.trim().isNotEmpty && cycleFunds == null;
    final reserveExceedsFunds =
        cycleFunds != null &&
        reservedTotal != null &&
        reservedTotal > cycleFunds;
    final belowSpent =
        availableToPlan != null && availableToPlan < widget.totalSpent;
    final belowBudgets =
        availableToPlan != null && availableToPlan < _adjustableBudgetTotal;

    return Scaffold(
      appBar: AppBar(title: const Text('Cycle settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const Key('default-cycle-funds'),
            controller: _defaultFundsController,
            onChanged: (_) => _onChanged(),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: false,
              signed: false,
            ),
            inputFormatters: [RupiahInputFormatter()],
            decoration: InputDecoration(
              labelText: 'Default starting cycle funds',
              helperText: 'Used when starting a new cycle',
              errorText: hasInvalidDefaultFunds
                  ? 'Enter a valid non-negative amount.'
                  : null,
            ),
          ),
          if (defaultFunds != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () {
                  setState(() {
                    _cycleFundsController.text = formatRupiah(defaultFunds);
                    _saveError = null;
                  });
                },
                child: const Text('Use default for new cycle'),
              ),
            ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('cycle-funds'),
            controller: _cycleFundsController,
            onChanged: (_) => _onChanged(),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: false,
              signed: false,
            ),
            inputFormatters: [RupiahInputFormatter()],
            decoration: InputDecoration(
              labelText: 'Money available this cycle',
              errorText: hasInvalidFunds || (_submitted && cycleFunds == null)
                  ? 'Enter a valid non-negative amount.'
                  : null,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Fixed commitments',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          if (_commitments.isEmpty)
            const Text('No fixed commitments yet.')
          else
            for (var index = 0; index < _commitments.length; index++)
              _buildCommitmentField(
                _commitments[index],
                index,
                cycleFunds,
                reservedTotal,
              ),
          TextButton.icon(
            onPressed: _addCommitment,
            icon: const Icon(Icons.add),
            label: const Text('Add fixed commitment'),
          ),
          if (reserveExceedsFunds)
            const Text(
              'Commitments cannot exceed cycle funds.',
              style: TextStyle(color: Colors.red),
            ),
          const SizedBox(height: 16),
          const Text('Available to plan this cycle'),
          const SizedBox(height: 4),
          Text(
            availableToPlan == null
                ? (reserveExceedsFunds
                      ? 'Fix the commitment amounts above.'
                      : hasInvalidFunds ||
                            !_hasValidCommitments ||
                            reservedTotal == null
                      ? 'Enter valid amounts and categories above.'
                      : 'Enter an amount to calculate.')
                : formatRupiah(availableToPlan),
            key: const Key('available-to-plan'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (belowSpent)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Available funds cannot be less than recorded spending (${formatRupiah(widget.totalSpent)}).',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (belowBudgets)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Available funds cannot be less than allocated category budgets (${formatRupiah(_adjustableBudgetTotal)}).',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_saveError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _saveError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _isSaving ? null : _saveCycle,
              child: Text(_isSaving ? 'Saving...' : 'Save cycle'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCommitmentField(
    _CommitmentInput entry,
    int index,
    int? funds,
    int? reservedTotal,
  ) {
    final category = entry.categoryController.text.trim();
    final amountInput = entry.amountController.text;
    final amount = parseRupiah(amountInput);
    final invalidAmount = amountInput.trim().isNotEmpty && amount == null;
    final invalidCategory = _submitted && category.isEmpty;
    final invalidEmptyAmount = _submitted && amountInput.trim().isEmpty;
    final exceedsFunds =
        funds != null && reservedTotal != null && reservedTotal > funds;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: TextField(
              key: Key('commitment-category-$index'),
              controller: entry.categoryController,
              onChanged: (_) => _onChanged(),
              decoration: InputDecoration(
                labelText: 'Commitment',
                errorText: invalidCategory ? 'Enter a commitment.' : null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextField(
              key: Key('commitment-amount-$index'),
              controller: entry.amountController,
              onChanged: (_) => _onChanged(),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: false,
                signed: false,
              ),
              inputFormatters: [RupiahInputFormatter()],
              decoration: InputDecoration(
                labelText: 'Amount',
                errorText: invalidAmount || invalidEmptyAmount
                    ? 'Enter a valid amount.'
                    : exceedsFunds && amount != null
                    ? 'Reduce commitments.'
                    : null,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Remove commitment',
            onPressed: () => _removeCommitment(entry),
            icon: const Icon(Icons.remove_circle_outline),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.title,
    required this.amount,
    this.amountKey,
  });

  final String title;
  final String amount;
  final Key? amountKey;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            const SizedBox(height: 8),
            Text(amount, key: amountKey),
          ],
        ),
      ),
    );
  }
}

class _CommitmentInput {
  _CommitmentInput({required String category, required String amount})
    : categoryController = TextEditingController(text: category),
      amountController = TextEditingController(text: amount);

  final TextEditingController categoryController;
  final TextEditingController amountController;

  void dispose() {
    categoryController.dispose();
    amountController.dispose();
  }
}

class _BudgetInput {
  _BudgetInput({
    this.id,
    required String category,
    required this.amount,
    this.kind = BudgetCategoryKind.adjustable,
  }) : categoryController = TextEditingController(text: category),
       amountController = TextEditingController(text: formatRupiah(amount));

  int? id;
  final TextEditingController categoryController;
  final TextEditingController amountController;
  int amount;
  BudgetCategoryKind kind;

  void dispose() {
    categoryController.dispose();
    amountController.dispose();
  }
}
