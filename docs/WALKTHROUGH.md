# Grid & Vault — Code Walkthrough & Flutter Survival Guide

This document explains how **Grid & Vault** works from the ground up, written specifically if you are coming from **Python basics** and want to *understand* Dart and Flutter rather than memorize syntax.

> **How to learn Flutter without memorizing everything:**
> Nobody memorizes every Flutter widget or class parameter. Instead, learn **3 things**:
> 1. **How Dart differs from Python** (types, null safety, `final`/`const`, `async`/`await`).
> 2. **The 4 lifecycle functions** of a screen (`initState`, `build`, `didUpdateWidget`, `dispose`).
> 3. **A small "cookbook" of ~15 widgets** that almost every screen is built from (`Scaffold`, `Column`, `Row`, `Padding`, `Container`, `TextField`, `FilledButton`, etc.).
>
> Everything else you look up (or inspect in existing files like [vault_page.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/vault_page.dart) and [grid_dashboard.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/grid_dashboard.dart)) while building real features.

---

## 1. Python → Dart Translator

Dart looks like a mix of Python and C/Java/JS. Once you recognize a few punctuation differences, you can read any file in `lib/`.

### Variables: `final`, `const`, `var`, and `late`

| Python | Dart | Meaning |
| --- | --- | --- |
| `x = 10` | `var x = 10;` | Mutable variable (type inferred as `int`). |
| `x = 10` (never reassigned) | `final x = 10;` | **Assigned once** at runtime, then cannot be reassigned. Prefer `final` by default. |
| Constant known at compile time | `const x = 10;` | Baked in before the app even runs (e.g. `const EdgeInsets.all(16)`). Faster in Flutter! |
| Defined now, set in `initState` | `late DateTime _date;` | Promises Dart: *"Trust me, I will assign this before I read it."* |

> **Rule of thumb:** Put `const` on widgets/values that never change (`const SizedBox(height: 16)`), `final` on local variables and widget fields, and only drop `final` when a variable gets reassigned (`int total = 0;`).

---

### Null Safety: `int?`, `??`, `?.`, and `!`

In Python, any variable can suddenly be `None`, causing `AttributeError: 'NoneType' object...` at runtime. Dart stops that at compile time:

- `int count` → **Can NEVER be `null`.**
- `int? count` → **Nullable.** Might hold an `int` or `null`.
- `a ?? b` → Python's `a if a is not None else b`. Example: `int.tryParse(text) ?? 0`.
- `user?.name` → Safe access: returns `null` if `user` is `null` instead of crashing.
- `value!` → *"I guarantee this is not `null` right now."* (Throws an error if you're wrong — avoid unless you just checked `if (value != null)`).

---

### Privacy: `_name` actually hides things

In Python, `_helper()` is just a polite hint ("please treat as private").
In Dart, **starting any class, field, or method with `_` makes it strictly private to that `.dart` file**:

- `VaultPage` (in `vault_page.dart`) → public, `main.dart` can import and use it.
- `_VaultPageState` and `_loadCycle()` → private to `vault_page.dart`. Other files cannot see them.

---

### Functions, Lambdas, and Operators

| Concept | Python | Dart |
| --- | --- | --- |
| Return type & args | `def add(a: int, b: int) -> int:` | `int add(int a, int b) { return a + b; }` |
| No return value | `def log(msg: str) -> None:` | `void log(String msg) { ... }` |
| One-line function (`=>`) | `lambda x: x * 2` | `(x) => x * 2` or `int dbl(int x) => x * 2;` |
| Integer floor division | `a // b` | `a ~/ b` (seen in `dailyAllowanceRupiah` in [cycle_dates.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/cycle_dates.dart)) |
| Ternary expression | `"Yes" if ok else "No"` | `ok ? 'Yes' : 'No'` |
| String formatting | `f"Rp {amount}"` | `'Rp $amount'` or `'${task.durationMinutes}m'` |
| Collection `for` / `if` inside lists | `[dropdown(c) for c in calendars]` | `[for (final c in TaskCalendar.values) DropdownMenuItem(...)]` |

---

### Classes & Named Parameters (`required this.x`)

In Python, a dataclass or `__init__` sets `self.x = x`. Dart has a shorthand right inside the constructor parameters:

```dart
class ScheduleBlock {
  const ScheduleBlock({
    required this.kind,
    required this.startMinutes,
    this.task, // optional, defaults to null because of ? on the field
  });

  final ScheduleBlockKind kind;
  final int startMinutes;
  final GridTask? task;
}
```

- Curly braces `{ ... }` around constructor/function parameters mean **named arguments** (`ScheduleBlock(kind: ..., startMinutes: ...)`), so order doesn't matter and call sites are readable.
- `required` means the caller must pass it.
- `this.kind` automatically assigns the argument to `final ScheduleBlockKind kind`.
- `copyWith(...)` (seen on `GridTask` in [task_store.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/task_store.dart)) is Dart's standard pattern for making an updated copy of an immutable (`final`-fields) object: `task.copyWith(isDone: true)`.

---

### `enum` and `switch`

An `enum` is a fixed list of choices, like `TaskKind.fixedClass` vs `TaskKind.flexibleTask` in [task_store.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/task_store.dart), or `BudgetCategoryKind.adjustable` vs `BudgetCategoryKind.normal` in [cycle_store.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/cycle_store.dart).

Dart checks that a `switch` handles every enum case, so if you add a new option later, the compiler tells you every place that needs updating.

---

### `Future`, `async`, and `await`

Reading/writing SQLite (`CycleStore`, `TaskStore`) takes a few milliseconds. If Flutter froze the UI thread while reading disk, animations would stutter. So database methods return a `Future<T>` ("a value that will finish arriving shortly"):

```dart
Future<void> _loadTasks() async {
  final tasks = await widget.store.loadAll();
  if (!mounted) return;
  setState(() {
    _tasks = tasks;
  });
}
```

- Mark the function `async`, wrap the return type in `Future<...>`, and put `await` in front of disk/database calls.
- Sometimes you'll see `unawaited(...)` (like in `dispose()` or button callbacks): it explicitly tells Dart *"start this `Future` without waiting for it here."*

---

## 2. How Flutter Widgets & Lifecycle Functions Work

In Flutter, **the UI is just a tree of `Widget` objects returned by a `build()` function**. When data changes, you don't manually mutate `"label.text = ..."`. Instead, you update your state variables inside `setState(() { ... })`, and Flutter re-runs `build()` to draw the updated UI.

### `StatelessWidget` vs `StatefulWidget`

| Type | When to use it | Example in `grid_vault` |
| --- | --- | --- |
| **`StatelessWidget`** | Pure display — depends only on the arguments passed into its constructor. Has only `build()`. | `MyApp` ([main.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/main.dart)), `_TodayPreview`, `_WeekPreview`, `_TaskListTile` ([grid_dashboard.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/grid_dashboard.dart)) |
| **`StatefulWidget`** | Holds **mutable state** (text controllers, loaded SQLite rows, toggle switches, loading flags) that changes while the widget is on screen. | `MyHomePage` ([main.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/main.dart)), `VaultPage` ([vault_page.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/vault_page.dart)), `GridDashboard` & `_AddTaskSheet` ([grid_dashboard.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/grid_dashboard.dart)), `SettingsPage` ([settings_page.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/settings_page.dart)) |

A `StatefulWidget` always has **two classes**:
1. The outer **Widget** (immutable configuration passed from the parent, e.g., `class GridDashboard extends StatefulWidget`).
2. The inner **State** (long-lived object holding the changeable data, e.g., `class _GridDashboardState extends State<GridDashboard>`). Inside `State`, you access the outer widget's props via `widget.store` or `widget.reloadToken`.

---

### The 4 Lifecycle Functions (You Only Need These 4)

```text
Widget inserted into tree
        │
        ▼
  1. initState()          <-- Runs ONCE at start. Load SQLite, init controllers.
        │
        ▼
  2. build(context)  ◄─────── Runs on start + every setState() + every parent rebuild.
        ▲                     NEVER do database writes or slow I/O inside build()!
        │
  3. didUpdateWidget(old) <-- Runs when parent passes NEW props (e.g. reloadToken changed).
        │
        ▼
  4. dispose()            <-- Runs ONCE when removed. Dispose controllers, close stores.
```

Let's see how **Grid & Vault** actually uses each of these 4 functions:

1. **`initState()`** — Setup once when the screen opens:
   - In `_AddTaskSheetState` ([grid_dashboard.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/grid_dashboard.dart)), `initState()` reads `widget.initialTask` (if editing an existing task) and fills `_titleController`, `_durationController`, `_kind`, `_date`, `_startTime`, and `_calendar`.
   - In `_GridDashboardState` and `_VaultPageState`, `initState()` triggers the initial `_loadTasks()` / `_loadCycle()` call.

2. **`build(BuildContext context)`** — Describe the UI right now:
   - Purely reads your state variables (`_tasks`, `_loading`, `_plan`, etc.) and returns widgets.
   - Calling `setState(() { _selectedDate = day; })` tells Flutter: *"Data changed, please schedule `build()` again."*

3. **`didUpdateWidget(covariant MyWidget oldWidget)`** — React when the parent hands you new settings/signals:
   - In [main.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/main.dart), when you save changes in `SettingsPage`, `MyHomePage` increments `_vaultReloadToken` and `_gridReloadToken`.
   - `VaultPage` and `GridDashboard` compare `if (widget.reloadToken != oldWidget.reloadToken)` in `didUpdateWidget()` and reload from SQLite immediately!

4. **`dispose()`** — Clean up resources so there are no memory/file leaks:
   - Every `TextEditingController` (like `_titleController.dispose()` and `_durationController.dispose()`) must be disposed when its sheet/page closes.
   - `MyHomePage.dispose()` calls `unawaited(_cycleStore.close())` and `unawaited(_taskStore.close())`.

---

### Three Helper Concepts You Will See Everywhere

- **`BuildContext context`**: A handle telling a widget *"where you sit in the widget tree"*. You use `context` to climb up and read shared things like your theme (`Theme.of(context)`), screen size, snackbars (`ScaffoldMessenger.of(context)`), or navigation (`Navigator.of(context).pop()`).
- **`if (!mounted) return;`**: Because `await widget.store.loadAll()` takes time, the user might close the screen *before* the database replies. Checking `mounted` ensures you don't call `setState()` or use `context` on a dead screen.
- **`Key('some-name')`**: Optional ID tag on a widget (`key: const Key('task-duration-input')`). Flutter uses keys internally to track widgets, and our widget tests in `test/` use `find.byKey(...)` to tap buttons and type text reliably.

---

## 3. Flutter Widget Cookbook (What We Use in This App)

Instead of memorizing widgets, bookmark this table — **90% of `grid_vault` is built from these**:

### Layout & Spacing

| Widget | What it does | Example in `grid_vault` |
| --- | --- | --- |
| `Column` / `Row` | Stack children vertically (`Column`) or horizontally (`Row`). | Almost every card & form. |
| `Expanded` | Inside a `Row`/`Column`, *"take all remaining space"*. Prevents text overflow errors! | Task title + subtitle inside `_TaskListTile` ([grid_dashboard.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/grid_dashboard.dart)). |
| `SizedBox(height: 16)` | Fixed empty gap (or fixed width/height box). | Between form inputs in `_AddTaskSheet`. |
| `Padding` | Adds inner breathing room around one child (`EdgeInsets.all(16)` or `EdgeInsets.symmetric(...)`). | Cards and page bodies. |
| `Wrap` | Like `Row`, but **wraps to the next line** automatically if items don't fit horizontally. | Great for preset chips (`ChoiceChip`)! |
| `ListView` / `SingleChildScrollView` | Makes content scrollable vertically when it's taller than the phone screen. | `VaultPage`, `GridDashboard`, `SettingsPage`. |
| `SafeArea` | Keeps content away from phone notches and bottom gesture bars. | `_AddTaskSheet` in [grid_dashboard.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/grid_dashboard.dart). |
| `Container` / `Card` | Box with padding, background color, border, and rounded corners (`BorderRadius.circular(...)`). | Hero cards (`Today`, `Money left this cycle`). |

### Inputs, Buttons & Feedback

| Widget | What it does | Example in `grid_vault` |
| --- | --- | --- |
| `TextField` | Text/number box controlled by a `TextEditingController`. | Duration input (`_durationController`), amount spent, task title. |
| `SegmentedButton` | Multi-option pill toggle (`Fixed class` / `Flexible task`, `Log spending` / `Adjust budgets`). | `VaultPage`, `_AddTaskSheet`. |
| `ChoiceChip` | Tappable pill chip with `label`, `selected` (bool), and `onSelected` callback. | Ideal for duration presets (`30m`, `60m`, `90m`, `120m`). |
| `DropdownButtonFormField` | Dropdown selector inside a bordered form box. | Calendar picker (`Main Schedule`, `College \| Main`, etc.) and Vault spending category. |
| `Switch` / `SwitchListTile` | On/off toggle. | `H-1 payout day rule` & `Allow past-midnight blocks` in [settings_page.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/settings_page.dart). |
| `FilledButton` / `OutlinedButton` / `IconButton` | Primary solid button / bordered secondary button / icon-only button (`Icons.delete_outline`). | `Save`, date picker button, delete task icon. |
| `InkWell` | Makes any card or row tappable with a Material ripple effect (`onTap: () => ...`). | Tapping a task card in `_TaskListTile` opens the edit sheet. |
| `Checkbox` | Done/undone square. | Checking off a task in Grid or Today's schedule. |

### Screens, Tabs & Popups

| Widget | What it does | Example in `grid_vault` |
| --- | --- | --- |
| `Scaffold` | Page skeleton: top `AppBar`, `body`, and optional `bottomNavigationBar`. | `MyHomePage`, `_FullDaySchedulePage`, `SettingsPage`. |
| `IndexedStack` | Holds multiple tab pages in memory at once without losing scroll position when switching tabs. | `VaultPage` (index 0) and `GridDashboard` (index 1) in [main.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/main.dart). |
| `Navigator.push` / `.pop` | Opens a new full screen on top (`push`) or closes it (`pop`). | Opening `SettingsPage` or `_FullDaySchedulePage`. |
| `showModalBottomSheet` | Slides a form sheet up from the bottom of the screen. | `_AddTaskSheet` for adding/editing tasks. |
| `ScaffoldMessenger.of(context).showSnackBar(...)` | Shows a brief banner message at the bottom (errors or confirmations). | Database error messages & save confirmations. |

---

## 4. Architecture: The 3-Layer Split

Even as features grow, every part of **Grid & Vault** follows the same 3-layer split so math and rules are easy to test without launching a phone:

```text
┌──────────────────────────────────────────────────────────┐
│  1. Pure Logic (No Flutter UI, No SQLite)                │
│     • money.dart       • cycle_dates.dart                │
│     • day_planner.dart • task_parser.dart                │
└───────────────────────────▲──────────────────────────────┘
                            │ imports & calls
┌───────────────────────────┴──────────────────────────────┐
│  2. Persistence / Stores (SQLite via sqflite)            │
│     • cycle_store.dart (grid_vault.db)                   │
│     • task_store.dart  (grid_tasks.db)                   │
└───────────────────────────▲──────────────────────────────┘
                            │ passes stores down
┌───────────────────────────┴──────────────────────────────┐
│  3. UI / Screens (Flutter Material 3 + LabBenchColors)   │
│     • main.dart         • app_theme.dart                 │
│     • vault_page.dart   • grid_dashboard.dart            │
│     • settings_page.dart                                 │
└──────────────────────────────────────────────────────────┘
```

### App Shell & Cross-Tab Reloading ([main.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/main.dart))

- `MyHomePage` owns one shared `CycleStore` (`_cycleStore`) and one shared `TaskStore` (`_taskStore`), passing them into `VaultPage` and `GridDashboard` inside an `IndexedStack`.
- Switching between **Vault** and **Grid** preserves each tab's state.
- When the gear icon opens `SettingsPage` and you change cycle dates, starting funds, or planner hours, `MyHomePage` bumps `_vaultReloadToken` / `_gridReloadToken` so both tabs reload fresh data from SQLite via `didUpdateWidget()`.
- On teardown, `MyHomePage.dispose()` closes both stores.

---

## 5. File-by-File Map

### Theme & Shell

- **[app_theme.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/app_theme.dart)**
  - `LabBenchColors`: muted lab-bench palette (`graphiteInk`, `deepIndigo`, `fieldOlive`, `mossLight`, `mutedPeriwinkle`, `finBlue`, `labPaper`, `fogBlue`, `benchBlack`, `steelGrey`, `copperTrace`, `cardSurface`).
  - `buildLabBenchTheme()`: builds the Material 3 `ThemeData` (scaffold background, AppBar, cards, chips, segmented buttons, switches, navigation bar).
- **[main.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/main.dart)**
  - `MyApp` and `MyHomePage`: bottom `NavigationBar` (`Vault` / `Grid`), top `AppBar` with gear icon leading to `SettingsPage`.
- **[settings_page.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/settings_page.dart)**
  - `SettingsPage`: hub linking to Cycle & Budgets (`CycleSettingsPage`, `CycleDatesSettingsPage`) and Grid & Planner (`CalendarSyncSettingsPage`, `PlannerSettingsPage`), plus upcoming placeholder row (`Duration presets`).
  - `CycleSettingsPage`: edit `Default starting cycle funds`, `Money available this cycle`, per-cycle `Fixed commitments` (`Every cycle`, `Cycle 1`, `Cycle 2`), and separate `Jago pockets (Cycle 1)` savings/emergency set-asides.
  - `CycleDatesSettingsPage`: toggle `H-1 payout day rule`, edit `Mid-month payout day (H-1)`, preview today's cycle status.
  - `CalendarSyncSettingsPage`: connect/sign out Google account and verify the 4 allowed Grid calendars.
  - `PlannerSettingsPage`: edit `Day start time`, `Short break duration (minutes)`, and `Allow past-midnight blocks`.

### Vault (Cashflow & Budgets)

- **[money.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/money.dart)** *(pure Dart)*
  - `formatRupiah`, `parseRupiah`, `sumRupiah`, `availableRupiah`
  - `RupiahInputFormatter`: formats numeric input with `.` thousands separators as you type, safely rejecting `int` overflow via `int.tryParse`.
- **[cycle_dates.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/cycle_dates.dart)** *(pure Dart)*
  - `CycleRules`, `CycleStatus`, `daysInMonth`, `computeCycleStatus`, `dailyAllowanceRupiah`, `formatShortMonthDay`.
  - Implements Cycle 1 (until mid-month payout day) / Cycle 2 (to month-end) and the `H-1` payout-day rule.
- **[cycle_store.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/cycle_store.dart)** *(SQLite)*
  - `CycleStore` (`grid_vault.db`, v5), `BudgetCategoryKind` (`adjustable`, `normal`), `CommitmentKind` (`fixedCommitment`, `jagoPocket`), `CommitmentCycle` (`everyCycle`, `cycle1`, `cycle2`), and `reservedTotalForCycle(...)`.
  - Methods: `load()`, `save(..., activeCycleNumber)`, `recordExpense(..., activeCycleNumber)`, `deleteExpense()`, `startNewCycle(..., activeCycleNumber)`, `close()`.
  - Prevents deleting an unpersisted/unknown category, cleans up expenses on cycle rollover inside a transaction, applies cycle-scoped commitments & Cycle 1 Jago pockets per active cycle, and enforces cycle funds math cleanly.
- **[vault_page.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/vault_page.dart)** *(UI)*
  - Hero summary card (`Money left this cycle`, `Rp/day`, cycle status), `New cycle` rollover sheet (`_NewCycleSheet` with optional leftover carry-over), `Commitments` (showing `Includes ... Jago` in Cycle 1 when active) & `Recent spending` summary cards, segmented mode switch (`Log spending` / `Adjust budgets`), expense history list with undo/delete, and category budget sliders.
  - Only disposes a `CycleStore` it created itself (`_ownsStore`).

### Grid (Tasks, Deterministic Day Planner & Calendar Sync)

- **[task_store.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/task_store.dart)** *(SQLite)*
  - Models: `TaskKind` (`fixedClass`, `flexibleTask`), `TaskCalendar` (`mainSchedule`, `collegeMain`, `collegeSides`, `research`), `GridTask` (with `copyWith`, `googleEventId`, `googleCalendarId`, UTC `updatedAt`).
  - `TaskStore` (`grid_tasks.db`, v5): `loadAll()`, `add()`, `update()`, `setDone()` (preserves `updated_at`), `delete()`, `setCalendarSyncLink()` (supports linking and unlinking), `loadPlannerSettings()`, `savePlannerSettings()`, `close()`.
  - Uses shared `_prepareTask()` helper to validate and normalize tasks on both `add()` and `update()`.
- **[day_planner.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/day_planner.dart)** *(pure Dart)*
  - Models: `ScheduleBlockKind` (`fixedClass`, `focusSession`, `breakBlock`, `externalEvent`), `PlannerSettings`, `ScheduleBlock`, `DayPlan`.
  - `buildDayPlan(..., externalBusyBlocks: ...)`: pure deterministic scheduler. Places fixed classes and external busy blocks at their exact times, slots incomplete flexible tasks around them using `dayStartMinutes` and `shortBreakMinutes` (respecting `allowPastMidnight` overflow), and provides `formatMinutes24h` / `formatTimeRange`.
- **[calendar_sync.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/calendar_sync.dart)** *(sync engine + Google Calendar v3 client)*
  - Maps `TaskCalendar` strictly to the 4 `allowedCalendarNames` (`Main Schedule`, `College | Main`, `College | Sides`, `Research`).
  - Pure helpers: `buildCalendarDrafts(...)` (excludes breaks & external blocks, skips `inSyncTaskIds` and matching remote events, detects `isUpdate`), `reconcileSyncedTasksWithRemote(...)` (newest-timestamp-wins conflict reconciliation & window-scoped remote-delete unlinking), `externalBlocksForDate(...)`, `filterExternalCalendarEvents(...)` (drops all-day events & deduplicates already-linked local tasks in schedule/Today views), `formatRfc3339Local(...)`, `buildGoogleEventPayload(...)` (never sets `location`).
  - `CalendarSyncService` / `GoogleCalendarSyncService` + `pullAndReconcileCalendar(...)` + `publishCalendarDrafts(...)`.
- **[task_parser.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/task_parser.dart)** *(pure Dart)*
  - `parseBatchTaskInput(...)`: parses bulleted or semicolon-separated multi-line task lists offline — strips leading `for`/`selama` before durations (`2h`, `1.5h`, `1h30m`, `90m`), parses explicit times (`15:30`, `jam 09.00`, `3pm`) and fallback time-of-day phrases (`at the morning`/`pagi`, `noon`/`siang`, `in the afternoon`, `sore`, `tonight`/`evening`/`at night`/`malam` `19:00`, `late night` `22:00`), extracts relative dates (`today`/`hari ini`, `tomorrow`/`besok`, English/Indonesian weekdays), and applies 5-tier `TaskCalendar` inference (checking Research/Sides/College Main keywords before `fixedClass` fallback).
- **[grid_dashboard.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/grid_dashboard.dart)** *(UI)*
  - `GridDashboard` & `_GridDashboardState`: unified `Sync` button (`Key('grid-sync-calendar')`) and schedule `Sync` button (`Key('schedule-sync-calendar')`) run pull-and-reconcile first (newest timestamp wins) and only open `_CalendarReviewSheet` (with `Skip push` / `Publish`) when local unsynced or local-newer changes exist.
  - `_TodayPreview` → displays local tasks + unlinked Google Calendar events (deduplicated) and links to `_FullDaySchedulePage`.
  - `_FullDaySchedulePage`: renders chronological work blocks, breaks, and editable Google Calendar blocks (`_ExternalEventSheet` propagates edits/deletes back to linked local tasks), unified Sync button, and a confirmation prompt (`Local only` vs `Delete both`) when deleting synced tasks.
  - `_TaskEntryCard`, `_BatchPlanSheet` (`Paste list` with per-item calendar switcher chip), & `_TaskListTile`: single-task creation, batch paste-and-preview entry, Today's tasks, `Upcoming` tasks; tap any task (`InkWell`) to edit (`_AddTaskSheet` preserves `googleEventId`/`googleCalendarId` and lets flexible tasks pick a `Set time` to pin a start time), checkbox to mark done, trash icon to delete.
  - `_AddTaskSheet`: modal bottom sheet wrapped in `SafeArea(top: false, ...)` for creating or editing a `GridTask` with quick duration preset chips.
  - `_WeekPreview` & consistent Calendar event list: Mon–Sun weekly strip with dot indicators, all timed Google Calendar events for the selected day (including linked ones, editable inline), and a non-today schedule link.

---

## 6. Local SQLite Schemas

1. **`grid_vault.db` (v5)** — managed by [cycle_store.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/cycle_store.dart):
   - `cycle`: cycle starting default, available funds, and `CycleRules` (`midMonthPayDay`, H-1 rule).
   - `commitments`: fixed recurring bills and Cycle 1 Jago pockets (`kind`: `fixedCommitment`/`jagoPocket`, `cycle_scope`: `everyCycle`/`cycle1`/`cycle2`).
   - `budget_categories`: flexible categories (`Transport`, `Food`, etc.) with `kind` (`adjustable` / `normal`) and budgeted cap.
   - `daily_expenses`: logged expenses linked to a category.

2. **`grid_tasks.db` (v5)** — managed by [task_store.dart](file:///c:/Users/Levovo/Projects/grid_vault/lib/task_store.dart):
   - `tasks`: `id`, `title`, `kind`, `task_date`, `start_minutes`, `duration_minutes`, `is_done`, `calendar`, `google_event_id`, `google_calendar_id`, `updated_at`.
   - `planner_settings`: single-row configuration (`day_start_minutes`, `break_minutes`, `allow_past_midnight`).

---

## 7. Tests Map

Run anytime with `flutter test`:

- [test/money_test.dart](file:///c:/Users/Levovo/Projects/grid_vault/test/money_test.dart) — Rupiah formatting, parsing, subtraction, and overflow protection in `RupiahInputFormatter`.
- [test/cycle_dates_test.dart](file:///c:/Users/Levovo/Projects/grid_vault/test/cycle_dates_test.dart) — Cycle 1/2 date math, `H-1` payout-day behavior, daily allowance calculation.
- [test/cycle_store_test.dart](file:///c:/Users/Levovo/Projects/grid_vault/test/cycle_store_test.dart) — `grid_vault.db` persistence, recording/deleting expenses, cycle rollover (`startNewCycle`), per-cycle commitments & Cycle 1 Jago pockets (`v4→v5` migration).
- [test/day_planner_test.dart](file:///c:/Users/Levovo/Projects/grid_vault/test/day_planner_test.dart) — Fixed-class pinning, `externalBusyBlocks` avoidance, flexible block slotting, short break insertion, past-midnight overflow.
- [test/task_store_test.dart](file:///c:/Users/Levovo/Projects/grid_vault/test/task_store_test.dart) — `grid_tasks.db` CRUD, task validation, `planner_settings` roundtrip, sync link & `updated_at` persistence (`setDone` preservation, unlink, v4→v5 migration).
- [test/calendar_sync_test.dart](file:///c:/Users/Levovo/Projects/grid_vault/test/calendar_sync_test.dart) — Draft filtering, newest-timestamp-wins reconciliation (`reconcileSyncedTasksWithRemote`, `pullAndReconcileCalendar`), `externalBlocksForDate`, `filterExternalCalendarEvents`, RFC3339 timestamps without `location`, create/update-in-place/skip/missing-calendar sync behavior.
- [test/task_parser_test.dart](file:///c:/Users/Levovo/Projects/grid_vault/test/task_parser_test.dart) — Offline multi-line & semicolon batch task parsing (`for`/`selama` duration stripping, clock & time-of-day phrases including `night`/`late night`, dates, 5-tier calendar inference).
- [test/grid_dashboard_test.dart](file:///c:/Users/Levovo/Projects/grid_vault/test/grid_dashboard_test.dart) — Add/edit/complete/delete tasks (preserving sync link on edit, `Set time` on flexible tasks, synced task remote-delete prompt), `Paste list` batch review sheet + calendar switcher, week selector, consistent Calendar card event list, schedule screen, and unified Sync + newest-timestamp-wins pull/review flow.
- [test/widget_test.dart](file:///c:/Users/Levovo/Projects/grid_vault/test/widget_test.dart) — Top-level `MyApp` shell smoke test, Vault cycle setup/budgets/expenses, `CycleSettingsPage` Cycle 1 Jago pockets + per-cycle commitments, and `New cycle` rollover flow.

---

## Update Log

- **2026-12-07 (Vault Per-Cycle Commitments & Jago Pockets + Unified Sync & Parser):** Moved Cycle 1 Bank Jago pockets (`CommitmentKind.jagoPocket`) and per-cycle bill scopes (`Every cycle`, `Cycle 1`, `Cycle 2`) into `CycleSettingsPage` (`grid_vault.db` v5) and added `New cycle` rollover (`CycleStore.startNewCycle`); merged Grid Sync & Publish into one unified `Sync` action with newest-timestamp-wins (`grid_tasks.db` v5), fixed `_AddTaskSheet` link preservation and flexible-task `Set time` picking, showed all timed events in the Calendar card, and added `'for'`/`'selama'`, `'night'`/`'late night'` & 5-tier calendar inference to `task_parser.dart` (`86/86` tests passing, `0` analyzer issues).
- **2026-12-07:** Completed two-way Grid Calendar Sync (`fetchEventsForRange`, `externalBlocksForDate`, `filterExternalCalendarEvents`, `deleteEvent`, `updateExternalEvent`), Today/week external visibility, synced-task delete prompt (`Local only` vs `Delete both`), and `_ExternalEventSheet` (`63/63` tests passing, `0` analyzer issues).
- **2026-12-07 (earlier):** Added Grid Google Calendar sync (`lib/calendar_sync.dart`), `grid_tasks.db` v4 sync links, `CalendarSyncSettingsPage`, and `_CalendarReviewSheet` explicit review & push-only publish (`57/57` tests passing, `0` analyzer issues).
- **2026-12-06:** Expanded into a Python-to-Dart & Flutter learning guide alongside the architecture, file map, schemas, and test map. Covers the post-audit state (52/52 tests passing, 0 analyzer issues): `RupiahInputFormatter` overflow safety, owned `CycleStore` disposal, `SafeArea` + error snackbars in `GridDashboard`, and shared `_prepareTask` validation in `TaskStore`.
