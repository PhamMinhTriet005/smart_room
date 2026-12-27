import 'package:material_ui/material_ui.dart';

import '../state/smart_room_controller.dart';
import '../widgets/high_temp_banner.dart';
import 'alerts_screen.dart';
import 'charts_screen.dart';
import 'dashboard_screen.dart';
import 'settings_screen.dart';

/// Root 4-tab Material 3 navigation shell.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final SmartRoomController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final activeAlarms = ctrl.activeUnacknowledgedAlarmCount;

        return Scaffold(
          appBar: AppBar(
            title: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'SmartRoom',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  ctrl.settings.connectionMode.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                onPressed: ctrl.isRefreshing ? null : ctrl.refreshNow,
                tooltip: 'Refresh now',
                icon: ctrl.isRefreshing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh),
              ),
            ],
          ),
          body: Column(
            children: [
              if (ctrl.shouldShowHighTempBanner)
                HighTempBanner(
                  temperature: ctrl.snapshot?.temperature,
                  onViewAlerts: () => setState(() => _selectedIndex = 2),
                  onDismiss: ctrl.dismissBanner,
                ),
              Expanded(
                child: IndexedStack(
                  index: _selectedIndex,
                  children: [
                    DashboardScreen(
                      controller: ctrl,
                      onShowMessage: _showSnackBar,
                    ),
                    ChartsScreen(controller: ctrl),
                    AlertsScreen(
                      controller: ctrl,
                      onShowMessage: _showSnackBar,
                    ),
                    SettingsScreen(
                      controller: ctrl,
                      onShowMessage: _showSnackBar,
                    ),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (index) {
              setState(() => _selectedIndex = index);
            },
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.dashboard_outlined),
                selectedIcon: Icon(Icons.dashboard),
                label: 'Dashboard',
              ),
              const NavigationDestination(
                icon: Icon(Icons.show_chart_outlined),
                selectedIcon: Icon(Icons.show_chart),
                label: 'Charts',
              ),
              NavigationDestination(
                icon: Badge.count(
                  count: activeAlarms,
                  isLabelVisible: activeAlarms > 0,
                  child: const Icon(Icons.notifications_outlined),
                ),
                selectedIcon: Badge.count(
                  count: activeAlarms,
                  isLabelVisible: activeAlarms > 0,
                  child: const Icon(Icons.notifications),
                ),
                label: 'Alerts',
              ),
              const NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: 'Settings',
              ),
            ],
          ),
        );
      },
    );
  }
}
