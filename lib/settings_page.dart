import 'package:material_ui/material_ui.dart';

import 'cycle_store.dart';
import 'money.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.cycleStore, this.onVaultSaved});

  final CycleStore cycleStore;
  final VoidCallback? onVaultSaved;

  Future<void> _openCycleSettings(BuildContext context) async {
    try {
      final cycle = await cycleStore.load();
      if (!context.mounted) return;
      final totalSpent = sumRupiah(cycle.expenses.map((e) => e.amount)) ?? 0;
      final saved = await Navigator.of(context).push<CycleData>(
        MaterialPageRoute(
          builder: (_) => CycleSettingsPage(
            store: cycleStore,
            initialFunds: cycle.funds,
            initialDefaultFunds: cycle.defaultFunds,
            initialCommitments: cycle.commitments,
            budgetCategories: cycle.budgetCategories,
            totalSpent: totalSpent,
          ),
        ),
      );
      if (saved != null) {
        onVaultSaved?.call();
      }
    } catch (error) {
      debugPrint('Failed to load cycle settings: $error');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not load cycle settings. Please retry.'),
        ),
      );
    }
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          _sectionHeader(context, 'Vault'),
          ListTile(
            key: const Key('settings-vault-cycle'),
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('Cycle & fixed commitments'),
            subtitle: const Text(
              'Starting funds, mid-cycle balance, and fixed bills',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openCycleSettings(context),
          ),
          const ListTile(
            enabled: false,
            leading: Icon(Icons.date_range_outlined),
            title: Text('Cycle dates & H-1 rules'),
            subtitle: Text(
              'Coming soon — semi-monthly dates and daily allowance',
            ),
          ),
          _sectionHeader(context, 'Grid'),
          const ListTile(
            enabled: false,
            leading: Icon(Icons.calendar_month_outlined),
            title: Text('Google Calendar sync'),
            subtitle: Text(
              'Coming soon — Main Schedule, College | Main, College | Sides, Research',
            ),
          ),
          const ListTile(
            enabled: false,
            leading: Icon(Icons.schedule_outlined),
            title: Text('Work hours & late-night mode'),
            subtitle: Text(
              'Coming soon — timeboxing defaults and past-midnight sessions',
            ),
          ),
          const ListTile(
            enabled: false,
            leading: Icon(Icons.timer_outlined),
            title: Text('Duration presets'),
            subtitle: Text(
              'Coming soon — editable defaults for classes and tasks',
            ),
          ),
        ],
      ),
    );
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
    final errorColor = Theme.of(context).colorScheme.error;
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
            Text(
              'Commitments cannot exceed cycle funds.',
              style: TextStyle(color: errorColor),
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
                style: TextStyle(color: errorColor),
              ),
            ),
          if (belowBudgets)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Available funds cannot be less than allocated category budgets (${formatRupiah(_adjustableBudgetTotal)}).',
                style: TextStyle(color: errorColor),
              ),
            ),
          if (_saveError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_saveError!, style: TextStyle(color: errorColor)),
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
