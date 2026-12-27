import 'dart:math' as math;

import '../models/models.dart';

/// Client-side T12 RuleChain alarm tracker (`>30 C` active, `<=29 C` cleared).
class LocalAlarmTracker {
  static const double highTempTriggerC = 30.0;
  static const double highTempClearC = 29.0;

  final List<AlarmItem> _alarms = <AlarmItem>[];
  int _counter = 0;

  List<AlarmItem> get alarms => List<AlarmItem>.unmodifiable(_alarms);

  /// Updates alarm state according to the T12 hysteresis thresholds.
  void evaluateTemperature(double? temperature, {DateTime? at}) {
    if (temperature == null || !temperature.isFinite) return;
    final timestamp = at ?? DateTime.now();
    final activeIndex = _alarms.indexWhere((a) => !a.isCleared);

    if (temperature > highTempTriggerC) {
      if (activeIndex == -1) {
        _counter++;
        _alarms.insert(
          0,
          AlarmItem(
            id: 'local-high-temp-${timestamp.millisecondsSinceEpoch}-$_counter',
            type: 'High Temperature',
            severity: AlarmSeverity.warning,
            status: AlarmStatus.active,
            createdAt: timestamp,
            lastTriggeredAt: timestamp,
            temperature: temperature,
            details:
                'Temperature exceeded ${highTempTriggerC.toStringAsFixed(0)} °C threshold.',
          ),
        );
        if (_alarms.length > 50) {
          _alarms.removeLast();
        }
      } else {
        final current = _alarms[activeIndex];
        final peak = current.temperature == null
            ? temperature
            : math.max(current.temperature!, temperature);
        _alarms[activeIndex] = current.copyWith(
          temperature: peak,
          lastTriggeredAt: timestamp,
        );
      }
    } else if (temperature <= highTempClearC && activeIndex != -1) {
      final active = _alarms[activeIndex];
      // Preserve the peak triggering temperature instead of overwriting it.
      _alarms[activeIndex] = active.copyWith(
        status: AlarmStatus.cleared,
        clearedAt: timestamp,
      );
    }
  }

  /// Marks an active alarm as acknowledged.
  void acknowledge(String alarmId, {DateTime? at}) {
    final index = _alarms.indexWhere((a) => a.id == alarmId);
    if (index == -1) return;
    final alarm = _alarms[index];
    if (alarm.status == AlarmStatus.active) {
      _alarms[index] = alarm.copyWith(
        status: AlarmStatus.acknowledged,
        acknowledgedAt: at ?? DateTime.now(),
      );
    }
  }

  /// Manually marks a non-cleared alarm as cleared.
  void clear(String alarmId, {DateTime? at}) {
    final index = _alarms.indexWhere((a) => a.id == alarmId);
    if (index == -1) return;
    final alarm = _alarms[index];
    if (!alarm.isCleared) {
      _alarms[index] = alarm.copyWith(
        status: AlarmStatus.cleared,
        clearedAt: at ?? DateTime.now(),
      );
    }
  }
}
