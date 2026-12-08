import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'calendar_sync.dart';
import 'cycle_dates.dart';
import 'cycle_store.dart';
import 'day_planner.dart';
import 'money.dart';
import 'task_store.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.cycleStore,
    this.taskStore,
    this.calendarSyncService,
    this.onVaultSaved,
    this.onGridSaved,
    this.clock,
  });

  final CycleStore cycleStore;
  final TaskStore? taskStore;
  final CalendarSyncService? calendarSyncService;
  final VoidCallback? onVaultSaved;
  final VoidCallback? onGridSaved;
  final DateTime Function()? clock;

  Future<void> _openCycleSettings(BuildContext context) async {
    try {
      final cycle = await cycleStore.load();
      if (!context.mounted) return;
      final totalSpent = sumRupiah(cycle.expenses.map((e) => e.amount)) ?? 0;
      final activeCycleNumber = computeCycleStatus(
        (clock ?? DateTime.now)(),
        rules: CycleRules(
          cycle2PayoutDay: cycle.cycle2PayoutDay,
          h1RuleEnabled: cycle.h1RuleEnabled,
        ),
      ).cycleNumber;
      final saved = await Navigator.of(context).push<CycleData>(
        MaterialPageRoute(
          builder: (_) => CycleSettingsPage(
            store: cycleStore,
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

  Future<void> _openCycleDatesSettings(BuildContext context) async {
    try {
      final cycle = await cycleStore.load();
      if (!context.mounted) return;
      final saved = await Navigator.of(context).push<CycleData>(
        MaterialPageRoute(
          builder: (_) => CycleDatesSettingsPage(
            store: cycleStore,
            initialCycle: cycle,
            clock: clock,
          ),
        ),
      );
      if (saved != null) {
        onVaultSaved?.call();
      }
    } catch (error) {
      debugPrint('Failed to load cycle date rules: $error');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not load cycle date rules. Please retry.'),
        ),
      );
    }
  }

  Future<void> _openPlannerSettings(BuildContext context) async {
    final ownsStore = taskStore == null;
    final store = taskStore ?? TaskStore();
    try {
      final settings = await store.loadPlannerSettings();
      if (!context.mounted) {
        if (ownsStore) await store.close();
        return;
      }
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => PlannerSettingsPage(
            store: store,
            initialSettings: settings,
            ownsStore: ownsStore,
          ),
        ),
      );
      if (saved == true) {
        onGridSaved?.call();
      }
    } catch (error) {
      if (ownsStore) {
        await store.close();
      }
      debugPrint('Failed to load planner settings: $error');
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not load planner settings. Please retry.'),
        ),
      );
    }
  }

  void _openCalendarSyncSettings(BuildContext context) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CalendarSyncSettingsPage(
          service: calendarSyncService ?? GoogleCalendarSyncService(),
        ),
      ),
    );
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
          _sectionHeader(context, 'Appearance'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: ValueListenableBuilder<ThemeMode>(
              valueListenable: appThemeMode,
              builder: (context, mode, _) => SegmentedButton<ThemeMode>(
                key: const Key('settings-theme-mode'),
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text('Light'),
                    icon: Icon(Icons.light_mode_outlined),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text('Dark'),
                    icon: Icon(Icons.dark_mode_outlined),
                  ),
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text('Device'),
                    icon: Icon(Icons.brightness_auto_outlined),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (selection) =>
                    setAppThemeMode(selection.first),
              ),
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: appDynamicColor,
            builder: (context, enabled, _) => SwitchListTile(
              key: const Key('settings-dynamic-color'),
              title: const Text('Use wallpaper colors'),
              subtitle: const Text(
                'Material You palette on supported devices',
              ),
              value: enabled,
              onChanged: setAppDynamicColor,
            ),
          ),
          _sectionHeader(context, 'Vault'),
          ListTile(
            key: const Key('settings-vault-cycle'),
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('Cycle & fixed commitments'),
            subtitle: const Text(
              'Starting funds, fixed bills, and Cycle 1 Jago pockets',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openCycleSettings(context),
          ),
          ListTile(
            key: const Key('settings-vault-dates'),
            leading: const Icon(Icons.date_range_outlined),
            title: const Text('Cycle dates & H-1 rules'),
            subtitle: const Text('Semi-monthly payout day and H-1 dinner rule'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openCycleDatesSettings(context),
          ),
          _sectionHeader(context, 'Grid'),
          ListTile(
            key: const Key('settings-grid-calendar-sync'),
            leading: const Icon(Icons.calendar_month_outlined),
            title: const Text('Google Calendar sync'),
            subtitle: const Text(
              'Main Schedule, College | Main, College | Sides, Research',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openCalendarSyncSettings(context),
          ),
          ListTile(
            key: const Key('settings-grid-planner'),
            enabled: true,
            leading: const Icon(Icons.schedule_outlined),
            title: const Text('Work hours & late-night mode'),
            subtitle: const Text(
              'Day start, short breaks, and past-midnight focus blocks',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _openPlannerSettings(context),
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
    this.initialCycle2PayoutDay = 14,
    this.initialH1RuleEnabled = true,
    this.initialCommitments = const [],
    this.budgetCategories = const [],
    this.totalSpent = 0,
    this.activeCycleNumber = 1,
  });

  final CycleStore store;
  final int? initialFunds;
  final int? initialDefaultFunds;
  final int initialCycle2PayoutDay;
  final bool initialH1RuleEnabled;
  final List<Commitment> initialCommitments;
  final List<BudgetCategory> budgetCategories;
  final int totalSpent;
  final int activeCycleNumber;

  @override
  State<CycleSettingsPage> createState() => _CycleSettingsPageState();
}

class _CycleSettingsPageState extends State<CycleSettingsPage> {
  late final TextEditingController _defaultFundsController;
  late final TextEditingController _cycleFundsController;
  late List<_CommitmentInput> _commitments;
  late List<_CommitmentInput> _jagoPockets;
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
        .where((entry) => entry.kind == CommitmentKind.fixedCommitment)
        .map(
          (entry) => _CommitmentInput(
            category: entry.category,
            amount: formatRupiah(entry.amount),
            cycle: entry.cycle,
            startsNextCycle: entry.startsNextCycle,
            remainingCycles: entry.remainingCycles,
          ),
        )
        .toList();
    _jagoPockets = widget.initialCommitments
        .where((entry) => entry.kind == CommitmentKind.jagoPocket)
        .map(
          (entry) => _CommitmentInput(
            category: entry.category,
            amount: formatRupiah(entry.amount),
            cycle: CommitmentCycle.cycle1,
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

  Iterable<_CommitmentInput> get _activeEntries sync* {
    for (final entry in _commitments) {
      if (entry.startsNextCycle) continue;
      final applies = switch (entry.cycle) {
        CommitmentCycle.everyCycle => true,
        CommitmentCycle.cycle1 => widget.activeCycleNumber == 1,
        CommitmentCycle.cycle2 => widget.activeCycleNumber == 2,
      };
      if (applies) yield entry;
    }
    if (widget.activeCycleNumber == 1) {
      yield* _jagoPockets;
    }
  }

  int? get _reservedTotal => sumRupiah(
    _activeEntries.map((entry) => parseRupiah(entry.amountController.text)),
  );

  int? get _availableToPlan => availableRupiah(
    _cycleFunds,
    _activeEntries.map((entry) => parseRupiah(entry.amountController.text)),
  );

  bool _hasValidEntries(List<_CommitmentInput> entries) {
    return entries.every(
      (entry) =>
          entry.categoryController.text.trim().isNotEmpty &&
          parseRupiah(entry.amountController.text) != null,
    );
  }

  bool get _hasValidCommitments =>
      _hasValidEntries(_commitments) && _hasValidEntries(_jagoPockets);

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

  void _addJagoPocket() {
    setState(() {
      _jagoPockets.add(
        _CommitmentInput(
          category: '',
          amount: '',
          cycle: CommitmentCycle.cycle1,
        ),
      );
      _saveError = null;
    });
  }

  void _removeJagoPocket(_CommitmentInput entry) {
    setState(() {
      _jagoPockets.remove(entry);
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
      final combinedCommitments = [
        for (final entry in _commitments)
          Commitment(
            category: entry.categoryController.text.trim(),
            amount: parseRupiah(entry.amountController.text)!,
            kind: CommitmentKind.fixedCommitment,
            cycle: entry.cycle,
            startsNextCycle: entry.startsNextCycle,
            remainingCycles: entry.remainingCycles,
          ),
        for (final entry in _jagoPockets)
          Commitment(
            category: entry.categoryController.text.trim(),
            amount: parseRupiah(entry.amountController.text)!,
            kind: CommitmentKind.jagoPocket,
            cycle: CommitmentCycle.cycle1,
          ),
      ];
      final saved = await widget.store.save(
        CycleData(
          funds: funds,
          defaultFunds: _defaultFunds,
          cycle2PayoutDay: widget.initialCycle2PayoutDay,
          h1RuleEnabled: widget.initialH1RuleEnabled,
          commitments: combinedCommitments,
          budgetCategories: widget.budgetCategories,
        ),
        activeCycleNumber: widget.activeCycleNumber,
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
    for (final entry in _jagoPockets) {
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
          const Divider(height: 24),
          Text(
            'Jago pockets (Cycle 1)',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 2),
          Text(
            'Monthly savings & emergency set-asides — deducted in Cycle 1 only.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (widget.activeCycleNumber != 1) ...[
            const SizedBox(height: 2),
            Text(
              'Cycle 2 active — Jago pockets apply on Cycle 1.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.primary),
            ),
          ],
          const SizedBox(height: 4),
          if (_jagoPockets.isEmpty)
            const Text('No Jago pockets yet.')
          else
            for (var index = 0; index < _jagoPockets.length; index++)
              _buildReserveRow(
                entry: _jagoPockets[index],
                categoryKey: Key('jago-pocket-category-$index'),
                amountKey: Key('jago-pocket-amount-$index'),
                labelText: 'Pocket',
                hintText: 'e.g. Monthly saving',
                emptyCategoryError: 'Enter a pocket name.',
                removeTooltip: 'Remove Jago pocket',
                onRemove: () => _removeJagoPocket(_jagoPockets[index]),
                appliesThisCycle: widget.activeCycleNumber == 1,
                funds: cycleFunds,
                reservedTotal: reservedTotal,
              ),
          TextButton.icon(
            key: const Key('add-jago-pocket'),
            onPressed: _addJagoPocket,
            icon: const Icon(Icons.add),
            label: const Text('Add Jago pocket'),
          ),
          if (reserveExceedsFunds)
            Text(
              'Commitments cannot exceed cycle funds.',
              style: TextStyle(color: errorColor),
            ),
          const SizedBox(height: 16),
          Text('Available to plan (Cycle ${widget.activeCycleNumber})'),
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
    final appliesThisCycle =
        !entry.startsNextCycle &&
        switch (entry.cycle) {
          CommitmentCycle.everyCycle => true,
          CommitmentCycle.cycle1 => widget.activeCycleNumber == 1,
          CommitmentCycle.cycle2 => widget.activeCycleNumber == 2,
        };
    final repeatCount = entry.remainingCycles;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildReserveRow(
          entry: entry,
          categoryKey: Key('commitment-category-$index'),
          amountKey: Key('commitment-amount-$index'),
          labelText: 'Commitment',
          emptyCategoryError: 'Enter a commitment.',
          removeTooltip: 'Remove commitment',
          onRemove: () => _removeCommitment(entry),
          appliesThisCycle: appliesThisCycle,
          funds: funds,
          reservedTotal: reservedTotal,
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final cycleOption in CommitmentCycle.values)
              ChoiceChip(
                key: Key('commitment-cycle-$index-${cycleOption.name}'),
                label: Text(_cycleLabel(cycleOption)),
                visualDensity: VisualDensity.compact,
                selected: entry.cycle == cycleOption,
                onSelected: (_) {
                  setState(() {
                    entry.cycle = cycleOption;
                    _saveError = null;
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              key: Key('commitment-next-cycle-$index'),
              label: const Text('Next cycle'),
              visualDensity: VisualDensity.compact,
              selected: entry.startsNextCycle,
              onSelected: (selected) {
                setState(() {
                  entry.startsNextCycle = selected;
                  _saveError = null;
                });
              },
            ),
            ChoiceChip(
              key: Key('commitment-repeat-$index-recurring'),
              label: const Text('Recurring'),
              visualDensity: VisualDensity.compact,
              selected: repeatCount == null,
              onSelected: (_) {
                setState(() {
                  entry.remainingCycles = null;
                  _saveError = null;
                });
              },
            ),
            ChoiceChip(
              key: Key('commitment-repeat-$index-once'),
              label: const Text('Once'),
              visualDensity: VisualDensity.compact,
              selected: repeatCount == 1,
              onSelected: (_) {
                setState(() {
                  entry.remainingCycles = 1;
                  _saveError = null;
                });
              },
            ),
            ChoiceChip(
              key: Key('commitment-repeat-$index-custom'),
              label: Text(
                repeatCount != null && repeatCount >= 2
                    ? '$repeatCount×'
                    : 'N cycles',
              ),
              visualDensity: VisualDensity.compact,
              selected: repeatCount != null && repeatCount >= 2,
              onSelected: (_) {
                setState(() {
                  entry.remainingCycles =
                      repeatCount != null && repeatCount >= 2 ? repeatCount : 2;
                  _saveError = null;
                });
              },
            ),
            if (repeatCount != null && repeatCount >= 2) ...[
              IconButton(
                key: Key('commitment-repeat-dec-$index'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.remove, size: 18),
                tooltip: 'Fewer cycles',
                onPressed: repeatCount <= 2
                    ? null
                    : () => setState(() => entry.remainingCycles = repeatCount - 1),
              ),
              IconButton(
                key: Key('commitment-repeat-inc-$index'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.add, size: 18),
                tooltip: 'More cycles',
                onPressed: () =>
                    setState(() => entry.remainingCycles = repeatCount + 1),
              ),
            ],
          ],
        ),
        if (entry.startsNextCycle)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              "Starts next cycle — won't deduct now.",
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildReserveRow({
    required _CommitmentInput entry,
    required Key categoryKey,
    required Key amountKey,
    required String labelText,
    String? hintText,
    required String emptyCategoryError,
    required String removeTooltip,
    required VoidCallback onRemove,
    required bool appliesThisCycle,
    required int? funds,
    required int? reservedTotal,
  }) {
    final category = entry.categoryController.text.trim();
    final amountInput = entry.amountController.text;
    final amount = parseRupiah(amountInput);
    final invalidAmount = amountInput.trim().isNotEmpty && amount == null;
    final invalidCategory = _submitted && category.isEmpty;
    final invalidEmptyAmount = _submitted && amountInput.trim().isEmpty;
    final exceedsFunds =
        appliesThisCycle &&
        funds != null &&
        reservedTotal != null &&
        reservedTotal > funds;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: TextField(
              key: categoryKey,
              controller: entry.categoryController,
              onChanged: (_) => _onChanged(),
              decoration: InputDecoration(
                labelText: labelText,
                hintText: hintText,
                errorText: invalidCategory ? emptyCategoryError : null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextField(
              key: amountKey,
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
            tooltip: removeTooltip,
            onPressed: onRemove,
            icon: const Icon(Icons.remove_circle_outline),
          ),
        ],
      ),
    );
  }

  String _cycleLabel(CommitmentCycle cycle) {
    return switch (cycle) {
      CommitmentCycle.everyCycle => 'Every cycle',
      CommitmentCycle.cycle1 => 'Cycle 1',
      CommitmentCycle.cycle2 => 'Cycle 2',
    };
  }
}

class CycleDatesSettingsPage extends StatefulWidget {
  const CycleDatesSettingsPage({
    super.key,
    required this.store,
    required this.initialCycle,
    this.clock,
  });

  final CycleStore store;
  final CycleData initialCycle;
  final DateTime Function()? clock;

  @override
  State<CycleDatesSettingsPage> createState() => _CycleDatesSettingsPageState();
}

class _CycleDatesSettingsPageState extends State<CycleDatesSettingsPage> {
  late final TextEditingController _payoutDayController;
  late bool _h1RuleEnabled;
  bool _isSaving = false;
  bool _submitted = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _payoutDayController = TextEditingController(
      text: widget.initialCycle.cycle2PayoutDay.toString(),
    );
    _h1RuleEnabled = widget.initialCycle.h1RuleEnabled;
  }

  int? get _parsedPayoutDay {
    final parsed = int.tryParse(_payoutDayController.text.trim());
    if (parsed == null || parsed < 2 || parsed > 27) return null;
    return parsed;
  }

  Future<void> _saveRules() async {
    setState(() {
      _submitted = true;
      _saveError = null;
    });
    final payoutDay = _parsedPayoutDay;
    if (payoutDay == null) return;
    if (widget.initialCycle.funds == null) {
      setState(
        () => _saveError =
            'Set up cycle funds in Cycle & fixed commitments first.',
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final saved = await widget.store.saveCycleRules(
        cycle2PayoutDay: payoutDay,
        h1RuleEnabled: _h1RuleEnabled,
      );
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (error) {
      debugPrint('Failed to save cycle date rules: $error');
      if (mounted) {
        setState(
          () => _saveError = 'Could not save your cycle rules. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  void dispose() {
    _payoutDayController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final payoutDay = _parsedPayoutDay;
    final previewStatus = computeCycleStatus(
      (widget.clock ?? DateTime.now)(),
      rules: CycleRules(
        cycle2PayoutDay: payoutDay ?? widget.initialCycle.cycle2PayoutDay,
        h1RuleEnabled: _h1RuleEnabled,
      ),
    );
    final errorColor = Theme.of(context).colorScheme.error;

    return Scaffold(
      appBar: AppBar(title: const Text('Cycle dates & H-1 rules')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            key: const Key('h1-rule-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('H-1 payout day rule'),
            subtitle: const Text(
              'Treat payout day (14th & month-end) as 1 dinner left, no extra Gojek',
            ),
            value: _h1RuleEnabled,
            onChanged: (value) {
              setState(() {
                _h1RuleEnabled = value;
                _saveError = null;
              });
            },
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('cycle2-payout-day'),
            controller: _payoutDayController,
            onChanged: (_) => setState(() => _saveError = null),
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Mid-month payout day (H-1)',
              helperText: 'Cycle 1 runs until this day; Cycle 2 runs to month-end (2–27)',
              errorText:
                  (_payoutDayController.text.trim().isNotEmpty &&
                          payoutDay == null) ||
                      (_submitted && payoutDay == null)
                  ? 'Enter a day between 2 and 27.'
                  : null,
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Preview today',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    previewStatus.isH1Day
                        ? 'Cycle ${previewStatus.cycleNumber} (H-1) · 1 dinner today · ${previewStatus.daysRemaining} ${previewStatus.daysRemaining == 1 ? 'day' : 'days'} to ${formatShortMonthDay(previewStatus.nextPayoutDate)}'
                        : 'Cycle ${previewStatus.cycleNumber} · ${previewStatus.daysRemaining} ${previewStatus.daysRemaining == 1 ? 'day' : 'days'} to ${formatShortMonthDay(previewStatus.nextPayoutDate)}',
                    key: const Key('cycle-dates-preview'),
                  ),
                ],
              ),
            ),
          ),
          if (_saveError != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_saveError!, style: TextStyle(color: errorColor)),
            ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('save-cycle-rules'),
              onPressed: _isSaving ? null : _saveRules,
              child: Text(_isSaving ? 'Saving...' : 'Save cycle rules'),
            ),
          ),
        ],
      ),
    );
  }
}

class PlannerSettingsPage extends StatefulWidget {
  const PlannerSettingsPage({
    super.key,
    required this.store,
    required this.initialSettings,
    this.ownsStore = false,
  });

  final TaskStore store;
  final PlannerSettings initialSettings;
  final bool ownsStore;

  @override
  State<PlannerSettingsPage> createState() => _PlannerSettingsPageState();
}

class _PlannerSettingsPageState extends State<PlannerSettingsPage> {
  late int _dayStartMinutes;
  late final TextEditingController _breakMinutesController;
  late bool _allowPastMidnight;
  bool _isSaving = false;
  bool _submitted = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _dayStartMinutes = widget.initialSettings.dayStartMinutes;
    _breakMinutesController = TextEditingController(
      text: widget.initialSettings.breakMinutes.toString(),
    );
    _allowPastMidnight = widget.initialSettings.allowPastMidnight;
  }

  @override
  void dispose() {
    _breakMinutesController.dispose();
    if (widget.ownsStore) {
      widget.store.close();
    }
    super.dispose();
  }

  int? get _parsedBreakMinutes {
    final parsed = int.tryParse(_breakMinutesController.text.trim());
    if (parsed == null || parsed < 0 || parsed > 60) return null;
    return parsed;
  }

  bool get _hasValidDayStart =>
      _dayStartMinutes >= 0 && _dayStartMinutes <= 1380;

  Future<void> _pickDayStart() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _dayStartMinutes ~/ 60,
        minute: _dayStartMinutes % 60,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dayStartMinutes = picked.hour * 60 + picked.minute;
      _saveError = null;
    });
  }

  Future<void> _saveSettings() async {
    setState(() {
      _submitted = true;
      _saveError = null;
    });
    final breakMinutes = _parsedBreakMinutes;
    if (breakMinutes == null || !_hasValidDayStart) return;

    setState(() => _isSaving = true);
    try {
      await widget.store.savePlannerSettings(
        PlannerSettings(
          dayStartMinutes: _dayStartMinutes,
          breakMinutes: breakMinutes,
          allowPastMidnight: _allowPastMidnight,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      debugPrint('Failed to save planner settings: $error');
      if (mounted) {
        setState(
          () => _saveError = 'Could not save planner settings. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final breakMinutes = _parsedBreakMinutes;
    final errorColor = Theme.of(context).colorScheme.error;

    return Scaffold(
      appBar: AppBar(title: const Text('Work hours & late-night mode')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Day start time',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Earliest hour to place flexible focus blocks (00:00–23:00)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                key: const Key('planner-day-start'),
                onPressed: _pickDayStart,
                icon: const Icon(Icons.schedule_outlined, size: 18),
                label: Text(formatMinutes24h(_dayStartMinutes)),
              ),
            ],
          ),
          if (!_hasValidDayStart)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Choose a start time between 00:00 and 23:00.',
                style: TextStyle(color: errorColor),
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('planner-break-minutes'),
            controller: _breakMinutesController,
            onChanged: (_) => setState(() => _saveError = null),
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Short break duration (minutes)',
              helperText: 'Buffer inserted between blocks (0–60)',
              errorText:
                  (_breakMinutesController.text.trim().isNotEmpty &&
                          breakMinutes == null) ||
                      (_submitted && breakMinutes == null)
                  ? 'Enter a break between 0 and 60 minutes.'
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            key: const Key('planner-past-midnight'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow past-midnight blocks'),
            subtitle: const Text(
              'Schedule overflow sessions after 00:00 when deadlines are tight',
            ),
            value: _allowPastMidnight,
            onChanged: (value) {
              setState(() {
                _allowPastMidnight = value;
                _saveError = null;
              });
            },
          ),
          if (_saveError != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_saveError!, style: TextStyle(color: errorColor)),
            ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('save-planner-settings'),
              onPressed: _isSaving ? null : _saveSettings,
              child: Text(_isSaving ? 'Saving...' : 'Save planner settings'),
            ),
          ),
        ],
      ),
    );
  }
}

class CalendarSyncSettingsPage extends StatefulWidget {
  const CalendarSyncSettingsPage({super.key, required this.service});

  final CalendarSyncService service;

  @override
  State<CalendarSyncSettingsPage> createState() =>
      _CalendarSyncSettingsPageState();
}

class _CalendarSyncSettingsPageState extends State<CalendarSyncSettingsPage> {
  CalendarSyncAccount? _account;
  Map<TaskCalendar, RemoteCalendar>? _matchedCalendars;
  bool _loadingAccount = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadAccount();
  }

  Future<void> _loadAccount() async {
    try {
      final account = await widget.service.currentAccount();
      if (!mounted) return;
      setState(() {
        _account = account;
        _loadingAccount = false;
      });
      if (account != null) {
        await _checkCalendars();
      }
    } catch (error) {
      debugPrint('Failed to load Google account: $error');
      if (!mounted) return;
      setState(() => _loadingAccount = false);
    }
  }

  Future<void> _connectAccount() async {
    setState(() => _busy = true);
    try {
      final account = await widget.service.signIn();
      if (!mounted) return;
      setState(() {
        _account = account;
        _matchedCalendars = null;
      });
      if (account != null) {
        await _checkCalendars();
      }
    } catch (error) {
      debugPrint('Google sign-in failed: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not connect Google account. Check Android OAuth setup or retry. ($error)',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnectAccount() async {
    setState(() => _busy = true);
    try {
      await widget.service.signOut();
      if (!mounted) return;
      setState(() {
        _account = null;
        _matchedCalendars = null;
      });
    } catch (error) {
      debugPrint('Google sign-out failed: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not sign out. Please retry.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _checkCalendars() async {
    setState(() => _busy = true);
    try {
      final found = await widget.service.fetchAllowedCalendars();
      if (!mounted) return;
      setState(() => _matchedCalendars = found);
    } catch (error) {
      debugPrint('Calendar check failed: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not check calendars: $error')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final account = _account;

    return Scaffold(
      appBar: AppBar(title: const Text('Google Calendar sync')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Account', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 6),
                if (_loadingAccount)
                  const Text('Checking Google sign-in...')
                else if (account == null)
                  const Text(
                    'Not connected. Sign in to push reviewed schedules to your 4 Grid calendars.',
                  )
                else
                  Text(
                    account.displayName != null &&
                            account.displayName!.isNotEmpty
                        ? '${account.displayName} (${account.email})'
                        : account.email,
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (account == null)
                      FilledButton.icon(
                        key: const Key('calendar-connect-account'),
                        onPressed: _busy || _loadingAccount
                            ? null
                            : _connectAccount,
                        icon: const Icon(Icons.login, size: 18),
                        label: const Text('Connect Google account'),
                      )
                    else ...[
                      OutlinedButton.icon(
                        key: const Key('calendar-check-list'),
                        onPressed: _busy ? null : _checkCalendars,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Check 4 calendars'),
                      ),
                      OutlinedButton(
                        key: const Key('calendar-sign-out'),
                        onPressed: _busy ? null : _disconnectAccount,
                        child: const Text('Sign out'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Allowed calendars',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(
            'Events are pushed only after review, with breaks excluded and location blank.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          for (final entry in allowedCalendarNames.entries) ...[
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: colors.outlineVariant),
              ),
              child: ListTile(
                leading: Icon(
                  _matchedCalendars == null
                      ? Icons.calendar_today_outlined
                      : _matchedCalendars!.containsKey(entry.key)
                      ? Icons.check_circle_outline
                      : Icons.error_outline,
                  color: _matchedCalendars == null
                      ? colors.onSurfaceVariant
                      : _matchedCalendars!.containsKey(entry.key)
                      ? colors.secondary
                      : colors.error,
                ),
                title: Text(entry.value),
                subtitle: Text(
                  _matchedCalendars == null
                      ? 'Tap "Check 4 calendars" after connecting'
                      : _matchedCalendars!.containsKey(entry.key)
                      ? 'Matched (${_matchedCalendars![entry.key]!.id})'
                      : 'Missing — create "${entry.value}" in Google Calendar',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CommitmentInput {
  _CommitmentInput({
    required String category,
    required String amount,
    this.cycle = CommitmentCycle.everyCycle,
    this.startsNextCycle = false,
    this.remainingCycles,
  }) : categoryController = TextEditingController(text: category),
       amountController = TextEditingController(text: amount);

  final TextEditingController categoryController;
  final TextEditingController amountController;
  CommitmentCycle cycle;
  bool startsNextCycle;
  int? remainingCycles;

  void dispose() {
    categoryController.dispose();
    amountController.dispose();
  }
}
