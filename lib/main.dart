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

class _SmartRoomAppState extends State<SmartRoomApp> {
  late final SmartRoomController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller =
        widget.controller ??
        SmartRoomController(storage: DeviceSettingsStorage());
    _controller.initialize();
  }

  @override
  void dispose() {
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
