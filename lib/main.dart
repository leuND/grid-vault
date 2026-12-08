import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'calendar_sync.dart';
import 'cycle_dates.dart';
import 'cycle_store.dart';
import 'grid_dashboard.dart';
import 'money.dart';
import 'settings_page.dart';
import 'task_store.dart';
import 'vault_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([loadSavedThemeMode(), loadSavedDynamicColor()]);
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  static final ThemeData _lightTheme = buildStoicLightTheme();
  static final ThemeData _darkTheme = buildStoicDarkTheme();

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) => ValueListenableBuilder<bool>(
        valueListenable: appDynamicColor,
        builder: (context, useDynamic, _) => ValueListenableBuilder<ThemeMode>(
          valueListenable: appThemeMode,
          builder: (context, mode, _) => MaterialApp(
            title: 'Grid & Vault',
            theme: useDynamic && lightDynamic != null
                ? buildThemeFromScheme(lightDynamic)
                : _lightTheme,
            darkTheme: useDynamic && darkDynamic != null
                ? buildThemeFromScheme(darkDynamic)
                : _darkTheme,
            themeMode: mode,
            home: const MyHomePage(title: 'Grid & Vault'),
          ),
        ),
      ),
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({
    super.key,
    required this.title,
    this.cycleStore,
    this.taskStore,
    this.calendarSyncService,
  });

  final String title;
  final CycleStore? cycleStore;
  final TaskStore? taskStore;
  final CalendarSyncService? calendarSyncService;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  late final CycleStore _cycleStore;
  late final TaskStore _taskStore;
  late final CalendarSyncService _calendarSyncService;
  int _selectedIndex = 0;
  int _vaultReloadToken = 0;
  int _gridReloadToken = 0;
  int _gridAddTaskToken = 0;
  bool _isSheetOpen = false;

  @override
  void initState() {
    super.initState();
    _cycleStore = widget.cycleStore ?? CycleStore();
    _taskStore = widget.taskStore ?? TaskStore();
    _calendarSyncService =
        widget.calendarSyncService ?? GoogleCalendarSyncService();
  }

  @override
  void dispose() {
    if (widget.cycleStore == null) {
      _cycleStore.close();
    }
    if (widget.taskStore == null) {
      _taskStore.close();
    }
    super.dispose();
  }

  void _setSheetOpen(bool open) {
    if (mounted && _isSheetOpen != open) {
      setState(() => _isSheetOpen = open);
    }
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          cycleStore: _cycleStore,
          taskStore: _taskStore,
          calendarSyncService: _calendarSyncService,
          onVaultSaved: () {
            if (mounted) {
              setState(() => _vaultReloadToken++);
            }
          },
          onGridSaved: () {
            if (mounted) {
              setState(() => _gridReloadToken++);
            }
          },
        ),
      ),
    );
  }

  Future<void> _onFabPressed() async {
    if (_selectedIndex == 1) {
      setState(() => _gridAddTaskToken++);
      return;
    }
    final cycle = await _cycleStore.load();
    if (!mounted) return;
    _setSheetOpen(true);
    bool? saved;
    try {
      saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _QuickExpenseSheet(store: _cycleStore, cycle: cycle),
      );
    } finally {
      _setSheetOpen(false);
    }
    if (saved == true && mounted) {
      setState(() => _vaultReloadToken++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isGrid = _selectedIndex == 1;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AnimatedScale(
          scale: _isSheetOpen ? 0.94 : 1.0,
          alignment: Alignment.topCenter,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: IndexedStack(
            index: _selectedIndex,
            children: [
              VaultPage(
                store: _cycleStore,
                reloadToken: _vaultReloadToken,
                showInlineLogSpending: false,
                onOpenSettings: _openSettings,
              ),
              GridDashboard(
                store: _taskStore,
                reloadToken: _gridReloadToken,
                addTaskToken: _gridAddTaskToken,
                showAddTaskButton: false,
                onOpenSettings: _openSettings,
                onSheetVisibilityChanged: _setSheetOpen,
                calendarSyncService: _calendarSyncService,
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: isGrid ? colors.primary : colors.onSurface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('shell-morph-fab'),
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              HapticFeedback.selectionClick();
              _onFabPressed();
            },
            child: SizedBox(
              width: 52,
              height: 52,
              child: _MorphingPlusIcon(
                isGrid: isGrid,
                color: isGrid ? colors.onPrimary : colors.surface,
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: _StoicBottomBar(
        selectedIndex: _selectedIndex,
        onSelected: (index) {
          if (index != _selectedIndex) {
            HapticFeedback.selectionClick();
            setState(() => _selectedIndex = index);
          }
        },
      ),
    );
  }
}

class _StoicBottomBar extends StatelessWidget {
  const _StoicBottomBar({
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              _NavItem(
                label: 'Vault',
                selected: selectedIndex == 0,
                onTap: () => onSelected(0),
                iconBuilder: (color, selected) =>
                    _AnimatedWalletIcon(color: color, open: selected),
              ),
              _NavItem(
                label: 'Grid',
                selected: selectedIndex == 1,
                onTap: () => onSelected(1),
                iconBuilder: (color, selected) =>
                    _AnimatedGridIcon(color: color, active: selected),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AnimatedWalletIcon extends StatefulWidget {
  const _AnimatedWalletIcon({required this.color, required this.open});

  final Color color;
  final bool open;

  @override
  State<_AnimatedWalletIcon> createState() => _AnimatedWalletIconState();
}

class _AnimatedWalletIconState extends State<_AnimatedWalletIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 580),
  );

  @override
  void didUpdateWidget(covariant _AnimatedWalletIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.open && widget.open) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        // Open latch (0 -> 0.45) then snap closed (0.45 -> 1.0)
        final latchOpen = t <= 0.45
            ? Curves.easeOutCubic.transform(t / 0.45)
            : 1.0 - Curves.easeInOutCubic.transform((t - 0.45) / 0.55);
        return CustomPaint(
          size: const Size(22, 20),
          painter: _WalletLatchPainter(
            color: widget.color,
            selected: widget.open,
            latchOpen: latchOpen,
          ),
        );
      },
    );
  }
}

class _WalletLatchPainter extends CustomPainter {
  const _WalletLatchPainter({
    required this.color,
    required this.selected,
    required this.latchOpen,
  });

  final Color color;
  final bool selected;
  final double latchOpen;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(1.5, 3, size.width - 5, size.height - 5),
      const Radius.circular(4),
    );
    if (selected) {
      canvas.drawRRect(
        body,
        Paint()
          ..color = color.withValues(alpha: 0.16)
          ..style = PaintingStyle.fill,
      );
    }
    canvas.drawRRect(body, stroke);

    // Latch pulls right & rotates slightly open, then closes back flush
    final pivot = Offset(size.width - 4.5, size.height / 2 + 0.5);
    canvas.save();
    canvas.translate(pivot.dx + 2.2 * latchOpen, pivot.dy);
    canvas.rotate(-0.45 * latchOpen);
    final latchRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-4.5, -3.2, 7.2, 6.4),
      const Radius.circular(2.2),
    );
    canvas.drawRRect(
      latchRect,
      Paint()
        ..color = selected ? color : color.withValues(alpha: 0.15)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(latchRect, stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WalletLatchPainter oldDelegate) =>
      oldDelegate.latchOpen != latchOpen ||
      oldDelegate.selected != selected ||
      oldDelegate.color != color;
}

class _AnimatedGridIcon extends StatelessWidget {
  const _AnimatedGridIcon({required this.color, required this.active});

  final Color color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: active ? 1.0 : 0.0),
      duration: const Duration(milliseconds: 620),
      curve: Curves.easeInOutCubic,
      builder: (context, t, _) => CustomPaint(
        size: const Size(20, 20),
        painter: _GridSquaresPainter(color: color, progress: t),
      ),
    );
  }
}

class _GridSquaresPainter extends CustomPainter {
  const _GridSquaresPainter({required this.color, required this.progress});

  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    const gap = 3.0;
    final cell = (size.width - gap - 3.0) / 2;
    final positions = [
      Offset(1.5, 1.5),
      Offset(1.5 + cell + gap, 1.5),
      Offset(1.5, 1.5 + cell + gap),
      Offset(1.5 + cell + gap, 1.5 + cell + gap),
    ];

    // Stagger each square turning on & filling in sequentially
    for (var i = 0; i < 4; i++) {
      final start = i * 0.2;
      final localT = ((progress - start) / 0.4).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(localT);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(positions[i].dx, positions[i].dy, cell, cell),
        const Radius.circular(2.4),
      );
      if (eased > 0) {
        canvas.drawRRect(
          rect,
          Paint()
            ..color = color.withValues(alpha: eased)
            ..style = PaintingStyle.fill,
        );
      }
      canvas.drawRRect(rect, stroke);
    }
  }

  @override
  bool shouldRepaint(_GridSquaresPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.iconBuilder,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget Function(Color color, bool selected) iconBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = selected ? colors.onSurface : colors.onSurfaceVariant;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: selected ? 1.08 : 1.0,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutBack,
              child: iconBuilder(color, selected),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MorphingPlusIcon extends StatelessWidget {
  const _MorphingPlusIcon({required this.isGrid, required this.color});

  final bool isGrid;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Calendar frame morphs around the anchored `+` on Grid
        AnimatedOpacity(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          opacity: isGrid ? 1.0 : 0.0,
          child: AnimatedScale(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutBack,
            scale: isGrid ? 1.0 : 0.65,
            child: SizedBox(
              width: 24,
              height: 24,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 22,
                    height: 19,
                    margin: const EdgeInsets.only(top: 3),
                    decoration: BoxDecoration(
                      border: Border.all(color: color, width: 1.7),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 6,
                    child: Container(
                      width: 2,
                      height: 4,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    right: 6,
                    child: Container(
                      width: 2,
                      height: 4,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Anchored `+` stays stationary in the center across tabs
        AnimatedScale(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          scale: isGrid ? 0.65 : 1.0,
          child: Padding(
            padding: EdgeInsets.only(top: isGrid ? 3 : 0),
            child: Icon(Icons.add, size: 22, color: color),
          ),
        ),
      ],
    );
  }
}

class _QuickExpenseSheet extends StatefulWidget {
  const _QuickExpenseSheet({required this.store, required this.cycle});

  final CycleStore store;
  final CycleData cycle;

  @override
  State<_QuickExpenseSheet> createState() => _QuickExpenseSheetState();
}

class _QuickExpenseSheetState extends State<_QuickExpenseSheet> {
  final _amountController = TextEditingController();
  int? _selectedCategoryId;
  String? _selectedCommitment;
  bool _saving = false;
  String? _error;

  late final int _activeCycleNumber = computeCycleStatus(
    DateTime.now(),
    rules: CycleRules(
      cycle2PayoutDay: widget.cycle.cycle2PayoutDay,
      h1RuleEnabled: widget.cycle.h1RuleEnabled,
    ),
  ).cycleNumber;

  List<Commitment> get _activeCommitments => widget.cycle.commitments
      .where(
        (c) =>
            c.kind == CommitmentKind.fixedCommitment &&
            c.appliesToCycle(_activeCycleNumber),
      )
      .toList();

  int _commitmentSpent(String category) {
    final key = category.trim().toLowerCase();
    return widget.cycle.commitmentExpenses
        .where((e) => e.commitmentCategory.trim().toLowerCase() == key)
        .fold<int>(0, (sum, e) => sum + e.amount);
  }

  @override
  void initState() {
    super.initState();
    _selectedCategoryId = widget.cycle.budgetCategories.firstOrNull?.id;
    if (_selectedCategoryId == null) {
      _selectedCommitment = _activeCommitments.firstOrNull?.category;
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseRupiah(_amountController.text);
    if (amount == null || amount <= 0 ||
        (_selectedCategoryId == null && _selectedCommitment == null)) {
      setState(() => _error = 'Enter an amount and pick a category or commitment.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_selectedCommitment != null) {
        await widget.store.recordCommitmentExpense(
          commitmentCategory: _selectedCommitment!,
          amount: amount,
          spentOn: DateTime.now(),
          activeCycleNumber: _activeCycleNumber,
        );
      } else {
        await widget.store.recordExpense(
          categoryId: _selectedCategoryId!,
          amount: amount,
          spentOn: DateTime.now(),
          activeCycleNumber: _activeCycleNumber,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.toString().replaceFirst('Invalid argument(s): ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.cycle.budgetCategories
        .where((c) => c.id != null)
        .toList();
    final commitments = _activeCommitments;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Log expense', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            if (widget.cycle.funds == null ||
                (categories.isEmpty && commitments.isEmpty))
              const Text('Set up your cycle and categories first.')
            else ...[
              TextField(
                key: const Key('quick-expense-amount'),
                controller: _amountController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: false,
                  signed: false,
                ),
                inputFormatters: [RupiahInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Amount (Rp)',
                  hintText: '25.000',
                ),
              ),
              if (categories.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Categories',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final cat in categories)
                      ChoiceChip(
                        label: Text(cat.category),
                        selected:
                            _selectedCommitment == null &&
                            _selectedCategoryId == cat.id,
                        onSelected: (_) => setState(() {
                          _selectedCategoryId = cat.id;
                          _selectedCommitment = null;
                          _error = null;
                        }),
                      ),
                  ],
                ),
              ],
              if (commitments.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'Commitments (deducts from reserved envelope)',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final c in commitments)
                      ChoiceChip(
                        label: Text(
                          '${c.category} (${formatRupiah(c.amount - _commitmentSpent(c.category))} left)',
                        ),
                        selected: _selectedCommitment == c.category,
                        onSelected: (_) => setState(() {
                          _selectedCommitment = c.category;
                          _selectedCategoryId = null;
                          _error = null;
                        }),
                      ),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving...' : 'Save expense'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
