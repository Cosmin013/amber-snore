import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/amber_icons.dart';
import 'history_screen.dart';
import 'home_screen.dart';

/// Top-level layout: "Home" and "History" tabs with a bottom navigation bar.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // Each tab draws its own background behind the see-through nav bar, and
    // gets the bar's height as bottom padding.
    final tabs = MediaQuery(
      data: mq.copyWith(
        padding: mq.padding.copyWith(
          bottom: mq.padding.bottom + _AmberNavBar.height,
        ),
      ),
      child: IndexedStack(
        index: _index,
        sizing: StackFit.expand,
        children: [
          HomeScreen(onShowHistory: () => setState(() => _index = 1)),
          const HistoryScreen(),
        ],
      ),
    );
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: tabs),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _AmberNavBar(
              index: _index,
              onSelect: (i) => setState(() => _index = i),
            ),
          ),
        ],
      ),
    );
  }
}

class _AmberNavBar extends StatelessWidget {
  const _AmberNavBar({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  /// Height above the system navigation area.
  static const height = 66.0;

  @override
  Widget build(BuildContext context) {
    Widget item(int i, String label, Widget Function(Color) icon) {
      final selected = i == index;
      final color = selected ? AmberColors.accent : AmberColors.navInactive;
      return Semantics(
        selected: selected,
        button: true,
        child: InkResponse(
          onTap: () => onSelect(i),
          radius: 40,
          child: SizedBox(
            width: 88,
            height: 52,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon(color),
                const SizedBox(height: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: SizedBox(
        height: height,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            item(0, 'Home', (c) => MoonIcon(size: 22, color: c)),
            item(1, 'History', (c) => BarsIcon(size: 22, color: c)),
          ],
        ),
      ),
    );
  }
}
