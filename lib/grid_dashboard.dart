import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:grid_vault/app_theme.dart';
import 'package:grid_vault/calendar_sync.dart';
import 'package:grid_vault/day_planner.dart';
import 'package:grid_vault/stoic_widgets.dart';
import 'package:grid_vault/task_parser.dart';
import 'package:grid_vault/task_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

Color _calendarAccentColor(TaskCalendar calendar) {
  return switch (calendar) {
    TaskCalendar.collegeMain => LabBenchColors.fieldOlive,
    TaskCalendar.research => LabBenchColors.finBlue,
    TaskCalendar.collegeSides => LabBenchColors.copperTrace,
    TaskCalendar.mainSchedule => LabBenchColors.steelGrey,
  };
}

class GridDashboard extends StatefulWidget {
  const GridDashboard({
    super.key,
    this.store,
    this.reloadToken = 0,
    this.addTaskToken = 0,
    this.showAddTaskButton = true,
    this.onOpenSettings,
    this.onSheetVisibilityChanged,
    this.calendarSyncService,
  });

  final TaskStore? store;
  final int reloadToken;
  final int addTaskToken;
  final bool showAddTaskButton;
  final VoidCallback? onOpenSettings;
  final ValueChanged<bool>? onSheetVisibilityChanged;
  final CalendarSyncService? calendarSyncService;

  @override
  State<GridDashboard> createState() => _GridDashboardState();
}

class _GridDashboardState extends State<GridDashboard> {
  late final TaskStore _store;
  late final bool _ownsStore;
  late final CalendarSyncService _calendarSyncService;
  List<GridTask> _tasks = const [];
  List<RemoteCalendarEvent> _remoteEvents = const [];
  bool _syncingCalendar = false;
  PlannerSettings _plannerSettings = const PlannerSettings();
  late DateTime _selectedDate;
  int _weekOffset = 0;

  @override
  void initState() {
    super.initState();
    _ownsStore = widget.store == null;
    _store = widget.store ?? TaskStore();
    _calendarSyncService =
        widget.calendarSyncService ?? GoogleCalendarSyncService();
    _selectedDate = _today();
    _loadTasks();
    _restoreAndSilentSyncCalendar();
  }

  Future<File> _remoteCacheFile() async =>
      File(p.join(await getDatabasesPath(), 'remote_events_cache.json'));

  Future<void> _saveCachedRemoteEvents(List<RemoteCalendarEvent> events) async {
    if (_calendarSyncService is! GoogleCalendarSyncService) return;
    try {
      final payload = events
          .map(
            (e) => {
              'eventId': e.eventId,
              'calendarId': e.calendarId,
              'calendar': e.calendar.name,
              'title': e.title,
              'start': e.start.toIso8601String(),
              'end': e.end.toIso8601String(),
              'isAllDay': e.isAllDay,
              'updatedAt': e.updatedAt?.toIso8601String(),
            },
          )
          .toList();
      final file = await _remoteCacheFile();
      await file.writeAsString(jsonEncode(payload));
    } catch (_) {}
  }

  Future<void> _restoreAndSilentSyncCalendar() async {
    if (_calendarSyncService is! GoogleCalendarSyncService) return;
    // 1. Show cached calendar events immediately on cold launch.
    try {
      final file = await _remoteCacheFile();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString()) as List<dynamic>;
        final cached = decoded.map((raw) {
          final map = raw as Map<String, dynamic>;
          final calName = map['calendar'] as String?;
          final cal = TaskCalendar.values.firstWhere(
            (v) => v.name == calName,
            orElse: () => TaskCalendar.mainSchedule,
          );
          return RemoteCalendarEvent(
            eventId: map['eventId'] as String,
            calendarId: map['calendarId'] as String,
            calendar: cal,
            title: map['title'] as String,
            start: DateTime.parse(map['start'] as String),
            end: DateTime.parse(map['end'] as String),
            isAllDay: (map['isAllDay'] as bool?) ?? false,
            updatedAt: map['updatedAt'] != null
                ? DateTime.parse(map['updatedAt'] as String)
                : null,
          );
        }).toList();
        if (mounted && cached.isNotEmpty) {
          setState(() => _remoteEvents = cached);
        }
      }
    } catch (_) {}

    // 2. Silently refresh from Google Calendar if already signed in.
    try {
      final account = await _calendarSyncService.currentAccount();
      if (account == null || !mounted) return;
      final today = _today();
      final summary = await pullAndReconcileCalendar(
        store: _store,
        service: _calendarSyncService,
        windowStart: today.subtract(const Duration(days: 1)),
        windowEnd: today.add(const Duration(days: 14)),
      );
      final refreshedTasks = await _store.loadAll();
      await _saveCachedRemoteEvents(summary.remoteEvents);
      if (!mounted) return;
      setState(() {
        _tasks = refreshedTasks;
        _remoteEvents = summary.remoteEvents;
      });
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant GridDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadToken != widget.reloadToken) {
      _loadTasks();
    }
    if (oldWidget.addTaskToken != widget.addTaskToken) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openAddTaskSheet();
      });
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

  Future<void> _syncCalendar() async {
    if (_syncingCalendar) return;
    setState(() => _syncingCalendar = true);
    try {
      await _runUnifiedCalendarSync(
        context: context,
        today: _today(),
        targetDate: _selectedDate,
        store: _store,
        service: _calendarSyncService,
        plannerSettings: _plannerSettings,
        onPulled: (allTasks, remoteEvents) async {
          await _saveCachedRemoteEvents(remoteEvents);
          if (!mounted) return;
          setState(() {
            _tasks = allTasks;
            _remoteEvents = remoteEvents;
          });
        },
        onPullFinished: () {
          if (mounted) {
            setState(() => _syncingCalendar = false);
          }
        },
      );
    } catch (error) {
      debugPrint('Failed to sync Google Calendar: $error');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Calendar sync failed: $error')));
      }
    } finally {
      if (mounted) {
        setState(() => _syncingCalendar = false);
      }
    }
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
    widget.onSheetVisibilityChanged?.call(true);
    GridTask? newTask;
    try {
      newTask = await showModalBottomSheet<GridTask>(
        context: context,
        isScrollControlled: true,
        builder: (context) => _AddTaskSheet(initialDate: _selectedDate),
      );
    } finally {
      widget.onSheetVisibilityChanged?.call(false);
    }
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

  Future<void> _openBatchPlanSheet() async {
    final selected = await showModalBottomSheet<List<GridTask>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _BatchPlanSheet(defaultDate: _selectedDate),
    );
    if (selected == null || selected.isEmpty) return;
    try {
      for (final task in selected) {
        await _store.add(task);
      }
      await _loadTasks();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.clearSnackBars();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Added ${selected.length} ${selected.length == 1 ? 'task' : 'tasks'}.',
          ),
        ),
      );
    } catch (error) {
      debugPrint('Failed to save batch tasks: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save pasted tasks. Please retry.'),
        ),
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

  Future<bool> _deleteTask(GridTask task) async {
    final id = task.id;
    if (id == null) return false;
    var deleteRemote = false;
    if (task.googleEventId != null && task.googleCalendarId != null) {
      final choice = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Delete from Google Calendar too?'),
          content: Text(
            '"${task.title}" is published to Google Calendar. Delete it locally only, or remove it from Google Calendar as well?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const Key('delete-local-only'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Local only'),
            ),
            FilledButton(
              key: const Key('delete-both-calendar'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Delete both'),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return false;
      deleteRemote = choice;
    }

    if (deleteRemote) {
      try {
        await _calendarSyncService.deleteEvent(
          eventId: task.googleEventId!,
          calendarId: task.googleCalendarId!,
        );
      } catch (error) {
        debugPrint('Failed to delete remote calendar event: $error');
        if (!mounted) return false;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not delete from Google Calendar: $error'),
          ),
        );
        return false;
      }
    }

    try {
      await _store.delete(id);
      if (deleteRemote && task.googleEventId != null) {
        _removeRemoteEvent(task.googleEventId!);
      }
      await _loadTasks();
      return true;
    } catch (error) {
      debugPrint('Failed to delete task: $error');
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not delete task. Please retry.')),
      );
      return false;
    }
  }

  void _replaceRemoteEvent(String previousId, RemoteCalendarEvent updated) {
    if (!mounted) return;
    setState(() {
      _remoteEvents = [
        for (final item in _remoteEvents)
          if (item.eventId == previousId) updated else item,
      ];
    });
  }

  void _removeRemoteEvent(String eventId) {
    if (!mounted) return;
    setState(() {
      _remoteEvents = _remoteEvents
          .where((item) => item.eventId != eventId)
          .toList();
    });
  }

  Future<void> _openExternalEventSheet(RemoteCalendarEvent existing) async {
    final outcome = await _showExternalEventEditor(
      context: context,
      existing: existing,
      service: _calendarSyncService,
    );
    if (outcome == null || !mounted) return;
    await _syncEditedRemoteEventToLinkedTask(
      store: _store,
      tasks: _tasks,
      previousEventId: existing.eventId,
      outcome: outcome,
    );
    await _loadTasks();
    if (!mounted) return;
    if (outcome.deleted) {
      _removeRemoteEvent(existing.eventId);
      return;
    }
    final updated = outcome.event;
    if (updated != null) {
      _replaceRemoteEvent(existing.eventId, updated);
    }
  }

  void _openSchedulePage(DateTime date, bool isToday) {
    final dayTasks = _tasksForDate(date);
    final externalEvents = filterExternalCalendarEvents(_remoteEvents, _tasks);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _FullDaySchedulePage(
          date: date,
          isToday: isToday,
          initialTasks: dayTasks,
          plannerSettings: _plannerSettings,
          store: _store,
          calendarSyncService: _calendarSyncService,
          externalEvents: externalEvents,
          loadExternalEvents: () =>
              filterExternalCalendarEvents(_remoteEvents, _tasks),
          onExternalEventUpdated: _replaceRemoteEvent,
          onExternalEventDeleted: _removeRemoteEvent,
          onSyncCompleted: (allTasks, remoteEvents) {
            if (!mounted) return;
            setState(() {
              _tasks = allTasks;
              _remoteEvents = remoteEvents;
            });
          },
          onTasksUpdated: _loadTasks,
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
    final externalEvents = filterExternalCalendarEvents(_remoteEvents, _tasks);
    final todayExternalBlocks = externalBlocksForDate(today, externalEvents);
    final selectedCalendarBlocks = externalBlocksForDate(
      _selectedDate,
      _remoteEvents,
    );
    final datesWithTasks = {
      ..._tasks.map((task) => task.date),
      ..._remoteEvents
          .where((event) => !event.isAllDay)
          .map(
            (event) =>
                DateTime(event.start.year, event.start.month, event.start.day),
          ),
    };

    final todayPlan = todayTasks.isEmpty && todayExternalBlocks.isEmpty
        ? null
        : buildDayPlan(
            todayTasks,
            settings: _plannerSettings,
            externalBusyBlocks: todayExternalBlocks,
          );
    final todayNonBreaks =
        todayPlan?.blocks
            .where((b) => b.kind != ScheduleBlockKind.breakBlock)
            .toList() ??
        const <ScheduleBlock>[];
    final totalTodayMinutes = todayNonBreaks.fold<int>(
      0,
      (sum, b) => sum + (b.endMinutes - b.startMinutes),
    );
    final todayHoursText = totalTodayMinutes >= 60
        ? '${totalTodayMinutes ~/ 60}h ${totalTodayMinutes % 60}m'
        : '${totalTodayMinutes}m';
    final selectedOffset = _selectedDate.difference(today).inDays;

    return JoiPullSummaryShell(
      handleKey: const Key('grid-summary-handle'),
      summary: InkWell(
        key: const Key('grid-summary-open-schedule'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openSchedulePage(today, true),
        child: Column(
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
                  'Today · ${_formatShortDate(today)}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  'Full schedule →',
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall?.copyWith(color: colors.primary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              todayNonBreaks.isEmpty
                  ? 'Clear day — nothing scheduled yet.'
                  : '${todayNonBreaks.length} ${todayNonBreaks.length == 1 ? 'block' : 'blocks'} ($todayHoursText) scheduled today.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (todayNonBreaks.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'First: ${formatMinutes24h(todayNonBreaks.first.startMinutes)} · ${todayNonBreaks.first.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: monoFigureStyle(
                  context,
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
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
                    isSelectedToday
                        ? 'Today · ${_formatShortDate(today)}'
                        : _formatShortDate(_selectedDate),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Grid',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ],
              ),
            ),
            NotionTodayTrailButton(
              key: const Key('grid-today-trail'),
              todayDay: today.day,
              dayOffset: selectedOffset,
              onScrubDays: (delta) {
                final next = _selectedDate.add(Duration(days: delta));
                setState(() {
                  _selectedDate = next;
                  _weekOffset = _weekDifference(
                    todayMonday,
                    _mondayOfWeek(next),
                  );
                });
              },
              onTap: () {
                setState(() {
                  _selectedDate = today;
                  _weekOffset = 0;
                });
              },
            ),
            const SizedBox(width: 4),
            IconButton(
              key: const Key('grid-sync-calendar'),
              visualDensity: VisualDensity.compact,
              icon: _syncingCalendar
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync, size: 20),
              tooltip: 'Sync Google Calendar',
              onPressed: _syncingCalendar ? null : _syncCalendar,
            ),
            if (widget.onOpenSettings != null)
              IconButton(
                key: const Key('grid-settings-button'),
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
          if (widget.showAddTaskButton) ...[
            _TodayPreview(
              colors: colors,
              tasks: todayTasks,
              externalBlocks: todayExternalBlocks,
              onTap: () => _openSchedulePage(today, true),
            ),
            const SizedBox(height: 24),
          ],
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Tasks', style: Theme.of(context).textTheme.titleLarge),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isSelectedToday) ...[
                  Text(
                    _formatShortDate(_selectedDate),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(width: 8),
                ],
                TextButton.icon(
                  key: const Key('grid-batch-plan'),
                  onPressed: _openBatchPlanSheet,
                  style: TextButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.playlist_add, size: 18),
                  label: const Text('List'),
                ),
              ],
            ),
          ],
        ),
        if (widget.showAddTaskButton) ...[
          const SizedBox(height: 12),
          _TaskEntryCard(colors: colors, onTap: _openAddTaskSheet),
        ],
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
        if (selectedCalendarBlocks.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (
            var index = 0;
            index < selectedCalendarBlocks.length;
            index++
          ) ...[
            if (index > 0) const SizedBox(height: 8),
            _buildCalendarExternalEventTile(
              selectedCalendarBlocks[index],
              _remoteEvents,
              colors,
            ),
          ],
        ],
        if (!isSelectedToday) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('calendar-open-day-schedule'),
              onPressed: () => _openSchedulePage(_selectedDate, false),
              icon: const Icon(Icons.view_agenda_outlined, size: 18),
              label: Text('Open ${_formatShortDate(_selectedDate)} schedule'),
            ),
          ),
        ],
      ],
    ),
    );
  }

  Widget _buildCalendarExternalEventTile(
    ScheduleBlock block,
    List<RemoteCalendarEvent> externalEvents,
    ColorScheme colors,
  ) {
    final matchingEvent = _findRemoteEvent(
      externalEvents,
      block.externalEventId,
    );
    return _ExternalEventTile(
      block: block,
      colors: colors,
      tileKey: block.externalEventId != null
          ? Key('calendar-external-event-${block.externalEventId}')
          : null,
      onTap: matchingEvent == null
          ? null
          : () => _openExternalEventSheet(matchingEvent),
    );
  }
}

class _TodayPreview extends StatelessWidget {
  const _TodayPreview({
    required this.colors,
    required this.tasks,
    this.externalBlocks = const [],
    required this.onTap,
  });

  final ColorScheme colors;
  final List<GridTask> tasks;
  final List<ScheduleBlock> externalBlocks;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final task in tasks)
        (
          title: task.title,
          meta: _formatPreviewMeta(task),
          isDone: task.isDone,
          isExternal: false,
        ),
      for (final block in externalBlocks)
        (
          title: block.title,
          meta:
              '${formatMinutes24h(block.startMinutes)} · ${block.endMinutes - block.startMinutes}m',
          isDone: false,
          isExternal: true,
        ),
    ];
    final previewItems = items.take(3).toList();
    final remainingCount = items.length - previewItems.length;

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
                if (previewItems.isEmpty)
                  Text(
                    'No classes or tasks scheduled.',
                    style: Theme.of(context).textTheme.bodyLarge,
                  )
                else ...[
                  for (var index = 0; index < previewItems.length; index++) ...[
                    if (index > 0) const SizedBox(height: 8),
                    Row(
                      children: [
                        if (previewItems[index].isExternal) ...[
                          Icon(
                            Icons.event_outlined,
                            size: 16,
                            color: colors.onPrimaryContainer,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            previewItems[index].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyLarge
                                ?.copyWith(
                                  decoration: previewItems[index].isDone
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          previewItems[index].meta,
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
    required this.store,
    required this.calendarSyncService,
    this.externalEvents = const [],
    required this.loadExternalEvents,
    required this.onExternalEventUpdated,
    required this.onExternalEventDeleted,
    required this.onSyncCompleted,
    required this.onTasksUpdated,
    required this.onToggleDone,
    required this.onDelete,
  });

  final DateTime date;
  final bool isToday;
  final List<GridTask> initialTasks;
  final PlannerSettings plannerSettings;
  final TaskStore store;
  final CalendarSyncService calendarSyncService;
  final List<RemoteCalendarEvent> externalEvents;
  final List<RemoteCalendarEvent> Function() loadExternalEvents;
  final void Function(String previousEventId, RemoteCalendarEvent updated)
  onExternalEventUpdated;
  final ValueChanged<String> onExternalEventDeleted;
  final void Function(
    List<GridTask> allTasks,
    List<RemoteCalendarEvent> remoteEvents,
  )
  onSyncCompleted;
  final Future<void> Function() onTasksUpdated;
  final Future<void> Function(GridTask task, bool isDone) onToggleDone;
  final Future<bool> Function(GridTask task) onDelete;

  @override
  State<_FullDaySchedulePage> createState() => _FullDaySchedulePageState();
}

class _FullDaySchedulePageState extends State<_FullDaySchedulePage> {
  late List<GridTask> _tasks;
  late List<RemoteCalendarEvent> _externalEvents;
  bool _syncingCalendar = false;
  int? _draggingTaskId;
  int _dragBaseStartMinutes = 0;
  double _dragDeltaPx = 0;
  double _dragVisualDy = 0;
  int? _dragPreviewStartMinutes;

  @override
  void initState() {
    super.initState();
    _tasks = List.of(widget.initialTasks);
    _externalEvents = List.of(widget.externalEvents);
  }

  Future<void> _reloadDayTasks() async {
    await widget.onTasksUpdated();
    final all = await widget.store.loadAll();
    final normalized = DateTime(
      widget.date.year,
      widget.date.month,
      widget.date.day,
    );
    final refreshed = all.where((task) => task.date == normalized).toList()
      ..sort(_compareTasks);
    if (!mounted) return;
    setState(() {
      _tasks = refreshed;
    });
  }

  Future<void> _syncCalendar() async {
    if (_syncingCalendar) return;
    setState(() => _syncingCalendar = true);
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final normalized = DateTime(
        widget.date.year,
        widget.date.month,
        widget.date.day,
      );
      await _runUnifiedCalendarSync(
        context: context,
        today: today,
        targetDate: widget.date,
        store: widget.store,
        service: widget.calendarSyncService,
        plannerSettings: widget.plannerSettings,
        onPulled: (allTasks, remoteEvents) async {
          widget.onSyncCompleted(allTasks, remoteEvents);
          if (!mounted) return;
          final refreshed =
              allTasks.where((task) => task.date == normalized).toList()
                ..sort(_compareTasks);
          final external = filterExternalCalendarEvents(remoteEvents, allTasks);
          setState(() {
            _tasks = refreshed;
            _externalEvents = external;
          });
        },
        onPullFinished: () {
          if (mounted) {
            setState(() => _syncingCalendar = false);
          }
        },
      );
    } catch (error) {
      debugPrint('Failed to sync Google Calendar: $error');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Calendar sync failed: $error')));
      }
    } finally {
      if (mounted) {
        setState(() => _syncingCalendar = false);
      }
    }
  }

  Future<void> _openExternalEventSheet(RemoteCalendarEvent existing) async {
    final outcome = await _showExternalEventEditor(
      context: context,
      existing: existing,
      service: widget.calendarSyncService,
    );
    if (outcome == null || !mounted) return;
    await _syncEditedRemoteEventToLinkedTask(
      store: widget.store,
      previousEventId: existing.eventId,
      outcome: outcome,
    );
    await _reloadDayTasks();
    if (!mounted) return;
    if (outcome.deleted) {
      setState(() {
        _externalEvents = _externalEvents
            .where((item) => item.eventId != existing.eventId)
            .toList();
      });
      widget.onExternalEventDeleted(existing.eventId);
      return;
    }
    final updated = outcome.event;
    if (updated != null) {
      setState(() {
        _externalEvents = [
          for (final item in _externalEvents)
            if (item.eventId == existing.eventId) updated else item,
        ];
      });
      widget.onExternalEventUpdated(existing.eventId, updated);
    }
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
    final deleted = await widget.onDelete(task);
    if (!deleted || !mounted) return;
    setState(() {
      _tasks = _tasks.where((item) => item.id != task.id).toList();
      _externalEvents = widget.loadExternalEvents();
    });
  }

  Future<void> _handleEditTask(GridTask task, int plottedStartMinutes) async {
    final updated = await showModalBottomSheet<GridTask>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddTaskSheet(
        initialDate: widget.date,
        initialTask: task.startMinutes != null
            ? task
            : task.copyWith(startMinutes: plottedStartMinutes),
      ),
    );
    if (updated == null || !mounted) return;
    await widget.store.update(updated);
    await _reloadDayTasks();
  }

  Future<void> _commitDrag(GridTask task, int newStartMinutes) async {
    final updated = task.copyWith(
      kind: TaskKind.fixedClass,
      startMinutes: newStartMinutes,
    );
    await widget.store.update(updated);
    await _reloadDayTasks();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = widget.isToday
        ? "Today's schedule"
        : '${_formatShortDate(widget.date)} schedule';
    final externalBlocks = externalBlocksForDate(widget.date, _externalEvents);
    final plan = _tasks.isEmpty && externalBlocks.isEmpty
        ? null
        : buildDayPlan(
            _tasks,
            settings: widget.plannerSettings,
            externalBusyBlocks: externalBlocks,
          );

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            key: const Key('schedule-sync-calendar'),
            icon: _syncingCalendar
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
            tooltip: 'Sync with Google Calendar',
            onPressed: _syncingCalendar ? null : _syncCalendar,
          ),
        ],
      ),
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

    if (block.kind == ScheduleBlockKind.externalEvent) {
      final matchingEvent = _findRemoteEvent(
        _externalEvents,
        block.externalEventId,
      );
      return _ExternalEventTile(
        block: block,
        colors: colors,
        tileKey: block.externalEventId != null
            ? Key('external-event-${block.externalEventId}')
            : null,
        onTap: matchingEvent == null
            ? null
            : () => _openExternalEventSheet(matchingEvent),
      );
    }

    final task = block.task!;
    final isFixed = block.kind == ScheduleBlockKind.fixedClass;
    final isDragging = _draggingTaskId == task.id;
    final displayStart = isDragging && _dragPreviewStartMinutes != null
        ? _dragPreviewStartMinutes!
        : block.startMinutes;
    final displayRange = formatTimeRange(
      displayStart,
      displayStart + task.durationMinutes,
    );
    final subtitle = isDragging
        ? 'Release to move to ${formatMinutes24h(displayStart)}'
        : isFixed
        ? 'Fixed class · ${task.durationMinutes}m'
        : 'Focus session · ${task.durationMinutes}m';

    return Transform.translate(
      offset: Offset(0, isDragging ? _dragVisualDy.clamp(-52.0, 52.0) : 0),
      child: AnimatedScale(
        scale: isDragging ? 1.025 : 1.0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: isDragging
                ? colors.surfaceContainer
                : colors.surfaceContainerLow,
            border: Border.all(
              color: isDragging ? colors.primary : colors.outlineVariant,
              width: isDragging ? 1.5 : 1,
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: isDragging
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: IntrinsicHeight(
            child: Row(
              children: [
                Container(
                  width: 3,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    color: _calendarAccentColor(task.calendar),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  key: Key('schedule-task-drag-${task.id}'),
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _draggingTaskId = task.id;
                      _dragBaseStartMinutes = block.startMinutes;
                      _dragDeltaPx = 0;
                      _dragVisualDy = 0;
                      _dragPreviewStartMinutes = block.startMinutes;
                    });
                  },
                  onVerticalDragUpdate: (details) {
                    if (_draggingTaskId != task.id) return;
                    _dragDeltaPx += details.delta.dy;
                    final stepShift = (_dragDeltaPx / 18).round() * 15;
                    final maxStart = widget.plannerSettings.allowPastMidnight
                        ? 1680
                        : (1440 - task.durationMinutes).clamp(0, 1425);
                    final nextStart = (_dragBaseStartMinutes + stepShift).clamp(
                      0,
                      maxStart,
                    );
                    if (nextStart != _dragPreviewStartMinutes) {
                      HapticFeedback.selectionClick();
                    }
                    setState(() {
                      _dragVisualDy = _dragDeltaPx * 0.55;
                      _dragPreviewStartMinutes = nextStart;
                    });
                  },
                  onVerticalDragEnd: (_) {
                    final target = _dragPreviewStartMinutes;
                    final moved =
                        target != null && target != _dragBaseStartMinutes;
                    setState(() {
                      _draggingTaskId = null;
                      _dragPreviewStartMinutes = null;
                      _dragDeltaPx = 0;
                      _dragVisualDy = 0;
                    });
                    if (moved) {
                      HapticFeedback.lightImpact();
                      _commitDrag(task, target);
                    }
                  },
                  onVerticalDragCancel: () {
                    setState(() {
                      _draggingTaskId = null;
                      _dragPreviewStartMinutes = null;
                      _dragDeltaPx = 0;
                      _dragVisualDy = 0;
                    });
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Icon(
                Icons.drag_indicator,
                size: 20,
                color: isDragging ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ),
          Checkbox(
            key: Key('schedule-task-done-${task.id}'),
            value: task.isDone,
            onChanged: (value) => _handleToggle(task, value ?? false),
          ),
          Expanded(
            child: InkWell(
              key: Key('schedule-task-edit-${task.id}'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => _handleEditTask(task, block.startMinutes),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayRange,
                      style: monoFigureStyle(
                        context,
                        fontSize: 12,
                        color: isDragging || isFixed
                            ? colors.primary
                            : colors.secondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      task.title,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        decoration: task.isDone
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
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
      ),
    ),
    ),
    );
  }
}

Future<void> _syncEditedRemoteEventToLinkedTask({
  required TaskStore store,
  List<GridTask>? tasks,
  required String previousEventId,
  required ({bool deleted, RemoteCalendarEvent? event}) outcome,
}) async {
  final sourceTasks = tasks ?? await store.loadAll();
  final linked = sourceTasks
      .where((task) => task.googleEventId == previousEventId)
      .firstOrNull;
  if (linked == null || linked.id == null) return;
  if (outcome.deleted) {
    await store.setCalendarSyncLink(
      linked.id!,
      googleEventId: null,
      googleCalendarId: null,
    );
    return;
  }
  final updated = outcome.event;
  if (updated == null) return;
  final startLocal = updated.start.toLocal();
  final endLocal = updated.end.toLocal();
  final date = DateTime(startLocal.year, startLocal.month, startLocal.day);
  final startMinutes = startLocal.hour * 60 + startLocal.minute;
  final rawDuration = endLocal.difference(startLocal).inMinutes;
  final durationMinutes = rawDuration <= 0 ? 60 : rawDuration.clamp(1, 24 * 60);
  await store.update(
    linked.copyWith(
      title: updated.title.trim().isEmpty ? linked.title : updated.title.trim(),
      kind: TaskKind.fixedClass,
      date: date,
      startMinutes: startMinutes,
      durationMinutes: durationMinutes,
      calendar: updated.calendar,
      googleEventId: updated.eventId,
      googleCalendarId: updated.calendarId,
    ),
    updatedAt: updated.updatedAt ?? DateTime.now().toUtc(),
  );
}

Future<void> _runUnifiedCalendarSync({
  required BuildContext context,
  required DateTime today,
  required DateTime targetDate,
  required TaskStore store,
  required CalendarSyncService service,
  required PlannerSettings plannerSettings,
  required Future<void> Function(
    List<GridTask> allTasks,
    List<RemoteCalendarEvent> remoteEvents,
  )
  onPulled,
  required VoidCallback onPullFinished,
}) async {
  var account = await service.currentAccount();
  account ??= await service.signIn();
  if (account == null) {
    onPullFinished();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(content: Text('Google sign-in cancelled.')),
      );
    return;
  }

  final defaultStart = today.subtract(const Duration(days: 7));
  final defaultEnd = today.add(const Duration(days: 21));
  final targetDay = DateTime(targetDate.year, targetDate.month, targetDate.day);
  final targetEnd = DateTime(
    targetDay.year,
    targetDay.month,
    targetDay.day + 1,
  );
  final windowStart = targetDay.isBefore(defaultStart)
      ? targetDay
      : defaultStart;
  final windowEnd = targetEnd.isAfter(defaultEnd) ? targetEnd : defaultEnd;
  final summary = await pullAndReconcileCalendar(
    service: service,
    store: store,
    windowStart: windowStart,
    windowEnd: windowEnd,
  );
  final allTasks = await store.loadAll();
  await onPulled(allTasks, summary.remoteEvents);
  onPullFinished();
  if (!context.mounted) return;

  final normalizedTarget = targetDay;
  final dayTasks =
      allTasks.where((task) => task.date == normalizedTarget).toList()
        ..sort(_compareTasks);
  final externalEvents = filterExternalCalendarEvents(
    summary.remoteEvents,
    allTasks,
  );
  final externalBlocks = externalBlocksForDate(
    normalizedTarget,
    externalEvents,
  );
  final plan = dayTasks.isEmpty && externalBlocks.isEmpty
      ? null
      : buildDayPlan(
          dayTasks,
          settings: plannerSettings,
          externalBusyBlocks: externalBlocks,
        );
  final drafts = plan == null
      ? const <CalendarDraftEvent>[]
      : buildCalendarDrafts(
          normalizedTarget,
          plan,
          inSyncTaskIds: summary.inSyncTaskIds,
          matchingRemoteEventsById: summary.matchingRemoteEventsById,
        );

  final timedCount = summary.remoteEvents.where((e) => !e.isAllDay).length;
  if (drafts.isEmpty) {
    final pullParts = <String>[
      '$timedCount ${timedCount == 1 ? 'event' : 'events'}',
      if (summary.updatedLocallyCount > 0)
        '${summary.updatedLocallyCount} updated',
      if (summary.unlinkedCount > 0) '${summary.unlinkedCount} unlinked',
    ];
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Synced with Google Calendar (${pullParts.join(' · ')}).',
          ),
        ),
      );
    return;
  }

  final pullSummary = [
    'Pulled $timedCount ${timedCount == 1 ? 'event' : 'events'}',
    if (summary.updatedLocallyCount > 0)
      '${summary.updatedLocallyCount} updated locally',
    if (summary.unlinkedCount > 0) '${summary.unlinkedCount} unlinked',
  ].join(' · ');

  final result = await showModalBottomSheet<PublishResult>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CalendarReviewSheet(
      date: normalizedTarget,
      initialDrafts: drafts,
      service: service,
      store: store,
      pullSummary: '$pullSummary.',
      onSynced: () async {
        final refreshedTasks = await store.loadAll();
        var latestRemote = summary.remoteEvents;
        try {
          latestRemote = await service.fetchEventsForRange(
            start: windowStart,
            end: windowEnd,
          );
        } catch (_) {
          // Keep previously pulled events if post-publish refresh fails.
        }
        await onPulled(refreshedTasks, latestRemote);
      },
    ),
  );
  if (!context.mounted) return;
  if (result == null) {
    if (summary.updatedLocallyCount > 0 || summary.unlinkedCount > 0) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(content: Text('Pulled updates from Google Calendar.')),
        );
    }
    return;
  }

  final parts = <String>[
    if (result.created > 0) '${result.created} created',
    if (result.updated > 0) '${result.updated} updated',
    if (result.skipped > 0) '${result.skipped} skipped',
  ];
  final message = parts.isEmpty
      ? 'No events selected.'
      : 'Calendar synced: ${parts.join(', ')}.';
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message)));
}

RemoteCalendarEvent? _findRemoteEvent(
  List<RemoteCalendarEvent> events,
  String? eventId,
) {
  if (eventId == null) return null;
  for (final item in events) {
    if (item.eventId == eventId) return item;
  }
  return null;
}

Future<({bool deleted, RemoteCalendarEvent? event})?> _showExternalEventEditor({
  required BuildContext context,
  required RemoteCalendarEvent existing,
  required CalendarSyncService service,
}) async {
  final outcome =
      await showModalBottomSheet<({bool deleted, RemoteCalendarEvent? event})>(
        context: context,
        isScrollControlled: true,
        builder: (_) =>
            _ExternalEventSheet(existing: existing, service: service),
      );
  if (outcome == null || !context.mounted) return null;
  final message = outcome.deleted
      ? 'Deleted "${existing.title}" from Google Calendar.'
      : outcome.event != null
      ? 'Updated "${outcome.event!.title}" in Google Calendar.'
      : null;
  if (message != null) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
  return outcome;
}

class _ExternalEventTile extends StatelessWidget {
  const _ExternalEventTile({
    required this.block,
    required this.colors,
    this.tileKey,
    this.onTap,
  });

  final ScheduleBlock block;
  final ColorScheme colors;
  final Key? tileKey;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final timeRange = formatTimeRange(block.startMinutes, block.endMinutes);
    final calendarLabel = block.calendar != null
        ? 'Google Calendar · ${_formatCalendarLabel(block.calendar!)}'
        : 'Google Calendar';
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: tileKey,
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            border: Border.all(color: colors.outlineVariant),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(Icons.event_outlined, size: 20, color: colors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      timeRange,
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: colors.primary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      block.title,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      calendarLabel,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(
                  Icons.edit_outlined,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CalendarReviewSheet extends StatefulWidget {
  const _CalendarReviewSheet({
    required this.date,
    required this.initialDrafts,
    required this.service,
    required this.store,
    required this.onSynced,
    this.pullSummary,
  });

  final DateTime date;
  final List<CalendarDraftEvent> initialDrafts;
  final CalendarSyncService service;
  final TaskStore store;
  final Future<void> Function() onSynced;
  final String? pullSummary;

  @override
  State<_CalendarReviewSheet> createState() => _CalendarReviewSheetState();
}

class _CalendarReviewSheetState extends State<_CalendarReviewSheet> {
  late List<CalendarDraftEvent> _drafts;
  bool _isPublishing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _drafts = List.of(widget.initialDrafts);
  }

  Future<void> _publish() async {
    setState(() {
      _isPublishing = true;
      _errorMessage = null;
    });
    try {
      var account = await widget.service.currentAccount();
      account ??= await widget.service.signIn();
      if (account == null) {
        if (!mounted) return;
        setState(() {
          _isPublishing = false;
          _errorMessage = 'Google sign-in cancelled.';
        });
        return;
      }

      final result = await publishCalendarDrafts(
        drafts: _drafts,
        service: widget.service,
        store: widget.store,
      );
      await widget.onSynced();
      if (!mounted) return;
      if (result.errors.isNotEmpty) {
        setState(() {
          _drafts.removeWhere(
            (draft) =>
                draft.task.id != null &&
                result.succeededTaskIds.contains(draft.task.id),
          );
          _isPublishing = false;
          _errorMessage = result.errors.join('\n');
        });
        return;
      }
      Navigator.of(context).pop(result);
    } catch (error) {
      debugPrint('Calendar publish failed: $error');
      if (!mounted) return;
      setState(() {
        _isPublishing = false;
        _errorMessage = error.toString();
      });
    }
  }

  String _formatDraftTimeRange(CalendarDraftEvent draft) {
    final dayStart = DateTime(
      widget.date.year,
      widget.date.month,
      widget.date.day,
    );
    final startMinutes = draft.start.difference(dayStart).inMinutes;
    final endMinutes = draft.end.difference(dayStart).inMinutes;
    return formatTimeRange(startMinutes, endMinutes);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selectedCount = _drafts.where((d) => d.selected).length;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Review Google Calendar sync',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              widget.pullSummary != null
                  ? '${_formatShortDate(widget.date)} · ${widget.pullSummary!}'
                  : 'For ${_formatShortDate(widget.date)}',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.primary),
            ),
            const SizedBox(height: 2),
            Text(
              'Breaks are excluded and location is left blank.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _drafts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final draft = _drafts[index];
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          key: Key(
                            'calendar-draft-check-${draft.task.id ?? index}',
                          ),
                          value: draft.selected,
                          onChanged: _isPublishing
                              ? null
                              : (value) {
                                  setState(() {
                                    _drafts[index] = draft.copyWith(
                                      selected: value ?? false,
                                    );
                                  });
                                },
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _formatDraftTimeRange(draft),
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(color: colors.primary),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                draft.title,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _formatCalendarLabel(draft.calendar),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: draft.isUpdate
                                ? colors.secondaryContainer
                                : colors.primaryContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            draft.isUpdate ? 'Update' : 'New',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: draft.isUpdate
                                      ? colors.onSecondaryContainer
                                      : colors.onPrimaryContainer,
                                ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(_errorMessage!, style: TextStyle(color: colors.error)),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                OutlinedButton(
                  key: const Key('calendar-skip-push'),
                  onPressed: _isPublishing
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('Skip push'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const Key('calendar-confirm-publish'),
                    onPressed: _isPublishing || selectedCount == 0
                        ? null
                        : _publish,
                    child: Text(
                      _isPublishing
                          ? 'Publishing...'
                          : 'Publish $selectedCount ${selectedCount == 1 ? 'event' : 'events'}',
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ExternalEventSheet extends StatefulWidget {
  const _ExternalEventSheet({required this.existing, required this.service});

  final RemoteCalendarEvent existing;
  final CalendarSyncService service;

  @override
  State<_ExternalEventSheet> createState() => _ExternalEventSheetState();
}

class _ExternalEventSheetState extends State<_ExternalEventSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _durationController;
  late DateTime _date;
  late TimeOfDay _startTime;
  late TaskCalendar _calendar;
  bool _busy = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final durationMinutes = existing.end
        .difference(existing.start)
        .inMinutes
        .clamp(1, 1440);
    _titleController = TextEditingController(text: existing.title);
    _durationController = TextEditingController(text: '$durationMinutes');
    _date = DateTime(
      existing.start.year,
      existing.start.month,
      existing.start.day,
    );
    _startTime = TimeOfDay(
      hour: existing.start.hour,
      minute: existing.start.minute,
    );
    _calendar = existing.calendar;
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
      firstDate: DateTime(_date.year - 1),
      lastDate: DateTime(_date.year + 2),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _startTime,
    );
    if (picked != null && mounted) {
      setState(() => _startTime = picked);
    }
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    final duration = int.tryParse(_durationController.text.trim());
    if (title.isEmpty) {
      setState(() => _errorText = 'Enter a title.');
      return;
    }
    if (duration == null || duration <= 0) {
      setState(() => _errorText = 'Enter a duration in minutes.');
      return;
    }

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      var account = await widget.service.currentAccount();
      account ??= await widget.service.signIn();
      if (account == null) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _errorText = 'Google sign-in cancelled.';
        });
        return;
      }

      final start = DateTime(
        _date.year,
        _date.month,
        _date.day,
        _startTime.hour,
        _startTime.minute,
      );
      final end = start.add(Duration(minutes: duration));
      final updated = await widget.service.updateExternalEvent(
        existing: widget.existing,
        title: title,
        start: start,
        end: end,
        targetCalendar: _calendar,
      );
      if (!mounted) return;
      Navigator.of(context).pop((deleted: false, event: updated));
    } catch (error) {
      debugPrint('Failed to update external event: $error');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorText = error.toString();
      });
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete from Google Calendar?'),
        content: Text(
          'Remove "${widget.existing.title}" from ${_formatCalendarLabel(widget.existing.calendar)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('external-confirm-delete'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _errorText = null;
    });
    try {
      var account = await widget.service.currentAccount();
      account ??= await widget.service.signIn();
      if (account == null) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _errorText = 'Google sign-in cancelled.';
        });
        return;
      }
      await widget.service.deleteEvent(
        eventId: widget.existing.eventId,
        calendarId: widget.existing.calendarId,
      );
      if (!mounted) return;
      Navigator.of(context).pop((deleted: true, event: null));
    } catch (error) {
      debugPrint('Failed to delete external event: $error');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errorText = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final startMinutes = _startTime.hour * 60 + _startTime.minute;
    final colors = Theme.of(context).colorScheme;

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
                'Edit Google Calendar event',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('external-title-input'),
                controller: _titleController,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('external-date-button'),
                      onPressed: _busy ? null : _pickDate,
                      icon: const Icon(Icons.calendar_today_outlined, size: 18),
                      label: Text(_formatShortDate(_date)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('external-time-button'),
                      onPressed: _busy ? null : _pickStartTime,
                      icon: const Icon(Icons.schedule_outlined, size: 18),
                      label: Text(formatMinutes24h(startMinutes)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                key: const Key('external-duration-input'),
                controller: _durationController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Duration (minutes)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<TaskCalendar>(
                key: const Key('external-calendar-dropdown'),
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
                onChanged: _busy
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() => _calendar = value);
                      },
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Text(_errorText!, style: TextStyle(color: colors.error)),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('external-save-button'),
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? 'Saving...' : 'Save to Google Calendar'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  key: const Key('external-delete-button'),
                  onPressed: _busy ? null : _delete,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.error,
                  ),
                  child: const Text('Delete from Google Calendar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BatchPlanSheet extends StatefulWidget {
  const _BatchPlanSheet({required this.defaultDate});

  final DateTime defaultDate;

  @override
  State<_BatchPlanSheet> createState() => _BatchPlanSheetState();
}

class _BatchPlanSheetState extends State<_BatchPlanSheet> {
  final _inputController = TextEditingController();
  List<({GridTask task, bool selected})> _drafts = const [];
  String? _errorText;

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  void _parse() {
    final parsed = parseBatchTaskInput(
      _inputController.text,
      defaultDate: widget.defaultDate,
    );
    if (parsed.isEmpty) {
      setState(() {
        _drafts = const [];
        _errorText = 'Nothing could be parsed. Add at least one task line.';
      });
      return;
    }
    setState(() {
      _drafts = [for (final task in parsed) (task: task, selected: true)];
      _errorText = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selectedTasks = [
      for (final item in _drafts)
        if (item.selected) item.task,
    ];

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
                'Paste task list',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                'One task per line or separated by ";". Supports durations (2h, 90m), times (15:30), and days (tomorrow, Fri).',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('batch-plan-input'),
                controller: _inputController,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: 'CAD Assignment 2h tomorrow\nFM class 15:30 110m\nLab report 90m research',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('batch-plan-parse'),
                onPressed: _parse,
                icon: const Icon(Icons.playlist_add_check, size: 18),
                label: const Text('Preview tasks'),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 8),
                Text(_errorText!, style: TextStyle(color: colors.error)),
              ],
              if (_drafts.isNotEmpty) ...[
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _drafts.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = _drafts[index];
                      final task = item.task;
                      final timePart = task.kind == TaskKind.fixedClass
                          ? '${formatMinutes24h(task.startMinutes ?? 0)} · '
                          : '';
                      final meta =
                          '${_formatShortDate(task.date)} · $timePart${task.durationMinutes}m';
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(color: colors.outlineVariant),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Checkbox(
                              key: Key('batch-draft-check-$index'),
                              value: item.selected,
                              onChanged: (value) {
                                setState(() {
                                  _drafts[index] = (
                                    task: task,
                                    selected: value ?? false,
                                  );
                                });
                              },
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    task.title,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    meta,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                  const SizedBox(height: 4),
                                  PopupMenuButton<TaskCalendar>(
                                    key: Key('batch-draft-calendar-$index'),
                                    tooltip: 'Change calendar',
                                    initialValue: task.calendar,
                                    onSelected: (calendar) {
                                      setState(() {
                                        _drafts[index] = (
                                          task: task.copyWith(
                                            calendar: calendar,
                                          ),
                                          selected: item.selected,
                                        );
                                      });
                                    },
                                    itemBuilder: (_) => [
                                      for (final calendar
                                          in TaskCalendar.values)
                                        PopupMenuItem(
                                          value: calendar,
                                          child: Text(
                                            _formatCalendarLabel(calendar),
                                          ),
                                        ),
                                    ],
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: colors.outlineVariant,
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            _formatCalendarLabel(task.calendar),
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall,
                                          ),
                                          const SizedBox(width: 2),
                                          const Icon(
                                            Icons.arrow_drop_down,
                                            size: 16,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('batch-plan-save'),
                    onPressed: selectedTasks.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(selectedTasks),
                    child: Text(
                      'Add ${selectedTasks.length} ${selectedTasks.length == 1 ? 'task' : 'tasks'}',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Container(
              width: 3,
              margin: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: _calendarAccentColor(task.calendar),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 4),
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
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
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
      _kind = TaskKind.fixedClass;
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
        googleEventId: widget.initialTask?.googleEventId,
        googleCalendarId: widget.initialTask?.googleCalendarId,
        updatedAt: widget.initialTask?.updatedAt,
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
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('task-start-time-button'),
                      onPressed: _pickStartTime,
                      icon: const Icon(Icons.schedule_outlined, size: 18),
                      label: Text(
                        _kind == TaskKind.fixedClass
                            ? formatMinutes24h(
                                _startTime.hour * 60 + _startTime.minute,
                              )
                            : 'Set time',
                      ),
                    ),
                  ),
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

String _formatCalendarLabel(TaskCalendar calendar) =>
    allowedCalendarNames[calendar]!;
