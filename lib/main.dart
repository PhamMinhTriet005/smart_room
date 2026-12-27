import 'package:material_ui/material_ui.dart';

import 'screens/home_shell.dart';
import 'services/services.dart';
import 'state/smart_room_controller.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SmartRoomApp());
}

/// Root application widget for SmartRoom Mobile.
class SmartRoomApp extends StatefulWidget {
  const SmartRoomApp({super.key, this.controller});

  final SmartRoomController? controller;

  @override
  State<SmartRoomApp> createState() => _SmartRoomAppState();
}

class _SmartRoomAppState extends State<SmartRoomApp>
    with WidgetsBindingObserver {
  late SmartRoomController _controller;
  late bool _ownsController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachController(widget.controller);
  }

  void _attachController(SmartRoomController? injected) {
    _ownsController = injected == null;
    _controller =
        injected ?? SmartRoomController(storage: DeviceSettingsStorage());
    _controller.initialize();
  }

  @override
  void didUpdateWidget(covariant SmartRoomApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      if (_ownsController) {
        _controller.dispose();
      }
      _attachController(widget.controller);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        _controller.setAppPaused(true);
      case AppLifecycleState.resumed:
        _controller.setAppPaused(false);
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'SmartRoom',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: AppTheme.resolveThemeMode(
            _controller.settings.themePreference.storageKey,
          ),
          home: HomeShell(controller: _controller),
        );
      },
    );
  }
}
