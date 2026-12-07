import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smartroom_mobile/main.dart';
import 'package:smartroom_mobile/models/models.dart';
import 'package:smartroom_mobile/screens/settings_screen.dart';
import 'package:smartroom_mobile/services/services.dart';
import 'package:smartroom_mobile/state/smart_room_controller.dart';

void main() {
  testWidgets(
    'Boots in Mock Demo Mode, renders all 4 tabs, controls fan, and triggers alert',
    (WidgetTester tester) async {
      final storage = InMemorySettingsStorage(
        const AppSettings(
          connectionMode: ConnectionMode.mockDemo,
          pollIntervalSeconds: 60,
        ),
      );
      final notifier = NoopAlertNotifier();
      final controller = SmartRoomController(
        storage: storage,
        alertNotifier: notifier,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(SmartRoomApp(controller: controller));
      await tester.pumpAndSettle();

      // Dashboard shows telemetry cards and fan control
      expect(find.text('SmartRoom'), findsOneWidget);
      expect(find.text('Temperature'), findsOneWidget);
      expect(find.text('Humidity'), findsOneWidget);
      expect(find.text('TinyML +5m Temp'), findsOneWidget);
      expect(find.text('TinyML +5m Hum'), findsOneWidget);
      expect(find.text('AUTO'), findsOneWidget);
      expect(find.text('MANUAL'), findsOneWidget);

      // Switch to MANUAL mode and toggle fan
      await tester.ensureVisible(find.text('MANUAL'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MANUAL'));
      await tester.pumpAndSettle();
      expect(controller.snapshot?.mode, FanMode.manual);

      // Simulate >30 C spike from Dashboard simulator card
      await tester.ensureVisible(find.text('Simulate >30 °C Spike'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simulate >30 °C Spike'));
      await tester.pumpAndSettle();

      expect(find.textContaining('High Temperature Alert'), findsOneWidget);
      expect(notifier.sent.length, 1);

      // Navigate to Charts tab
      await tester.tap(find.text('Charts'));
      await tester.pumpAndSettle();
      expect(find.text('Telemetry Trends'), findsOneWidget);
      expect(find.text('15m'), findsOneWidget);
      expect(find.text('1h'), findsOneWidget);

      // Navigate to Alerts tab and acknowledge alarm
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Alerts'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('High Temperature'), findsOneWidget);
      await tester.ensureVisible(find.text('Acknowledge'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Acknowledge'));
      await tester.pumpAndSettle();
      expect(controller.activeUnacknowledgedAlarmCount, 0);

      // Navigate to Settings tab
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Connection Mode'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Test Connection'),
        250,
        scrollable: find.descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Test Connection'), findsOneWidget);
      expect(find.text('Save Settings'), findsOneWidget);
    },
  );
}
