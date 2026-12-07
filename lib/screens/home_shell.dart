import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'documents_screen.dart';
import 'print_screen.dart';
import 'printers_screen.dart';
import 'settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  AppState? _state;
  int _seenShared = 0;

  late final List<Widget> _pages = [
    PrintScreen(onOpenPrinters: () => _select(1)),
    const PrintersScreen(),
    const DocumentsScreen(),
    const SettingsScreen(),
  ];

  void _select(int index) {
    setState(() => _index = index);
    // 切回打印页时顺便核对一次网络，用户可能刚关掉 Wi-Fi。
    if (index == 0) _state?.refreshNetwork();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    if (identical(state, _state)) return;
    _state?.removeListener(_onStateChanged);
    _state = state..addListener(_onStateChanged);
    _seenShared = state.sharedTick;
  }

  @override
  void dispose() {
    _state?.removeListener(_onStateChanged);
    super.dispose();
  }

  /// 从微信 / QQ 分享进来后，直接回到「打印」页看当前文件。
  void _onStateChanged() {
    final tick = _state?.sharedTick ?? 0;
    if (tick == _seenShared) return;
    _seenShared = tick;
    if (_index != 0) setState(() => _index = 0);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.8),
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _select,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.print_outlined),
              selectedIcon: Icon(Icons.print_outlined),
              label: '打印',
            ),
            NavigationDestination(
              icon: Icon(Icons.router_outlined),
              selectedIcon: Icon(Icons.router_outlined),
              label: '打印机',
            ),
            NavigationDestination(
              icon: Icon(Icons.folder_outlined),
              selectedIcon: Icon(Icons.folder_outlined),
              label: '文件',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_outlined),
              label: '设置',
            ),
          ],
        ),
      ),
    );
  }
}
