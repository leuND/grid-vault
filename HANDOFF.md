# Grid & Vault handoff

## Project context

- Flutter/Dart, Android-first. Local Git repository initialized in this workspace (`git log` / `git diff` available).
- The user wants focused milestones followed by a beginner-friendly explanation of what changed and what to test. They chose Flutter to learn it; do not silently switch to Kotlin-native.
- Adapted GRID & VAULT product prompts are saved in `docs/PROMPTS.md`.
- Keep personal values editable in-app; do not hard-code them.

## Current implementation

**Theme & Universal Settings (`lib/app_theme.dart`, `lib/settings_page.dart`)**

- **Lab Bench** palette from the user's GSM Figma (`2 · Identity`): Lab Paper `#F2EFE6`, Graphite Ink `#1E2124`, Deep Indigo `#3F4A7A`, Fog Blue `#DCE3EA`, Field Olive `#5A6630`, Steel Grey `#6E737A`, Copper Trace `#B5703A` (no default purple).
- Universal `SettingsPage` opened from `MyHomePage` top app bar (`Key('app-settings-button')`), containing:
  - **Vault:** `Cycle & fixed commitments` (`CycleSettingsPage`), and `Cycle dates & H-1 rules` (`CycleDatesSettingsPage`).
  - **Grid:** `Google Calendar sync` (`CalendarSyncSettingsPage`), `Work hours & late-night mode` (`PlannerSettingsPage`), plus placeholder for `Duration presets`.

**Vault — Cycle Settings, cycle dates / H-1 / daily allowance, spending fixes, and category classes**

- IDR whole-integer entry with Indonesian dot grouping (`lib/money.dart`).
- Semi-monthly cycle dates & H-1 payout rule (`lib/cycle_dates.dart`): detects Cycle 1 / Cycle 2, treats payout day (`14th` or month-end) as H-1 (`1 dinner today`), and computes whole-Rupiah `Rp/day` (`dailyAllowanceRupiah`) shown in the hero card alongside cycle status.
- `Set up this cycle` lives in `CycleSettingsPage` (`lib/settings_page.dart`), with editable **Default starting cycle funds**, **Use default for new cycle**, **Money available this cycle**, **Fixed commitments** (per-commitment `Every cycle` / `Cycle 1` / `Cycle 2` chips), and a separate **Jago pockets (Cycle 1)** section (monthly savings & emergency set-asides deducted only when Cycle 1 is active). Once saved, the onboarding prompt card hides from `VaultPage`.
- SQLite schema v5 (`lib/cycle_store.dart`) adds `default_funds`, `cycle2_payout_day`, and `h1_rule_enabled` on `cycle`, `kind` (`fixedCommitment` vs `jagoPocket`) and `cycle_scope` (`everyCycle`, `cycle1`, `cycle2`) on `commitments`, `kind` (`adjustable` vs `normal`) on `budget_categories`, `saveCycleRules(...)`, and `deleteExpense(id)`.
- **Log spending** fixes: category dropdown stays enabled whenever saved categories exist (even after unsaved slider edits), and each logged expense row has a delete button (`deleteExpense`) that restores remaining balance.
- **Adjust budgets** fixes: **Adjustable** (capped, independent slider + synced `Budget amount` `TextField`) vs **Normal** (no per-category cap, spends from remaining cycle money), plus a dedicated **Save budgets** button.
- **Cycle rollover:** **New cycle** sheet (`_NewCycleSheet` via `CycleStore.startNewCycle`) resets daily spending with an optional leftover rollover while keeping rules, commitments, and categories.

**Grid — Task entry, week navigation, day timeboxing planner, batch parser & unified Google Calendar sync**

- `TaskStore` (`lib/task_store.dart`, `grid_tasks.db` v5) persists `GridTask` items (`fixedClass` or `flexibleTask`, `TaskCalendar` tag, `googleEventId`/`googleCalendarId`, and UTC `updatedAt` preserved across `setDone`) and `PlannerSettings`, with `add`, `update`, `setDone`, `delete`, and `setCalendarSyncLink` (supporting unlinking).
- `buildDayPlan` (`lib/day_planner.dart`) deterministically locks fixed classes and external busy blocks, fits flexible tasks into earliest open gaps with short transition breaks, and supports `allowPastMidnight` (`(+1d)` after 00:00) or `unscheduled` overflow.
- `lib/task_parser.dart` parses pasted multi-line or `;`-separated lists offline (`for`/`selama` duration stripping, explicit clock times & fallback time-of-day phrases like `at the morning`/`afternoon`/`at night`/`tonight`/`late night`, EN/ID relative dates, and 5-tier `TaskCalendar` inference prioritizing Research/Sides/College Main over `fixedClass`).
- `lib/calendar_sync.dart` maps `TaskCalendar` strictly to the 4 allowed calendars (`Main Schedule`, `College | Main`, `College | Sides`, `Research`), builds event drafts excluding breaks/matching remote events and never setting `location`, reads/parses Google Calendar `updated` timestamps, reconciles linked tasks with **newest-timestamp-wins** (`reconcileSyncedTasksWithRemote`, `pullAndReconcileCalendar`; remote-delete unlinks locally), and handles Google Calendar v3 REST `PATCH`/`POST`/`DELETE`.
- `GridDashboard` (`lib/grid_dashboard.dart`) has `Add a task`, tap-to-edit (`_AddTaskSheet` preserves `googleEventId`/`googleCalendarId` & plotted `startMinutes`, and exposes `Set time` on flexible tasks to pin a start time), `Paste list` (`_BatchPlanSheet` with per-item calendar switcher), `Upcoming` tasks, prev/next week arrows + task dots, consistent **Calendar** event list (all timed Google Calendar events for the selected day; editing propagates to linked local tasks), unified **Sync** (`Key('grid-sync-calendar')` and `Key('schedule-sync-calendar')` pull & reconcile first and only open `_CalendarReviewSheet` when local unsynced/local-newer items exist), synced-task delete prompt (`Local only` vs `Delete both`), and `_FullDaySchedulePage`.
- Live Google sign-in & Calendar sync on Android works with the user's Testing-mode Android OAuth Client ID (`com.example.grid_vault` + debug SHA-1).

## Important files

- Product reference: `docs/PROMPTS.md`
- Living code walkthrough: `docs/WALKTHROUGH.md`
- App shell & Vault UI: `lib/main.dart`, `lib/vault_page.dart`, `lib/app_theme.dart`, `lib/settings_page.dart`
- Vault logic: `lib/cycle_store.dart`, `lib/cycle_dates.dart`, `lib/money.dart`
- Grid UI & planner: `lib/grid_dashboard.dart`, `lib/task_store.dart`, `lib/day_planner.dart`, `lib/calendar_sync.dart`, `lib/task_parser.dart`
- Tests: `test/widget_test.dart`, `test/cycle_store_test.dart`, `test/cycle_dates_test.dart`, `test/money_test.dart`, `test/grid_dashboard_test.dart`, `test/task_store_test.dart`, `test/day_planner_test.dart`, `test/calendar_sync_test.dart`, `test/task_parser_test.dart`
- SQLite dependencies: `pubspec.yaml`

## Verification

Most recent results:

- `flutter test`: passed, 98 tests (`calendar_sync_test.dart`, `cycle_dates_test.dart`, `cycle_store_test.dart`, `day_planner_test.dart`, `grid_dashboard_test.dart`, `money_test.dart`, `task_parser_test.dart`, `task_store_test.dart`, `widget_test.dart`)
- `flutter analyze`: `No issues found!`
- `dart format --set-exit-if-changed lib test`: clean (`Formatted 21 files (0 changed)`)

## Product decisions and next work

- **Calendar sync conflict rule:** **Newest `updatedAt` timestamp wins** (`reconcileSyncedTasksWithRemote`). Checking a task done (`setDone`) does not bump `updatedAt`; deleting an event remotely unlinks `googleEventId` locally rather than silently deleting the local task. Calendar writes still require explicit review/publish via `_CalendarReviewSheet`, target only the 4 calendars in `docs/PROMPTS.md` (`Main Schedule`, `College | Main`, `College | Sides`, `Research`), and never populate `location` unless requested.
- Grid durations are user-entered and editable in `_AddTaskSheet` (no unprompted estimator).
- Next work: install & test on phone (Vault rollover + unified Sync + parser fixes), then optionally add Option C Step 2 (**Smart Plan with Gemini** + Settings API key) or **Settings-editable duration presets**.

## Suggested skills

- Use `ponytail` before coding for minimal changes and a concise explanation.
- Use `diagnosing-bugs` if on-device behavior fails.
- Use `grilling` to pressure-test unresolved product or design decisions.
