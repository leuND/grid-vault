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
  - **Vault:** `Cycle & fixed commitments` (`CycleSettingsPage`), plus placeholder for `Cycle dates & H-1 rules`.
  - **Grid:** Placeholders for `Google Calendar sync`, `Work hours & late-night mode`, and `Duration presets`.

**Vault — Cycle Settings, spending fixes, and category classes**

- IDR whole-integer entry with Indonesian dot grouping (`lib/money.dart`).
- `Set up this cycle` lives in `CycleSettingsPage` (`lib/settings_page.dart`), with editable **Default starting cycle funds**, **Use default for new cycle**, **Money available this cycle**, and **Fixed commitments**. Once saved, the onboarding prompt card hides from `VaultPage`.
- SQLite schema v3 (`lib/cycle_store.dart`) adds `default_funds` on `cycle`, `kind` (`adjustable` vs `normal`) on `budget_categories`, and `deleteExpense(id)`.
- **Log spending** fixes: category dropdown stays enabled whenever saved categories exist (even after unsaved slider edits), and each logged expense row has a delete button (`deleteExpense`) that restores remaining balance.
- **Adjust budgets** fixes: **Adjustable** (capped, independent slider + synced `Budget amount` `TextField`) vs **Normal** (no per-category cap, spends from remaining cycle money), plus a dedicated **Save budgets** button.
- Cycle dates/ranges, H-1 payout rule, and automatic rollover are not implemented yet.

**Grid — Task entry, visibility, and week navigation**

- `TaskStore` (`lib/task_store.dart`) persists `GridTask` items (`fixedClass` with date + start time + duration, or `flexibleTask` with date + duration) in `grid_tasks.db`.
- `GridDashboard` (`lib/grid_dashboard.dart`) has a tappable `Add a task` card (`_AddTaskSheet`), auto-jumps to newly saved task's date/week with a confirmation `SnackBar`, shows an **Upcoming** task list (future tasks after selected date with dates in subtitles), prev/next week arrows + task indicator dots in `Calendar`, a live `Today` preview card, and `_FullDaySchedulePage` synced with dashboard state.
- Schedule generation (timeboxing, past-midnight allocation), duration estimates, and user-reviewed Google Calendar sync (`Main Schedule`, `College | Main`, `College | Sides`, `Research`) are not implemented yet.

## Important files

- Product reference: `docs/PROMPTS.md`
- App shell & Vault UI: `lib/main.dart`, `lib/app_theme.dart`, `lib/settings_page.dart`
- Vault logic: `lib/cycle_store.dart`, `lib/money.dart`
- Grid UI & task store: `lib/grid_dashboard.dart`, `lib/task_store.dart`
- Tests: `test/widget_test.dart`, `test/cycle_store_test.dart`, `test/money_test.dart`, `test/grid_dashboard_test.dart`, `test/task_store_test.dart`
- SQLite dependencies: `pubspec.yaml`

## Verification

Most recent results:

- `flutter test`: passed, 32 tests (`cycle_store_test.dart`, `task_store_test.dart`, `money_test.dart`, `grid_dashboard_test.dart`, `widget_test.dart`)
- `flutter analyze`: `No issues found!`
- `dart format --set-exit-if-changed lib test`: clean (`Formatted 12 files (0 changed)`)

## Product decisions and next work

- Calendar changes require explicit publish/review. Use only the 4 calendars in `docs/PROMPTS.md` (`Main Schedule`, `College | Main`, `College | Sides`, `Research`). Do not write events automatically or set a `location` unless requested.
- Grid durations are user-entered and editable in `_AddTaskSheet` (no unprompted estimator).
- Next work (Depth-First option 2): confirm on-phone polish of Lab Bench palette, Universal Settings, and Grid Upcoming/week nav, then proceed to next milestone (Vault semi-monthly cycle dates + H-1 rule + `Rp/day`, or Grid timeboxing).

## Suggested skills

- Use `ponytail` before coding for minimal changes and a concise explanation.
- Use `diagnosing-bugs` if on-device behavior fails.
- Use `grilling` to pressure-test unresolved product or design decisions.
