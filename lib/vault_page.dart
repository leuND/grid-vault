import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'cycle_dates.dart';
import 'cycle_store.dart';
import 'money.dart';
import 'settings_page.dart';
import 'stoic_widgets.dart';

class VaultPage extends StatefulWidget {
  const VaultPage({
    super.key,
    this.store,
    this.reloadToken = 0,
    this.clock,
    this.showInlineLogSpending = true,
    this.onOpenSettings,
  });

  final CycleStore? store;
  final int reloadToken;
  final DateTime Function()? clock;
  final bool showInlineLogSpending;
  final VoidCallback? onOpenSettings;

  @override
  State<VaultPage> createState() => _VaultPageState();
}

enum _VaultMode { logSpending, adjustBudgets }

class _VaultPageState extends State<VaultPage> {
  final _expenseAmountController = TextEditingController();
  late final CycleStore _store;
  late final bool _ownsStore;
  int? _cycleFunds;
  int? _defaultFunds;
  int _cycle2PayoutDay = 14;
  bool _h1RuleEnabled = true;
  List<Commitment> _commitments = [];
  late List<_BudgetInput> _budgetCategories;
  List<DailyExpense> _expenses = [];
  List<CommitmentExpense> _commitmentExpenses = [];
  int? _selectedBudgetCategoryId;
  _VaultMode _mode = _VaultMode.logSpending;
  DateTime? _selectedSpendingDate;
  int _spendingSlideDir = -1;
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
    _ownsStore = widget.store == null;
    _store = widget.store ?? CycleStore();
    _budgetCategories = [];
    unawaited(_loadCycle());
  }

  @override
  void didUpdateWidget(VaultPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadToken != widget.reloadToken) {
      unawaited(_loadCycle());
    }
  }

  void _applyCycleData(CycleData cycle) {
    for (final entry in _budgetCategories) {
      entry.dispose();
    }
    _cycleFunds = cycle.funds;
    _defaultFunds = cycle.defaultFunds;
    _cycle2PayoutDay = cycle.cycle2PayoutDay;
    _h1RuleEnabled = cycle.h1RuleEnabled;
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
    _commitmentExpenses = cycle.commitmentExpenses;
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
    try {
      final cycle = await _store.load();
      if (!mounted) return;
      final totalSpent = sumRupiah(cycle.expenses.map((e) => e.amount)) ?? 0;
      final activeCycleNumber = computeCycleStatus(
        (widget.clock ?? DateTime.now)(),
        rules: CycleRules(
          cycle2PayoutDay: cycle.cycle2PayoutDay,
          h1RuleEnabled: cycle.h1RuleEnabled,
        ),
      ).cycleNumber;
      final saved = await Navigator.of(context).push<CycleData>(
        MaterialPageRoute(
          builder: (_) => CycleSettingsPage(
            store: _store,
            initialFunds: cycle.funds,
            initialDefaultFunds: cycle.defaultFunds,
            initialCycle2PayoutDay: cycle.cycle2PayoutDay,
            initialH1RuleEnabled: cycle.h1RuleEnabled,
            initialCommitments: cycle.commitments,
            budgetCategories: cycle.budgetCategories,
            totalSpent: totalSpent,
            activeCycleNumber: activeCycleNumber,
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
    } catch (error) {
      debugPrint('Failed to load cycle settings: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not load cycle settings. Please retry.'),
        ),
      );
    }
  }

  Future<void> _openNewCycleSheet() async {
    final saved = await showModalBottomSheet<CycleData>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NewCycleSheet(
        store: _store,
        initialBaseFunds: _defaultFunds ?? _cycleFunds ?? 0,
        currentLeftover: _moneyLeftThisCycle ?? 0,
        reservedTotal: _reservedTotal ?? 0,
        expenseCount: _expenses.length,
        activeCycleNumber: _activeCycleNumber,
      ),
    );
    if (!mounted || saved == null) return;
    setState(() {
      _applyCycleData(saved);
      _cycleSavedFeedback = false;
      _budgetsSavedFeedback = false;
      _saveError = null;
      _expenseError = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Started new cycle with ${formatRupiah(saved.funds ?? 0)}.',
        ),
      ),
    );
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

  CycleStatus _currentCycleStatus() => computeCycleStatus(
    (widget.clock ?? DateTime.now)(),
    rules: CycleRules(
      cycle2PayoutDay: _cycle2PayoutDay,
      h1RuleEnabled: _h1RuleEnabled,
    ),
  );

  int get _activeCycleNumber => _currentCycleStatus().cycleNumber;

  Iterable<Commitment> get _activeCommitments =>
      _commitments.where((entry) => entry.appliesToCycle(_activeCycleNumber));

  int? get _reservedTotal =>
      sumRupiah(_activeCommitments.map((entry) => entry.amount));

  int? get _jagoPocketTotal => sumRupiah(
    _activeCommitments
        .where((entry) => entry.kind == CommitmentKind.jagoPocket)
        .map((entry) => entry.amount),
  );

  int? get _availableToPlan => availableRupiah(
    _cycleFunds,
    _activeCommitments.map((entry) => entry.amount),
  );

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
          cycle2PayoutDay: _cycle2PayoutDay,
          h1RuleEnabled: _h1RuleEnabled,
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
        activeCycleNumber: _activeCycleNumber,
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
        activeCycleNumber: _activeCycleNumber,
      );
      if (!mounted) return;
      setState(() {
        _expenses = [expense, ..._expenses];
        _expenseAmountController.clear();
        _expenseError = null;
      });
    } on ArgumentError catch (error) {
      if (mounted) {
        final message = error.message?.toString() ?? '';
        setState(
          () => _expenseError = message.contains('budget remaining')
              ? 'Save your budget changes first, or enter an amount within the saved budget.'
              : (message.isNotEmpty
                    ? message
                    : 'Could not record this spending. Please retry.'),
        );
      }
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
    if (_ownsStore) {
      _store.close();
    }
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
    final cycleStatus = _currentCycleStatus();
    final dailyAllowance = dailyAllowanceRupiah(
      moneyLeftThisCycle,
      cycleStatus,
    );
    final jagoPocketTotal = cycleStatus.cycleNumber == 1
        ? (_jagoPocketTotal ?? 0)
        : 0;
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

    final now = (widget.clock ?? DateTime.now)();
    final today = DateTime(now.year, now.month, now.day);
    final spentToday =
        _expenses
            .where(
              (e) =>
                  e.spentOn.year == today.year &&
                  e.spentOn.month == today.month &&
                  e.spentOn.day == today.day,
            )
            .fold<int>(0, (sum, e) => sum + e.amount) +
        _commitmentExpenses
            .where(
              (e) =>
                  e.spentOn.year == today.year &&
                  e.spentOn.month == today.month &&
                  e.spentOn.day == today.day,
            )
            .fold<int>(0, (sum, e) => sum + e.amount);
    final remainingRatio =
        (availableToPlan != null &&
            availableToPlan > 0 &&
            moneyLeftThisCycle != null)
        ? (moneyLeftThisCycle / availableToPlan).clamp(0.0, 1.0)
        : 0.0;
    final colors = Theme.of(context).colorScheme;

    return JoiPullSummaryShell(
      handleKey: const Key('vault-summary-handle'),
      pullHint: 'Pull for spending summary',
      summary: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Spending summary · Cycle ${cycleStatus.cycleNumber}',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            spentToday > 0
                ? 'Spent ${formatRupiah(spentToday)} today, ${formatRupiah(recentSpending ?? 0)} this cycle.'
                : 'No spending today yet · ${formatRupiah(recentSpending ?? 0)} this cycle.',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            '${cycleStatus.daysRemaining} ${cycleStatus.daysRemaining == 1 ? 'day' : 'days'} to ${formatShortMonthDay(cycleStatus.nextPayoutDate)} · Reserved ${reservedTotal == null ? '-' : formatRupiah(reservedTotal)}',
            style: monoFigureStyle(
              context,
              fontSize: 12,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
      header: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Cycle ${cycleStatus.cycleNumber} · ${cycleStatus.daysRemaining} ${cycleStatus.daysRemaining == 1 ? 'day' : 'days'} left',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Vault',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ],
              ),
            ),
            if (_cycleFunds != null)
              TextButton.icon(
                key: const Key('vault-new-cycle-button'),
                onPressed: _openNewCycleSheet,
                style: TextButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.autorenew, size: 16),
                label: const Text('New cycle'),
              ),
            if (widget.onOpenSettings != null)
              IconButton(
                key: const Key('app-settings-button'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.settings_outlined, size: 20),
                tooltip: 'Settings',
                onPressed: widget.onOpenSettings,
              ),
          ],
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 88),
        children: [
          if (_isLoading) const Text('Loading saved cycle...'),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Money left this cycle',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  moneyLeftThisCycle == null
                      ? '-'
                      : formatRupiah(moneyLeftThisCycle),
                  key: const Key('money-left-this-cycle'),
                  style: monoFigureStyle(context, fontSize: 28),
                ),
                const SizedBox(height: 8),
                Text(
                  dailyAllowance == null
                      ? '-'
                      : '${formatRupiah(dailyAllowance)} / day',
                  key: const Key('vault-daily-allowance'),
                  style: monoFigureStyle(
                    context,
                    fontSize: 15,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: remainingRatio,
                    minHeight: 6,
                    backgroundColor: colors.surfaceContainer,
                    valueColor: AlwaysStoppedAnimation(colors.primary),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  cycleStatus.isH1Day
                      ? 'Cycle ${cycleStatus.cycleNumber} (H-1) · 1 dinner today · ${cycleStatus.daysRemaining} ${cycleStatus.daysRemaining == 1 ? 'day' : 'days'} to ${formatShortMonthDay(cycleStatus.nextPayoutDate)}'
                      : 'Cycle ${cycleStatus.cycleNumber} · ${cycleStatus.daysRemaining} ${cycleStatus.daysRemaining == 1 ? 'day' : 'days'} to ${formatShortMonthDay(cycleStatus.nextPayoutDate)}',
                  key: const Key('vault-cycle-status'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'After fixed commitments and recorded spending',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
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
                  subtitle: jagoPocketTotal > 0
                      ? 'Includes ${formatRupiah(jagoPocketTotal)} Jago'
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SummaryCard(
                  title: 'Recent spending',
                  amount: recentSpending == null
                      ? '-'
                      : formatRupiah(recentSpending),
                  onTap: _openAllCycleSpending,
                ),
              ),
            ],
          ),
          if (_loadError != null) ...[
            const SizedBox(height: 12),
            Text(_loadError!, style: TextStyle(color: colors.error)),
            TextButton(onPressed: _loadCycle, child: const Text('Retry loading')),
          ],
          if (!_isLoading && _loadError == null && _cycleFunds == null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Card(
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
            ),
          if (_cycleSavedFeedback)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text('Saved on this device.'),
            ),
          const SizedBox(height: 16),
          if (widget.showInlineLogSpending) ...[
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
                HapticFeedback.selectionClick();
                setState(() => _mode = selection.first);
              },
            ),
            const SizedBox(height: 16),
          ] else ...[
            // Quiet 2-dot page indicator for the swipeable Spending / Budgets deck
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final m in _VaultMode.values)
                  GestureDetector(
                    onTap: () {
                      if (_mode != m) {
                        HapticFeedback.selectionClick();
                        setState(() => _mode = m);
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: _mode == m ? 20 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: _mode == m
                            ? colors.primary
                            : colors.onSurfaceVariant.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          GestureDetector(
            key: const Key('vault-mode-swipe-deck'),
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: (details) {
              final vx = details.primaryVelocity ?? 0;
              if (vx < -180 && _mode == _VaultMode.logSpending) {
                HapticFeedback.selectionClick();
                setState(() => _mode = _VaultMode.adjustBudgets);
              } else if (vx > 180 && _mode == _VaultMode.adjustBudgets) {
                HapticFeedback.selectionClick();
                setState(() => _mode = _VaultMode.logSpending);
              }
            },
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, anim) {
                final isBudgets =
                    child.key == const ValueKey(_VaultMode.adjustBudgets);
                final begin = Offset(isBudgets ? 0.28 : -0.28, 0);
                return FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween(begin: begin, end: Offset.zero).animate(anim),
                    child: ScaleTransition(
                      scale: Tween(begin: 0.96, end: 1.0).animate(anim),
                      child: child,
                    ),
                  ),
                );
              },
              child: _mode == _VaultMode.logSpending
                  ? Container(
                      key: const ValueKey(_VaultMode.logSpending),
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: _buildSpendingContent(
                        savedCategories,
                        selectedCategoryId,
                        canRecordExpense,
                        today,
                      ),
                    )
                  : Container(
                      key: const ValueKey(_VaultMode.adjustBudgets),
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: _buildBudgetContent(
                        availableToPlan,
                        budgetTotal,
                        budgetsExceedAvailable,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  void _shiftSpendingDay(DateTime today, int deltaDays) {
    final base = _selectedSpendingDate ?? today;
    final next = base.add(Duration(days: deltaDays));
    if (next.isAfter(today)) return;
    HapticFeedback.selectionClick();
    setState(() {
      _spendingSlideDir = deltaDays;
      _selectedSpendingDate = _sameDay(next, today) ? null : next;
    });
  }

  Widget _buildSpendingContent(
    List<_BudgetInput> savedCategories,
    int? selectedCategoryId,
    bool canRecordExpense,
    DateTime today,
  ) {
    final colors = Theme.of(context).colorScheme;
    final filterDate = _selectedSpendingDate;
    final activeDate = filterDate ?? today;
    final visibleExpenses = _expenses
        .where((e) => _sameDay(e.spentOn, activeDate))
        .toList();
    final visibleCommitmentExpenses = _commitmentExpenses
        .where((e) => _sameDay(e.spentOn, activeDate))
        .toList();
    final dayOffset = filterDate == null
        ? 0
        : filterDate.difference(today).inDays;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                filterDate == null
                    ? 'Today'
                    : formatShortMonthDay(filterDate),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            TextButton(
              key: const Key('vault-all-cycle-spending'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: _openAllCycleSpending,
              child: const Text('All cycle'),
            ),
            const SizedBox(width: 4),
            NotionTodayTrailButton(
              key: const Key('vault-today-trail'),
              todayDay: today.day,
              dayOffset: dayOffset,
              onScrubDays: (delta) => _shiftSpendingDay(today, delta),
              onTap: () {
                if (_selectedSpendingDate != null) {
                  setState(() {
                    _spendingSlideDir = 1;
                    _selectedSpendingDate = null;
                  });
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (widget.showInlineLogSpending) ...[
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
                style: TextStyle(color: colors.error),
              ),
            ),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonal(
              onPressed: canRecordExpense ? _recordExpense : null,
              child: const Text('Add spending'),
            ),
          ),
          const SizedBox(height: 8),
        ],
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) {
            final begin = Offset(_spendingSlideDir < 0 ? -0.14 : 0.14, 0);
            return FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween(begin: begin, end: Offset.zero).animate(anim),
                child: child,
              ),
            );
          },
          child: KeyedSubtree(
            key: ValueKey(filterDate?.toIso8601String() ?? 'today'),
            child: visibleExpenses.isEmpty && visibleCommitmentExpenses.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      filterDate == null
                          ? 'No spending recorded today.'
                          : 'No spending recorded on this day.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (final expense in visibleExpenses)
                        _buildExpenseRow(expense),
                      for (final expense in visibleCommitmentExpenses)
                        _buildCommitmentExpenseRow(expense),
                    ],
                  ),
          ),
        ),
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
          Text(
            'Category budgets cannot exceed funds after commitments.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                Text(
                  'Budget cannot be lower than recorded spending.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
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

  Future<void> _openAllCycleSpending() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final total =
                (sumRupiah(_expenses.map((e) => e.amount)) ?? 0) +
                (sumRupiah(_commitmentExpenses.map((e) => e.amount)) ?? 0);
            return SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.75,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'This cycle\'s spending',
                              style: Theme.of(
                                sheetContext,
                              ).textTheme.titleMedium,
                            ),
                          ),
                          Text(
                            formatRupiah(total),
                            style: monoFigureStyle(
                              sheetContext,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_expenses.isEmpty && _commitmentExpenses.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'No spending recorded this cycle yet.',
                            style: Theme.of(sheetContext).textTheme.bodySmall,
                          ),
                        )
                      else
                        Flexible(
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              for (final expense in _expenses)
                                _buildExpenseRow(
                                  expense,
                                  onDelete: () async {
                                    await _deleteExpense(expense);
                                    if (sheetContext.mounted) {
                                      setSheetState(() {});
                                    }
                                  },
                                ),
                              for (final expense in _commitmentExpenses)
                                _buildCommitmentExpenseRow(
                                  expense,
                                  onDelete: () async {
                                    await _deleteCommitmentExpense(expense);
                                    if (sheetContext.mounted) {
                                      setSheetState(() {});
                                    }
                                  },
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildExpenseRow(DailyExpense expense, {VoidCallback? onDelete}) {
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
          Text(
            formatRupiah(expense.amount),
            style: monoFigureStyle(context, fontSize: 13),
          ),
          IconButton(
            key: Key('delete-expense-${expense.id}'),
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Remove spending',
            onPressed: onDelete ?? () => _deleteExpense(expense),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteCommitmentExpense(CommitmentExpense expense) async {
    try {
      await _store.deleteCommitmentExpense(expense.id);
      if (!mounted) return;
      await _loadCycle();
    } catch (error) {
      debugPrint('Failed to delete commitment expense: $error');
    }
  }

  Widget _buildCommitmentExpenseRow(
    CommitmentExpense expense, {
    VoidCallback? onDelete,
  }) {
    return ListTile(
      key: Key('commitment-expense-${expense.id}'),
      contentPadding: EdgeInsets.zero,
      title: Text('${expense.commitmentCategory} · Commitment'),
      subtitle: Text(_dateLabel(expense.spentOn)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatRupiah(expense.amount),
            style: monoFigureStyle(
              context,
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          IconButton(
            key: Key('delete-commitment-expense-${expense.id}'),
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Remove commitment spending',
            onPressed: onDelete ?? () => _deleteCommitmentExpense(expense),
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

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.title,
    required this.amount,
    this.amountKey,
    this.subtitle,
    this.onTap,
  });

  final String title;
  final String amount;
  final Key? amountKey;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          const SizedBox(height: 8),
          Text(amount, key: amountKey),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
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

class _NewCycleSheet extends StatefulWidget {
  const _NewCycleSheet({
    required this.store,
    required this.initialBaseFunds,
    required this.currentLeftover,
    required this.reservedTotal,
    required this.expenseCount,
    required this.activeCycleNumber,
  });

  final CycleStore store;
  final int initialBaseFunds;
  final int currentLeftover;
  final int reservedTotal;
  final int expenseCount;
  final int activeCycleNumber;

  @override
  State<_NewCycleSheet> createState() => _NewCycleSheetState();
}

class _NewCycleSheetState extends State<_NewCycleSheet> {
  late final TextEditingController _fundsController;
  bool _carryOverLeftover = false;
  bool _isSaving = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _fundsController = TextEditingController(
      text: formatRupiah(widget.initialBaseFunds),
    );
  }

  @override
  void dispose() {
    _fundsController.dispose();
    super.dispose();
  }

  void _toggleCarryOver(bool? checked) {
    final next = checked ?? false;
    final current = parseRupiah(_fundsController.text) ?? 0;
    final adjusted = next
        ? current + widget.currentLeftover
        : (current - widget.currentLeftover).clamp(0, 0x7fffffffffffffff);
    setState(() {
      _carryOverLeftover = next;
      _errorText = null;
      _fundsController.text = formatRupiah(adjusted);
    });
  }

  Future<void> _confirm() async {
    final parsed = parseRupiah(_fundsController.text);
    if (parsed == null || parsed < widget.reservedTotal) {
      setState(() {
        _errorText =
            'Cycle funds must cover commitments (${formatRupiah(widget.reservedTotal)}).';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });
    try {
      final saved = await widget.store.startNewCycle(
        newFunds: parsed,
        activeCycleNumber: widget.activeCycleNumber,
      );
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (error) {
      debugPrint('Failed to start new cycle: $error');
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorText = 'Could not start new cycle. Please retry.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Start new cycle',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                'Clears ${widget.expenseCount} recorded ${widget.expenseCount == 1 ? 'expense' : 'expenses'} and keeps your commitments & categories.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('new-cycle-funds'),
                controller: _fundsController,
                onChanged: (_) => setState(() => _errorText = null),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: false,
                  signed: false,
                ),
                inputFormatters: [RupiahInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Starting cycle funds',
                  border: OutlineInputBorder(),
                ),
              ),
              if (widget.currentLeftover > 0) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  key: const Key('new-cycle-carry-over'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Add leftover (+${formatRupiah(widget.currentLeftover)})',
                  ),
                  value: _carryOverLeftover,
                  onChanged: _isSaving ? null : _toggleCarryOver,
                ),
              ],
              if (_errorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorText!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('confirm-new-cycle'),
                  onPressed: _isSaving ? null : _confirm,
                  child: Text(_isSaving ? 'Starting...' : 'Start new cycle'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
