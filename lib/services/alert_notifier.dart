import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Abstraction for delivering local OS notifications on high-temperature alerts.
abstract class AlertNotifier {
  Future<void> initialize();

  Future<void> showHighTemperatureAlert({
    required String alarmId,
    required double temperature,
    required String title,
    required String body,
  });

  Future<void> cancelAll();
}

/// Deterministic 31-bit FNV-1a hash stable across isolates and app restarts.
int stableNotificationId(String key) {
  var hash = 0x811c9dc5;
  for (var i = 0; i < key.length; i++) {
    hash ^= key.codeUnitAt(i);
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// OS local notification implementation using `flutter_local_notifications`.
class LocalAlertNotifier implements AlertNotifier {
  LocalAlertNotifier({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String _channelId = 'smartroom_high_temp';
  static const String _channelName = 'High Temperature Alerts';
  static const String _channelDescription =
      'Notifies when SmartRoom temperature exceeds 30 °C.';

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  bool _permissionRequested = false;

  @override
  Future<void> initialize() async {
    if (!_initialized) {
      try {
        const androidSettings = AndroidInitializationSettings(
          '@mipmap/ic_launcher',
        );
        const darwinSettings = DarwinInitializationSettings(
          requestAlertPermission: true,
          requestBadgePermission: true,
          requestSoundPermission: true,
        );
        const initSettings = InitializationSettings(
          android: androidSettings,
          iOS: darwinSettings,
        );

        await _plugin.initialize(settings: initSettings);
        _initialized = true;
      } on MissingPluginException {
        return;
      } catch (e) {
        debugPrint('LocalAlertNotifier init failed: $e');
        return;
      }
    }

    if (!_permissionRequested) {
      _permissionRequested = true;
      try {
        final androidPlugin = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        await androidPlugin?.requestNotificationsPermission();
      } on MissingPluginException {
        // Ignore in headless/test environments.
      } catch (e) {
        debugPrint('Notification permission request failed: $e');
      }
    }
  }

  @override
  Future<void> showHighTemperatureAlert({
    required String alarmId,
    required double temperature,
    required String title,
    required String body,
  }) async {
    if (!_initialized) {
      await initialize();
    }
    if (!_initialized) return;

    try {
      const androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
      );
      const darwinDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      const details = NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
      );

      await _plugin.show(
        id: stableNotificationId(alarmId),
        title: title,
        body: body,
        notificationDetails: details,
        payload: alarmId,
      );
    } on MissingPluginException {
      // Ignore in test/headless environments.
    } catch (e) {
      debugPrint('Failed to display local notification: $e');
    }
  }

  @override
  Future<void> cancelAll() async {
    try {
      await _plugin.cancelAll();
    } on MissingPluginException {
      // Ignore in test/headless environments.
    } catch (e) {
      debugPrint('Failed to cancel local notifications: $e');
    }
  }
}

/// Recorded notification payload used by unit and widget tests.
class RecordedAlertNotification {
  const RecordedAlertNotification({
    required this.alarmId,
    required this.temperature,
    required this.title,
    required this.body,
  });

  final String alarmId;
  final double temperature;
  final String title;
  final String body;
}

/// In-memory no-op notifier for deterministic unit and widget tests.
class NoopAlertNotifier implements AlertNotifier {
  final List<RecordedAlertNotification> sent = <RecordedAlertNotification>[];
  bool initialized = false;

  @override
  Future<void> initialize() async {
    initialized = true;
  }

  @override
  Future<void> showHighTemperatureAlert({
    required String alarmId,
    required double temperature,
    required String title,
    required String body,
  }) async {
    sent.add(
      RecordedAlertNotification(
        alarmId: alarmId,
        temperature: temperature,
        title: title,
        body: body,
      ),
    );
  }

  @override
  Future<void> cancelAll() async {
    sent.clear();
  }
}
