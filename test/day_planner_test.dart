import 'package:flutter_test/flutter_test.dart';
import 'package:grid_vault/day_planner.dart';
import 'package:grid_vault/task_store.dart';

void main() {
  final day = DateTime(2026, 12, 6);

  test('locks fixed classes and sorts them chronologically', () {
    final plan = buildDayPlan([
      GridTask(
        id: 2,
        title: 'Afternoon seminar',
        kind: TaskKind.fixedClass,
        date: day,
        startMinutes: 810,
        durationMinutes: 90,
      ),
      GridTask(
        id: 1,
        title: 'Morning lecture',
        kind: TaskKind.fixedClass,
        date: day,
        startMinutes: 540,
        durationMinutes: 60,
      ),
    ]);

    expect(plan.unscheduled, isEmpty);
    expect(plan.blocks, hasLength(2));
    expect(plan.blocks[0].kind, ScheduleBlockKind.fixedClass);
    expect(plan.blocks[0].title, 'Morning lecture');
    expect(
      formatTimeRange(plan.blocks[0].startMinutes, plan.blocks[0].endMinutes),
      '09:00 – 10:00',
    );
    expect(plan.blocks[1].kind, ScheduleBlockKind.fixedClass);
    expect(plan.blocks[1].title, 'Afternoon seminar');
    expect(
      formatTimeRange(plan.blocks[1].startMinutes, plan.blocks[1].endMinutes),
      '13:30 – 15:00',
    );
  });

  test('fills earliest gaps around fixed classes with short breaks', () {
    final plan = buildDayPlan([
      GridTask(
        id: 1,
        title: 'Calculus',
        kind: TaskKind.fixedClass,
        date: day,
        startMinutes: 540, // 09:00–10:00
        durationMinutes: 60,
      ),
      GridTask(
        id: 2,
        title: 'Warmup reading',
        kind: TaskKind.flexibleTask,
        date: day,
        durationMinutes: 45,
      ),
      GridTask(
        id: 3,
        title: 'Problem set',
        kind: TaskKind.flexibleTask,
        date: day,
        durationMinutes: 60,
      ),
      GridTask(
        id: 4,
        title: 'Review notes',
        kind: TaskKind.flexibleTask,
        date: day,
        durationMinutes: 30,
      ),
    ], settings: const PlannerSettings(dayStartMinutes: 480, breakMinutes: 15));

    expect(plan.unscheduled, isEmpty);
    expect(
      plan.blocks
          .map(
            (b) =>
                '${b.kind.name}:${b.title}:${formatTimeRange(b.startMinutes, b.endMinutes)}',
          )
          .toList(),
      [
        'focusSession:Warmup reading:08:00 – 08:45',
        'fixedClass:Calculus:09:00 – 10:00',
        'breakBlock:Short break:10:00 – 10:15',
        'focusSession:Problem set:10:15 – 11:15',
        'breakBlock:Short break:11:15 – 11:30',
        'focusSession:Review notes:11:30 – 12:00',
      ],
    );
  });

  test('adds a break after jumping past a fixed class at dayStartMinutes', () {
    final plan = buildDayPlan([
      GridTask(
        id: 1,
        title: 'Early lab',
        kind: TaskKind.fixedClass,
        date: day,
        startMinutes: 480, // 08:00–09:00
        durationMinutes: 60,
      ),
      GridTask(
        id: 2,
        title: 'Lab report',
        kind: TaskKind.flexibleTask,
        date: day,
        durationMinutes: 45,
      ),
    ], settings: const PlannerSettings(dayStartMinutes: 480, breakMinutes: 15));

    expect(plan.blocks, hasLength(3));
    expect(plan.blocks[0].kind, ScheduleBlockKind.fixedClass);
    expect(plan.blocks[1].kind, ScheduleBlockKind.breakBlock);
    expect(plan.blocks[1].startMinutes, 540);
    expect(plan.blocks[1].endMinutes, 555);
    expect(plan.blocks[1].task, isNull);
    expect(plan.blocks[2].kind, ScheduleBlockKind.focusSession);
    expect(plan.blocks[2].startMinutes, 555);
    expect(plan.blocks[2].endMinutes, 600);
  });

  test(
    'formats past-midnight blocks with (+1d) when allowPastMidnight is true',
    () {
      final plan = buildDayPlan(
        [
          GridTask(
            id: 1,
            title: 'Late class',
            kind: TaskKind.fixedClass,
            date: day,
            startMinutes: 1350, // 22:30–23:30
            durationMinutes: 60,
          ),
          GridTask(
            id: 2,
            title: 'Overnight sprint',
            kind: TaskKind.flexibleTask,
            date: day,
            durationMinutes: 90,
          ),
        ],
        settings: const PlannerSettings(
          dayStartMinutes: 1350,
          breakMinutes: 0,
          allowPastMidnight: true,
        ),
      );

      expect(plan.unscheduled, isEmpty);
      expect(plan.blocks, hasLength(2));
      expect(
        formatTimeRange(plan.blocks[1].startMinutes, plan.blocks[1].endMinutes),
        '23:30 – 01:00 (+1d)',
      );
    },
  );

  test('moves overflowing flexible tasks to unscheduled when allowPastMidnight is false', () {
    final plan = buildDayPlan(
      [
        GridTask(
          id: 1,
          title: 'Too long before midnight',
          kind: TaskKind.flexibleTask,
          date: day,
          durationMinutes: 90,
        ),
        GridTask(
          id: 2,
          title: 'Fits before midnight',
          kind: TaskKind.flexibleTask,
          date: day,
          durationMinutes: 45,
        ),
      ],
      settings: const PlannerSettings(
        dayStartMinutes: 1380, // 23:00
        breakMinutes: 15,
        allowPastMidnight: false,
      ),
    );

    expect(plan.unscheduled.map((t) => t.title).toList(), [
      'Too long before midnight',
    ]);
    expect(plan.blocks, hasLength(1));
    expect(plan.blocks.single.title, 'Fits before midnight');
    expect(
      formatTimeRange(
        plan.blocks.single.startMinutes,
        plan.blocks.single.endMinutes,
      ),
      '23:00 – 23:45',
    );
  });

  test(
    'schedules flexible tasks around externalBusyBlocks with short breaks',
    () {
      final plan = buildDayPlan(
        [
          GridTask(
            id: 1,
            title: 'CAD Assignment',
            kind: TaskKind.flexibleTask,
            date: day,
            durationMinutes: 60,
          ),
        ],
        settings: const PlannerSettings(
          dayStartMinutes: 480, // 08:00
          breakMinutes: 15,
        ),
        externalBusyBlocks: const [
          ScheduleBlock(
            startMinutes: 480,
            endMinutes: 540, // 08:00–09:00 external event
            title: 'Google Calendar Standup',
            kind: ScheduleBlockKind.externalEvent,
            calendar: TaskCalendar.research,
          ),
        ],
      );

      expect(plan.blocks, hasLength(3));
      expect(plan.blocks[0].kind, ScheduleBlockKind.externalEvent);
      expect(plan.blocks[0].title, 'Google Calendar Standup');
      expect(plan.blocks[1].kind, ScheduleBlockKind.breakBlock);
      expect(plan.blocks[1].startMinutes, 540);
      expect(plan.blocks[1].endMinutes, 555);
      expect(plan.blocks[2].kind, ScheduleBlockKind.focusSession);
      expect(plan.blocks[2].startMinutes, 555); // 09:15
      expect(plan.blocks[2].endMinutes, 615); // 10:15
    },
  );

  test('keeps short break markers between synced pinned blocks with exact break gap', () {
    final plan = buildDayPlan(
      [
        GridTask(
          id: 1,
          title: 'Synced task A',
          kind: TaskKind.fixedClass,
          date: day,
          startMinutes: 480, // 08:00–09:00
          durationMinutes: 60,
        ),
        GridTask(
          id: 2,
          title: 'Synced task B',
          kind: TaskKind.fixedClass,
          date: day,
          startMinutes: 555, // 09:15–10:15
          durationMinutes: 60,
        ),
      ],
      settings: const PlannerSettings(dayStartMinutes: 480, breakMinutes: 15),
    );

    expect(plan.blocks, hasLength(3));
    expect(plan.blocks[1].kind, ScheduleBlockKind.breakBlock);
    expect(plan.blocks[1].startMinutes, 540);
    expect(plan.blocks[1].endMinutes, 555);
  });
}
