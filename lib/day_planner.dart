import 'task_store.dart';

enum ScheduleBlockKind { fixedClass, focusSession, breakBlock, externalEvent }

class PlannerSettings {
  const PlannerSettings({
    this.dayStartMinutes = 480,
    this.breakMinutes = 15,
    this.allowPastMidnight = true,
  });

  final int dayStartMinutes;
  final int breakMinutes;
  final bool allowPastMidnight;
}

class ScheduleBlock {
  const ScheduleBlock({
    required this.startMinutes,
    required this.endMinutes,
    required this.title,
    required this.kind,
    this.task,
    this.calendar,
    this.externalEventId,
  });

  final int startMinutes;
  final int endMinutes;
  final String title;
  final ScheduleBlockKind kind;
  final GridTask? task;
  final TaskCalendar? calendar;
  final String? externalEventId;
}

class DayPlan {
  const DayPlan({required this.blocks, required this.unscheduled});

  final List<ScheduleBlock> blocks;
  final List<GridTask> unscheduled;
}

DayPlan buildDayPlan(
  List<GridTask> dayTasks, {
  PlannerSettings settings = const PlannerSettings(),
  List<ScheduleBlock> externalBusyBlocks = const [],
}) {
  final fixed =
      dayTasks
          .where(
            (task) =>
                task.kind == TaskKind.fixedClass && task.startMinutes != null,
          )
          .toList()
        ..sort((a, b) {
          final startCompare = a.startMinutes!.compareTo(b.startMinutes!);
          if (startCompare != 0) return startCompare;
          return (a.id ?? 0).compareTo(b.id ?? 0);
        });

  final flexible =
      dayTasks.where((task) => task.kind == TaskKind.flexibleTask).toList()
        ..sort((a, b) => (a.id ?? 0).compareTo(b.id ?? 0));

  final blocks = <ScheduleBlock>[
    for (final task in fixed)
      ScheduleBlock(
        startMinutes: task.startMinutes!,
        endMinutes: task.startMinutes! + task.durationMinutes,
        title: task.title,
        kind: ScheduleBlockKind.fixedClass,
        task: task,
      ),
    ...externalBusyBlocks,
  ]..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));

  final busy = <(int, int)>[];
  for (final block in blocks) {
    if (busy.isEmpty || block.startMinutes > busy.last.$2) {
      busy.add((block.startMinutes, block.endMinutes));
    } else if (block.endMinutes > busy.last.$2) {
      busy[busy.length - 1] = (busy.last.$1, block.endMinutes);
    }
  }

  var cursor = settings.dayStartMinutes;
  var hasPlacedPrevious = false;
  final unscheduled = <GridTask>[];

  for (final task in flexible) {
    final duration = task.durationMinutes;
    var candidate = cursor;
    var needsBreak = hasPlacedPrevious;

    while (true) {
      final breakDuration = needsBreak ? settings.breakMinutes : 0;
      final candidateEnd = candidate + breakDuration + duration;

      int? overlapEnd;
      for (final (bStart, bEnd) in busy) {
        if (candidate < bEnd && bStart < candidateEnd) {
          overlapEnd = bEnd;
          break;
        }
      }

      if (overlapEnd != null) {
        candidate = overlapEnd;
        needsBreak = settings.breakMinutes > 0;
        continue;
      }

      if (!settings.allowPastMidnight && candidateEnd > 1440) {
        unscheduled.add(task);
        break;
      }

      if (breakDuration > 0) {
        blocks.add(
          ScheduleBlock(
            startMinutes: candidate,
            endMinutes: candidate + breakDuration,
            title: 'Short break',
            kind: ScheduleBlockKind.breakBlock,
          ),
        );
      }

      blocks.add(
        ScheduleBlock(
          startMinutes: candidate + breakDuration,
          endMinutes: candidateEnd,
          title: task.title,
          kind: ScheduleBlockKind.focusSession,
          task: task,
        ),
      );

      cursor = candidateEnd;
      hasPlacedPrevious = true;
      break;
    }
  }

  blocks.sort((a, b) {
    final startCompare = a.startMinutes.compareTo(b.startMinutes);
    if (startCompare != 0) return startCompare;
    final kindCompare = _blockKindOrder(a.kind)
        .compareTo(_blockKindOrder(b.kind));
    if (kindCompare != 0) return kindCompare;
    return (a.task?.id ?? 0).compareTo(b.task?.id ?? 0);
  });

  // Restore short-break markers between synced/pinned blocks separated by an exact break gap.
  if (settings.breakMinutes > 0 && blocks.length > 1) {
    final withSyncedBreaks = <ScheduleBlock>[blocks.first];
    for (var i = 1; i < blocks.length; i++) {
      final prev = blocks[i - 1];
      final next = blocks[i];
      final bothPinned =
          (prev.kind == ScheduleBlockKind.fixedClass ||
              prev.kind == ScheduleBlockKind.externalEvent) &&
          (next.kind == ScheduleBlockKind.fixedClass ||
              next.kind == ScheduleBlockKind.externalEvent);
      if (bothPinned && next.startMinutes - prev.endMinutes == settings.breakMinutes) {
        withSyncedBreaks.add(
          ScheduleBlock(
            startMinutes: prev.endMinutes,
            endMinutes: next.startMinutes,
            title: 'Short break',
            kind: ScheduleBlockKind.breakBlock,
          ),
        );
      }
      withSyncedBreaks.add(next);
    }
    return DayPlan(blocks: withSyncedBreaks, unscheduled: unscheduled);
  }

  return DayPlan(blocks: blocks, unscheduled: unscheduled);
}

int _blockKindOrder(ScheduleBlockKind kind) => switch (kind) {
  ScheduleBlockKind.breakBlock => 0,
  ScheduleBlockKind.focusSession => 1,
  ScheduleBlockKind.fixedClass => 2,
  ScheduleBlockKind.externalEvent => 3,
};

String formatMinutes24h(int minutes) {
  final hour = ((minutes ~/ 60) % 24).toString().padLeft(2, '0');
  final minute = (minutes % 60).toString().padLeft(2, '0');
  return '$hour:$minute';
}

String formatTimeRange(int startMinutes, int endMinutes) {
  final suffix = endMinutes > 1440 ? ' (+1d)' : '';
  return '${formatMinutes24h(startMinutes)} – ${formatMinutes24h(endMinutes)}$suffix';
}
