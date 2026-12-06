# Grid & Vault handoff

## Project context

- Flutter/Dart, Android-first. This configured folder is **not a Git repository**; folder sessions share the same workspace, so avoid concurrent edits to overlapping files.
- The user wants focused milestones followed by a beginner-friendly explanation of what changed and what to test. They chose Flutter to learn it; do not silently switch to Kotlin-native.
- Adapted GRID & VAULT product prompts are saved in `docs/PROMPTS.md`.
- Keep personal values editable in-app; do not hard-code them.

## Current implementation

**Vault — Cycle Settings, spending fixes, and category classes**

- IDR whole-integer entry with Indonesian dot grouping (`lib/money.dart`).
- `Set up this cycle` moved into `CycleSettingsPage` (opened via the top-right settings icon on `VaultPage`, or an onboarding card when no cycle funds are set yet). Includes editable **Default starting cycle funds** (`defaultFunds`), **Use default for new cycle** button, **Money available this cycle**, and **Fixed commitments**. Once saved, the setup card hides from the main Vault screen.
- SQLite schema v3 (`lib/cycle_store.dart`) adds `default_funds` on `cycle`, `kind` (`adjustable` vs `normal`) on `budget_categories`, and `deleteExpense(id)`.
- **Log spending** fixes: category dropdown stays enabled whenever saved categories exist (even after unsaved slider edits), and each logged expense row has a delete button (`deleteExpense`) that restores remaining balance.
- **Adjust budgets** fixes: each category can be toggled between **Adjustable** (capped, independent slider using full `availableToPlan` scale + synced `Budget amount` `TextField` for exact input) and **Normal** (no per-category cap, spends from remaining cycle money). Includes a dedicated **Save budgets** button.
- Cycle dates/ranges, H-1 payout rule, and automatic rollover are not implemented yet.

**Grid — Task entry and local persistence**

- `TaskStore` (`lib/task_store.dart`) persists `GridTask` items (`fixedClass` with date + start time + duration, or `flexibleTask` with date + duration) in `grid_tasks.db`.
- `GridDashboard` (`lib/grid_dashboard.dart`) has a tappable `Add a task` card opening a bottom sheet (`_AddTaskSheet`), selectable days in the `This week` calendar strip, a live `Today` preview card (up to 3 sorted tasks), and `_FullDaySchedulePage` with done checkboxes and delete buttons synced with the dashboard.
- Schedule generation (timeboxing, past-midnight allocation), duration estimates, and user-reviewed Google Calendar sync (`Main Schedule`, `College | Main`, `College | Sides`, `Research`) are not implemented yet.

## Important files

- Product reference: `docs/PROMPTS.md`
- App and Vault UI: `lib/main.dart`
- Vault logic: `lib/cycle_store.dart`, `lib/money.dart`
- Grid UI and task store: `lib/grid_dashboard.dart`, `lib/task_store.dart`
- Tests: `test/widget_test.dart`, `test/cycle_store_test.dart`, `test/money_test.dart`, `test/grid_dashboard_test.dart`, `test/task_store_test.dart`
- SQLite dependencies: `pubspec.yaml`

## Verification

Most recent results:

- `flutter test`: passed, 28 tests (`cycle_store_test.dart`, `task_store_test.dart`, `money_test.dart`, `grid_dashboard_test.dart`, `widget_test.dart`)
- `flutter analyze`: `No issues found!`
- `dart format --set-exit-if-changed lib test`: clean (`Formatted 10 files (0 changed)`)
- Not yet built/run on the paired Motorola Edge 60 Fusion after today's Vault fixes and Grid task entry changes.

## Product decisions and next work

- Calendar changes require explicit publish/review. Use only the 4 calendars in `docs/PROMPTS.md` (`Main Schedule`, `College | Main`, `College | Sides`, `Research`). Do not write events automatically or set a `location` unless requested.
- Grid durations are user-entered and editable in `_AddTaskSheet` (no unprompted estimator).
- Next Vault work: implement editable semi-monthly cycle dates (1–15, 16–end) and the H-1 payout day rule (14th / 29th–30th: 1 dinner remaining, no extra daily Gojek), then calculate daily allowance and rollover.
- Next Grid work: timeboxing schedule generator (including past-midnight sessions and breaks) and explicit-review Google Calendar sync.

## Suggested skills

- Use `ponytail` before coding for minimal changes and a concise explanation.
- Use `diagnosing-bugs` if on-device behavior fails.
- Use `grilling` to pressure-test unresolved product or design decisions.
