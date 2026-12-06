import 'package:grid_vault/day_planner.dart';
import 'package:grid_vault/task_store.dart';
import 'package:material_ui/material_ui.dart';

class GridDashboard extends StatefulWidget {
  const GridDashboard({super.key, this.store, this.reloadToken = 0});

  final TaskStore? store;
  final int reloadToken;

  @override
  State<GridDashboard> createState() => _GridDashboardState();
}

class _GridDashboardState extends State<GridDashboard> {
  late final TaskStore _store;
  late final bool _ownsStore;
  List<GridTask> _tasks = const [];
  PlannerSettings _plannerSettings = const PlannerSettings();
  late DateTime _selectedDate;
  int _weekOffset = 0;

  @override
  void initState() {
    super.initState();
    _ownsStore = widget.store == null;
    _store = widget.store ?? TaskStore();
    _selectedDate = _today();
    _loadTasks();
  }

  @override
  void didUpdateWidget(covariant GridDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadToken != widget.reloadToken) {
      _loadTasks();
    }
  }

  @override
  void dispose() {
    if (_ownsStore) {
      _store.close();
    }
    super.dispose();
  }

  DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime _mondayOfWeek(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    return DateTime(
      normalized.year,
      normalized.month,
      normalized.day - (normalized.weekday - 1),
    );
  }

  int _weekDifference(DateTime fromMonday, DateTime toMonday) {
    final fromUtc = DateTime.utc(
      fromMonday.year,
      fromMonday.month,
      fromMonday.day,
    );
    final toUtc = DateTime.utc(toMonday.year, toMonday.month, toMonday.day);
    return toUtc.difference(fromUtc).inDays ~/ 7;
  }

  Future<void> _loadTasks() async {
    try {
      final tasks = await _store.loadAll();
      final plannerSettings = await _store.loadPlannerSettings();
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _plannerSettings = plannerSettings;
      });
    } catch (error) {
      debugPrint('Failed to load tasks: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load tasks. Please retry.')),
      );
    }
  }

  List<GridTask> _tasksForDate(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    final matches = _tasks.where((task) => task.date == normalized).toList();
    matches.sort(_compareTasks);
    return matches;
  }

  Future<void> _openAddTaskSheet() async {
    final newTask = await showModalBottomSheet<GridTask>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _AddTaskSheet(initialDate: _selectedDate),
    );
    if (newTask == null) return;
    try {
      final saved = await _store.add(newTask);
      await _loadTasks();
      if (!mounted) return;
      final todayMonday = _mondayOfWeek(_today());
      final savedMonday = _mondayOfWeek(saved.date);
      setState(() {
        _selectedDate = saved.date;
        _weekOffset = _weekDifference(todayMonday, savedMonday);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved "${saved.title}" for ${_formatShortDate(saved.date)}',
          ),
        ),
      );
    } catch (error) {
      debugPrint('Failed to save task: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save task. Please retry.')),
      );
    }
  }

  Future<void> _editTask(GridTask task) async {
    final edited = await showModalBottomSheet<GridTask>(
      context: context,
      isScrollControlled: true,
      builder: (context) =>
          _AddTaskSheet(initialDate: task.date, initialTask: task),
    );
    if (edited == null) return;
    try {
      final saved = await _store.update(edited);
      await _loadTasks();
      if (!mounted) return;
      final todayMonday = _mondayOfWeek(_today());
      final savedMonday = _mondayOfWeek(saved.date);
      setState(() {
        _selectedDate = saved.date;
        _weekOffset = _weekDifference(todayMonday, savedMonday);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Updated "${saved.title}" for ${_formatShortDate(saved.date)}',
          ),
        ),
      );
    } catch (error) {
      debugPrint('Failed to update task: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update task. Please retry.')),
      );
    }
  }

  Future<void> _toggleDone(GridTask task, bool isDone) async {
    final id = task.id;
    if (id == null) return;
    try {
      await _store.setDone(id, isDone);
      await _loadTasks();
    } catch (error) {
      debugPrint('Failed to update task status: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update task. Please retry.')),
      );
    }
  }

  Future<void> _deleteTask(GridTask task) async {
    final id = task.id;
    if (id == null) return;
    try {
      await _store.delete(id);
      await _loadTasks();
    } catch (error) {
      debugPrint('Failed to delete task: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not delete task. Please retry.')),
      );
    }
  }

  void _openSchedulePage(DateTime date, bool isToday) {
    final dayTasks = _tasksForDate(date);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _FullDaySchedulePage(
          date: date,
          isToday: isToday,
          initialTasks: dayTasks,
          plannerSettings: _plannerSettings,
          onToggleDone: _toggleDone,
          onDelete: _deleteTask,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final today = _today();
    final todayTasks = _tasksForDate(today);
    final selectedTasks = _tasksForDate(_selectedDate);
    final upcomingTasks =
        _tasks.where((task) => task.date.isAfter(_selectedDate)).toList()
          ..sort((a, b) {
            final dateCompare = a.date.compareTo(b.date);
            if (dateCompare != 0) return dateCompare;
            return _compareTasks(a, b);
          });
    final isSelectedToday = _selectedDate == today;
    final todayMonday = _mondayOfWeek(today);
    final visibleMonday = DateTime(
      todayMonday.year,
      todayMonday.month,
      todayMonday.day + _weekOffset * 7,
    );
    final visibleSunday = DateTime(
      visibleMonday.year,
      visibleMonday.month,
      visibleMonday.day + 6,
    );
    final datesWithTasks = _tasks.map((task) => task.date).toSet();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Icon(Icons.grid_view_rounded, color: colors.primary),
            const SizedBox(width: 8),
            Text('Grid', style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
        const SizedBox(height: 20),
        _TodayPreview(
          colors: colors,
          tasks: todayTasks,
          onTap: () => _openSchedulePage(today, true),
        ),
        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Tasks', style: Theme.of(context).textTheme.titleLarge),
            if (!isSelectedToday)
              Text(
                _formatShortDate(_selectedDate),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
          ],
        ),
        const SizedBox(height: 12),
        _TaskEntryCard(colors: colors, onTap: _openAddTaskSheet),
        if (selectedTasks.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (var index = 0; index < selectedTasks.length; index++) ...[
            if (index > 0) const SizedBox(height: 8),
            _TaskListTile(
              task: selectedTasks[index],
              colors: colors,
              checkboxKey: Key('task-done-${selectedTasks[index].id}'),
              deleteKey: Key('task-delete-${selectedTasks[index].id}'),
              onToggleDone: (value) => _toggleDone(selectedTasks[index], value),
              onDelete: () => _deleteTask(selectedTasks[index]),
              onTap: () => _editTask(selectedTasks[index]),
            ),
          ],
        ] else if (!isSelectedToday) ...[
          const SizedBox(height: 12),
          Text(
            'No classes or tasks for ${_formatShortDate(_selectedDate)}.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
        if (upcomingTasks.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Upcoming',
            key: const Key('grid-upcoming-header'),
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          for (var index = 0; index < upcomingTasks.length; index++) ...[
            if (index > 0) const SizedBox(height: 8),
            _TaskListTile(
              task: upcomingTasks[index],
              colors: colors,
              showDate: true,
              checkboxKey: Key('upcoming-task-done-${upcomingTasks[index].id}'),
              deleteKey: Key('upcoming-task-delete-${upcomingTasks[index].id}'),
              onToggleDone: (value) => _toggleDone(upcomingTasks[index], value),
              onDelete: () => _deleteTask(upcomingTasks[index]),
              onTap: () => _editTask(upcomingTasks[index]),
            ),
          ],
        ],
        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Calendar', style: Theme.of(context).textTheme.titleLarge),
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: const Key('grid-prev-week'),
                    icon: const Icon(Icons.chevron_left),
                    tooltip: 'Previous week',
                    onPressed: () => setState(() => _weekOffset--),
                  ),
                  Flexible(
                    child: Text(
                      _weekOffset == 0
                          ? 'This week'
                          : '${_formatMonthDay(visibleMonday)} – ${_formatMonthDay(visibleSunday)}',
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  IconButton(
                    key: const Key('grid-next-week'),
                    icon: const Icon(Icons.chevron_right),
                    tooltip: 'Next week',
                    onPressed: () => setState(() => _weekOffset++),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _WeekPreview(
          colors: colors,
          today: today,
          monday: visibleMonday,
          selectedDate: _selectedDate,
          datesWithTasks: datesWithTasks,
          onSelectDate: (date) {
            setState(() {
              _selectedDate = date;
            });
          },
        ),
      ],
    );
  }
}

class _TodayPreview extends StatelessWidget {
  const _TodayPreview({
    required this.colors,
    required this.tasks,
    required this.onTap,
  });

  final ColorScheme colors;
  final List<GridTask> tasks;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final previewTasks = tasks.take(3).toList();
    final remainingCount = tasks.length - previewTasks.length;

    return Semantics(
      key: const Key('grid-today-preview'),
      button: true,
      label: "Open today's full schedule",
      child: Material(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Today',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    Icon(Icons.calendar_today_outlined, color: colors.primary),
                  ],
                ),
                const SizedBox(height: 24),
                if (previewTasks.isEmpty)
                  Text(
                    'No classes or tasks scheduled.',
                    style: Theme.of(context).textTheme.bodyLarge,
                  )
                else ...[
                  for (var index = 0; index < previewTasks.length; index++) ...[
                    if (index > 0) const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            previewTasks[index].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyLarge
                                ?.copyWith(
                                  decoration: previewTasks[index].isDone
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          _formatPreviewMeta(previewTasks[index]),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colors.onPrimaryContainer),
                        ),
                      ],
                    ),
                  ],
                  if (remainingCount > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      '+$remainingCount more',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
                const SizedBox(height: 20),
                Row(
                  children: [
                    Text(
                      'Open full schedule',
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: colors.primary),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.arrow_forward, size: 18, color: colors.primary),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FullDaySchedulePage extends StatefulWidget {
  const _FullDaySchedulePage({
    required this.date,
    required this.isToday,
    required this.initialTasks,
    required this.plannerSettings,
    required this.onToggleDone,
    required this.onDelete,
  });

  final DateTime date;
  final bool isToday;
  final List<GridTask> initialTasks;
  final PlannerSettings plannerSettings;
  final Future<void> Function(GridTask task, bool isDone) onToggleDone;
  final Future<void> Function(GridTask task) onDelete;

  @override
  State<_FullDaySchedulePage> createState() => _FullDaySchedulePageState();
}

class _FullDaySchedulePageState extends State<_FullDaySchedulePage> {
  late List<GridTask> _tasks;

  @override
  void initState() {
    super.initState();
    _tasks = List.of(widget.initialTasks);
  }

  Future<void> _handleToggle(GridTask task, bool isDone) async {
    setState(() {
      _tasks = [
        for (final item in _tasks)
          if (item.id == task.id) item.copyWith(isDone: isDone) else item,
      ];
    });
    await widget.onToggleDone(task, isDone);
  }

  Future<void> _handleDelete(GridTask task) async {
    setState(() {
      _tasks = _tasks.where((item) => item.id != task.id).toList();
    });
    await widget.onDelete(task);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = widget.isToday
        ? "Today's schedule"
        : '${_formatShortDate(widget.date)} schedule';
    final plan = _tasks.isEmpty
        ? null
        : buildDayPlan(_tasks, settings: widget.plannerSettings);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: plan == null
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Nothing on your schedule yet.'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                for (var index = 0; index < plan.blocks.length; index++) ...[
                  if (index > 0) const SizedBox(height: 8),
                  _buildBlock(context, colors, plan.blocks[index]),
                ],
                if (plan.unscheduled.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Text(
                    'Could not fit before midnight',
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  for (
                    var index = 0;
                    index < plan.unscheduled.length;
                    index++
                  ) ...[
                    if (index > 0) const SizedBox(height: 8),
                    _TaskListTile(
                      task: plan.unscheduled[index],
                      colors: colors,
                      checkboxKey: Key(
                        'schedule-task-done-${plan.unscheduled[index].id}',
                      ),
                      deleteKey: Key(
                        'schedule-task-delete-${plan.unscheduled[index].id}',
                      ),
                      onToggleDone: (value) =>
                          _handleToggle(plan.unscheduled[index], value),
                      onDelete: () => _handleDelete(plan.unscheduled[index]),
                    ),
                  ],
                ],
              ],
            ),
    );
  }

  Widget _buildBlock(
    BuildContext context,
    ColorScheme colors,
    ScheduleBlock block,
  ) {
    final timeRange = formatTimeRange(block.startMinutes, block.endMinutes);
    if (block.kind == ScheduleBlockKind.breakBlock) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Icon(
              Icons.coffee_outlined,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Text(
              timeRange,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                block.title,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
    }

    final task = block.task!;
    final isFixed = block.kind == ScheduleBlockKind.fixedClass;
    final subtitle = isFixed
        ? 'Fixed class · ${task.durationMinutes}m'
        : 'Focus session · ${task.durationMinutes}m';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Checkbox(
            key: Key('schedule-task-done-${task.id}'),
            value: task.isDone,
            onChanged: (value) => _handleToggle(task, value ?? false),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  timeRange,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: isFixed ? colors.primary : colors.secondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  task.title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    decoration: task.isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          IconButton(
            key: Key('schedule-task-delete-${task.id}'),
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete task',
            onPressed: () => _handleDelete(task),
          ),
        ],
      ),
    );
  }
}

class _TaskEntryCard extends StatelessWidget {
  const _TaskEntryCard({required this.colors, required this.onTap});

  final ColorScheme colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const Key('grid-add-task'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(Icons.add_circle_outline, color: colors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add a task',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Add a fixed class or flexible task.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaskListTile extends StatelessWidget {
  const _TaskListTile({
    required this.task,
    required this.colors,
    required this.checkboxKey,
    required this.deleteKey,
    required this.onToggleDone,
    required this.onDelete,
    this.showDate = false,
    this.onTap,
  });

  final GridTask task;
  final ColorScheme colors;
  final Key checkboxKey;
  final Key deleteKey;
  final ValueChanged<bool> onToggleDone;
  final VoidCallback onDelete;
  final bool showDate;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Checkbox(
            key: checkboxKey,
            value: task.isDone,
            onChanged: (value) => onToggleDone(value ?? false),
          ),
          Expanded(
            child: InkWell(
              key: Key('task-edit-${task.id}'),
              borderRadius: BorderRadius.circular(8),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        decoration: task.isDone
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatDetailMeta(task, showDate: showDate),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            key: deleteKey,
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete task',
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _AddTaskSheet extends StatefulWidget {
  const _AddTaskSheet({required this.initialDate, this.initialTask});
  final DateTime initialDate;
  final GridTask? initialTask;

  @override
  State<_AddTaskSheet> createState() => _AddTaskSheetState();
}

class _AddTaskSheetState extends State<_AddTaskSheet> {
  final _titleController = TextEditingController();
  final _durationController = TextEditingController(text: '60');
  TaskKind _kind = TaskKind.flexibleTask;
  late DateTime _date;
  TimeOfDay _startTime = const TimeOfDay(hour: 9, minute: 0);
  TaskCalendar _calendar = TaskCalendar.collegeMain;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _date = widget.initialDate;
    final existing = widget.initialTask;
    if (existing != null) {
      _titleController.text = existing.title;
      _durationController.text = existing.durationMinutes.toString();
      _kind = existing.kind;
      _date = existing.date;
      _calendar = existing.calendar;
      if (existing.startMinutes != null) {
        _startTime = TimeOfDay(
          hour: existing.startMinutes! ~/ 60,
          minute: existing.startMinutes! % 60,
        );
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = DateTime(picked.year, picked.month, picked.day);
    });
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _startTime,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _startTime = picked;
    });
  }

  void _submit() {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() {
        _errorText = 'Enter a title.';
      });
      return;
    }

    final duration = int.tryParse(_durationController.text.trim());
    if (duration == null || duration <= 0) {
      setState(() {
        _errorText = 'Enter a positive duration in minutes.';
      });
      return;
    }

    Navigator.of(context).pop(
      GridTask(
        title: title,
        kind: _kind,
        date: _date,
        startMinutes: _kind == TaskKind.fixedClass
            ? _startTime.hour * 60 + _startTime.minute
            : null,
        durationMinutes: duration,
        id: widget.initialTask?.id,
        isDone: widget.initialTask?.isDone ?? false,
        calendar: _calendar,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, bottomInset + 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.initialTask == null ? 'Add a task' : 'Edit task',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('task-title-input'),
                controller: _titleController,
                autofocus: true,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<TaskKind>(
                  segments: const [
                    ButtonSegment(
                      value: TaskKind.fixedClass,
                      label: Text('Fixed class'),
                    ),
                    ButtonSegment(
                      value: TaskKind.flexibleTask,
                      label: Text('Flexible task'),
                    ),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (selection) {
                    setState(() {
                      _kind = selection.first;
                    });
                  },
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today_outlined, size: 18),
                      label: Text(_formatShortDate(_date)),
                    ),
                  ),
                  if (_kind == TaskKind.fixedClass) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('task-start-time-button'),
                        onPressed: _pickStartTime,
                        icon: const Icon(Icons.schedule_outlined, size: 18),
                        label: Text(
                          formatMinutes24h(
                            _startTime.hour * 60 + _startTime.minute,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('task-duration-input'),
                controller: _durationController,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Duration (minutes)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final minutes in [30, 60, 90, 120])
                    ChoiceChip(
                      label: Text('${minutes}m'),
                      selected: _durationController.text.trim() == '$minutes',
                      onSelected: (_) {
                        setState(() {
                          _durationController.text = '$minutes';
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<TaskCalendar>(
                key: const Key('task-calendar-dropdown'),
                initialValue: _calendar,
                decoration: const InputDecoration(
                  labelText: 'Calendar',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final calendar in TaskCalendar.values)
                    DropdownMenuItem(
                      value: calendar,
                      child: Text(_formatCalendarLabel(calendar)),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _calendar = value;
                  });
                },
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorText!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('save-task-button'),
                  onPressed: _submit,
                  child: const Text('Save'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WeekPreview extends StatelessWidget {
  const _WeekPreview({
    required this.colors,
    required this.today,
    required this.monday,
    required this.selectedDate,
    required this.datesWithTasks,
    required this.onSelectDate,
  });

  final ColorScheme colors;
  final DateTime today;
  final DateTime monday;
  final DateTime selectedDate;
  final Set<DateTime> datesWithTasks;
  final ValueChanged<DateTime> onSelectDate;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('grid-calendar-preview'),
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      decoration: BoxDecoration(
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          for (var index = 0; index < _weekdayNames.length; index++)
            Expanded(
              child: Builder(
                builder: (context) {
                  final date = DateTime(
                    monday.year,
                    monday.month,
                    monday.day + index,
                  );
                  return _DayPreview(
                    label: _weekdayNames[index],
                    date: date,
                    isToday: date == today,
                    isSelected: date == selectedDate,
                    hasTasks: datesWithTasks.contains(date),
                    colors: colors,
                    onTap: () => onSelectDate(date),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _DayPreview extends StatelessWidget {
  const _DayPreview({
    required this.label,
    required this.date,
    required this.isToday,
    required this.isSelected,
    required this.hasTasks,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final DateTime date;
  final bool isToday;
  final bool isSelected;
  final bool hasTasks;
  final ColorScheme colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label, ${date.day}',
      selected: isSelected,
      button: true,
      child: ExcludeSemantics(
        child: InkWell(
          key: Key('grid-day-${date.day}'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                Text(label, style: Theme.of(context).textTheme.labelSmall),
                const SizedBox(height: 8),
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected ? colors.primary : null,
                    border: !isSelected && isToday
                        ? Border.all(color: colors.primary, width: 1.5)
                        : null,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${date.day}',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: isSelected
                          ? colors.onPrimary
                          : (isToday ? colors.primary : null),
                      fontWeight: (isSelected || isToday)
                          ? FontWeight.w600
                          : null,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                hasTasks
                    ? Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: colors.secondary,
                          shape: BoxShape.circle,
                        ),
                      )
                    : const SizedBox(width: 5, height: 5),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

int _compareTasks(GridTask a, GridTask b) {
  if (a.kind != b.kind) {
    return a.kind == TaskKind.fixedClass ? -1 : 1;
  }
  if (a.kind == TaskKind.fixedClass) {
    final startCompare = (a.startMinutes ?? 0).compareTo(b.startMinutes ?? 0);
    if (startCompare != 0) return startCompare;
  }
  return (a.id ?? 0).compareTo(b.id ?? 0);
}

String _formatPreviewMeta(GridTask task) {
  if (task.kind == TaskKind.fixedClass) {
    return '${formatMinutes24h(task.startMinutes ?? 0)} · ${task.durationMinutes}m';
  }
  return '${task.durationMinutes}m';
}

const _weekdayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _formatDetailMeta(GridTask task, {bool showDate = false}) {
  final detail = task.kind == TaskKind.fixedClass
      ? 'Fixed class · ${formatMinutes24h(task.startMinutes ?? 0)} · ${task.durationMinutes}m'
      : 'Flexible task · ${task.durationMinutes}m';
  if (!showDate) return detail;
  return '${_formatShortDate(task.date)} · $detail';
}

String _formatMonthDay(DateTime date) {
  return '${_monthNames[date.month - 1]} ${date.day}';
}

String _formatShortDate(DateTime date) {
  return '${_weekdayNames[date.weekday - 1]}, ${_formatMonthDay(date)}';
}

String _formatCalendarLabel(TaskCalendar calendar) => switch (calendar) {
  TaskCalendar.mainSchedule => 'Main Schedule',
  TaskCalendar.collegeMain => 'College | Main',
  TaskCalendar.collegeSides => 'College | Sides',
  TaskCalendar.research => 'Research',
};
