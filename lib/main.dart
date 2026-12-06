import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'calendar_sync.dart';
import 'cycle_store.dart';
import 'grid_dashboard.dart';
import 'settings_page.dart';
import 'task_store.dart';
import 'vault_page.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Grid & Vault',
      theme: buildLabBenchTheme(),
      home: const MyHomePage(title: 'Grid & Vault'),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            key: const Key('app-settings-button'),
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: _openSettings,
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          VaultPage(store: _cycleStore, reloadToken: _vaultReloadToken),
          GridDashboard(
            store: _taskStore,
            reloadToken: _gridReloadToken,
            calendarSyncService: _calendarSyncService,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() => _selectedIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet),
            label: 'Vault',
          ),
          NavigationDestination(icon: Icon(Icons.grid_view), label: 'Grid'),
        ],
      ),
    );
  }
}
