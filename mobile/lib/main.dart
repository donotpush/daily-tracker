import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'data/db.dart';
import 'screens/fast_screen.dart';
import 'screens/history_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/today_screen.dart';
import 'services/notify.dart';
import 'services/platform.dart';
import 'state.dart';
import 'ui/common.dart';
import 'util/format.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting(locale);
  await Notifier.init(await PlatformBridge.timeZone());
  try {
    final state = AppState(await AppDb.open());
    await state.reload();
    runApp(TrackerApp(state: state));
    state.refreshHealth();
  } catch (e) {
    runApp(MaterialApp(home: Scaffold(body: Center(child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text('Could not open the database.\n$e', textAlign: TextAlign.center),
    )))));
  }
}

class TrackerApp extends StatelessWidget {
  const TrackerApp({super.key, required this.state});

  final AppState state;

  ThemeData _theme(Brightness b) {
    final scheme = ColorScheme.fromSeed(seedColor: Palette.fastSeed, brightness: b, primary: b == Brightness.light ? Palette.fastSeed : null);
    return ThemeData(
      colorScheme: scheme,
      brightness: b,
      scaffoldBackgroundColor: b == Brightness.light ? const Color(0xFFFAFAF7) : const Color(0xFF0D0F12),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: b == Brightness.light ? Colors.white : const Color(0xFF171A1F),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: b == Brightness.light ? const Color(0xFFE7E6E1) : const Color(0xFF262A31)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'Daily Tracker',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: const HomeShell(),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      final st = AppScope.of(context, listen: false);
      st.reload();
      st.refreshHealth();
    }
  }

  void _go(int i) => setState(() => _tab = i);

  @override
  Widget build(BuildContext context) {
    final pages = [
      TodayScreen(onOpenFast: () => _go(1), onOpenHistory: () => _go(2), onOpenSettings: () => _go(3)),
      const FastScreen(),
      const HistoryScreen(),
      const SettingsScreen(),
    ];
    return Scaffold(
      body: SafeArea(bottom: false, child: pages[_tab]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _go,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.timer_outlined), selectedIcon: Icon(Icons.timer), label: 'Fast'),
          NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart), label: 'History'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}
