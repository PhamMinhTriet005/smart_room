import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smartroom_mobile/main.dart';
import 'package:smartroom_mobile/models/models.dart';
import 'package:smartroom_mobile/screens/settings_screen.dart';
import 'package:smartroom_mobile/services/services.dart';
import 'package:smartroom_mobile/state/smart_room_controller.dart';

void main() {
  testWidgets(
    'Boots in Mock Demo Mode, renders all 4 tabs, handles ack/clear & validation',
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

      // Switch to MANUAL mode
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

      // Navigate to Alerts tab, acknowledge, verify NOT "All Clear", then Clear
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Alerts'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('High Temperature'), findsOneWidget);
      expect(find.textContaining('Started: '), findsOneWidget);

      await tester.ensureVisible(find.text('Acknowledge'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Acknowledge'));
      await tester.pumpAndSettle();
      expect(controller.activeUnacknowledgedAlarmCount, 0);
      expect(
        find.text('High-Temp Alarm Active (Acknowledged)'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(controller.activeAlarmCount, 0);

      // Navigate to Settings tab and test CoreIOT validation
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Connection Mode'), findsOneWidget);

      await tester.tap(find.text('CoreIOT Cloud'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Save Settings'),
        250,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('Save Settings'));
      await tester.pumpAndSettle();

      // Should remain in Mock Demo Mode because CoreIOT fields are empty
      expect(controller.settings.connectionMode, ConnectionMode.mockDemo);
    },
  );

  testWidgets('Renders all 4 tabs cleanly on narrow 320x640 phone screen', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = SmartRoomController(
      storage: InMemorySettingsStorage(
        const AppSettings(
          connectionMode: ConnectionMode.mockDemo,
          pollIntervalSeconds: 60,
        ),
      ),
      alertNotifier: NoopAlertNotifier(),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(SmartRoomApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Charts'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alerts'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
  });
}
