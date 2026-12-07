import 'package:flutter_test/flutter_test.dart';
import 'package:smartroom_mobile/models/models.dart';

void main() {
  group('FanPwmPolicy', () {
    test('clamps MANUAL non-zero speed below 40% to 40%', () {
      expect(FanPwmPolicy.clampManualSpeed(0), 0);
      expect(FanPwmPolicy.clampManualSpeed(1), 40);
      expect(FanPwmPolicy.clampManualSpeed(25), 40);
      expect(FanPwmPolicy.clampManualSpeed(39), 40);
      expect(FanPwmPolicy.clampManualSpeed(40), 40);
      expect(FanPwmPolicy.clampManualSpeed(75), 75);
      expect(FanPwmPolicy.clampManualSpeed(120), 100);
    });

    test('computes AUTO steps and hysteresis identically to firmware', () {
      expect(FanPwmPolicy.speedForStep(FanPwmPolicy.initialAutoStep(26.5)), 0);
      expect(FanPwmPolicy.speedForStep(FanPwmPolicy.initialAutoStep(28.5)), 40);
      expect(FanPwmPolicy.speedForStep(FanPwmPolicy.initialAutoStep(31.0)), 60);
      expect(FanPwmPolicy.speedForStep(FanPwmPolicy.initialAutoStep(33.5)), 80);
      expect(
        FanPwmPolicy.speedForStep(FanPwmPolicy.initialAutoStep(35.5)),
        100,
      );

      // Step 1 (40%) stays 40% until >= 30.25 C (hysteresis +0.25 C)
      expect(FanPwmPolicy.nextAutoStep(currentStep: 1, temperature: 30.10), 1);
      expect(FanPwmPolicy.nextAutoStep(currentStep: 1, temperature: 30.25), 2);

      // Step 2 (60%) stays 60% until < 29.75 C (hysteresis -0.25 C)
      expect(FanPwmPolicy.nextAutoStep(currentStep: 2, temperature: 29.80), 2);
      expect(FanPwmPolicy.nextAutoStep(currentStep: 2, temperature: 29.74), 1);
    });
  });

  group('TelemetrySnapshot parsers', () {
    test('parses Gateway /api/status JSON accurately', () {
      final snapshot = TelemetrySnapshot.fromGatewayStatusJson(
        <String, dynamic>{
          'device': <String, dynamic>{
            'temperature': 31.82,
            'humidity': 59.52,
            'pred_temperature_5m': null,
            'pred_humidity_5m': null,
            'fan': true,
            'fan_speed': 60,
            'mode': 'auto',
            'sensor_ok': true,
            'firmware_title': 'SmartRoom-YoloUNO',
            'firmware_version': 'T14-OTA-PWM-v4',
            'ota_state': 'IDLE',
          },
          'device_online': true,
          'mqtt_online': true,
          'cloud_enabled': true,
          'last_sample_at': '2026-12-07T04:30:00+00:00',
          'events': <Map<String, dynamic>>[
            <String, dynamic>{'at': '11:30:00', 'text': 'YoloUNO online'},
          ],
        },
      );

      expect(snapshot.temperature, 31.82);
      expect(snapshot.humidity, 59.52);
      expect(snapshot.predTemperature5m, isNull);
      expect(snapshot.predHumidity5m, isNull);
      expect(snapshot.fanOn, isTrue);
      expect(snapshot.fanSpeed, 60);
      expect(snapshot.mode, FanMode.auto);
      expect(snapshot.deviceOnline, isTrue);
      expect(snapshot.coreIotConnected, isTrue);
      expect(snapshot.firmwareVersion, 'T14-OTA-PWM-v4');
      expect(snapshot.otaState, 'IDLE');
      expect(snapshot.events.length, 1);
    });

    test(
      'parses CoreIOT timeseries with stringified values and fw_state fallback',
      () {
        final now = DateTime.utc(2026, 12, 7, 5, 0, 0);
        final recentTs = now
            .subtract(const Duration(seconds: 15))
            .millisecondsSinceEpoch;

        final snapshot = TelemetrySnapshot.fromCoreIotTimeseries(
          <String, dynamic>{
            'temperature': <Map<String, dynamic>>[
              <String, dynamic>{'ts': recentTs, 'value': '30.45'},
            ],
            'humidity': <Map<String, dynamic>>[
              <String, dynamic>{'ts': recentTs, 'value': 62.1},
            ],
            'pred_temperature_5m': <Map<String, dynamic>>[
              <String, dynamic>{'ts': recentTs, 'value': 30.88},
            ],
            'pred_humidity_5m': <Map<String, dynamic>>[
              <String, dynamic>{'ts': recentTs, 'value': '61.2'},
            ],
            'fan': <Map<String, dynamic>>[
              <String, dynamic>{'ts': recentTs, 'value': 'true'},
            ],
            'fan_speed': <Map<String, dynamic>>[
              <String, dynamic>{'ts': recentTs, 'value': '60'},
            ],
            'mode': <Map<String, dynamic>>[
              <String, dynamic>{'ts': recentTs, 'value': 'manual'},
            ],
            'current_fw_version': <Map<String, dynamic>>[
              <String, dynamic>{'ts': recentTs, 'value': 'T14-OTA-PWM-v5'},
            ],
            'fw_state': <Map<String, dynamic>>[
              <String, dynamic>{'ts': recentTs, 'value': 'UPDATED'},
            ],
          },
          now: now,
        );

        expect(snapshot.temperature, 30.45);
        expect(snapshot.humidity, 62.1);
        expect(snapshot.predTemperature5m, 30.88);
        expect(snapshot.predHumidity5m, 61.2);
        expect(snapshot.fanOn, isTrue);
        expect(snapshot.fanSpeed, 60);
        expect(snapshot.mode, FanMode.manual);
        expect(snapshot.firmwareVersion, 'T14-OTA-PWM-v5');
        expect(snapshot.otaState, 'UPDATED');
        expect(snapshot.deviceOnline, isTrue);
      },
    );
  });

  group('AlarmItem parser', () {
    test('parses CoreIOT alarm status and temperature details', () {
      final active = AlarmItem.fromCoreIotJson(<String, dynamic>{
        'id': <String, dynamic>{'id': 'alarm-1'},
        'type': 'High Temperature',
        'severity': 'WARNING',
        'status': 'ACTIVE_UNACK',
        'createdTime': 1765080000000,
        'details': <String, dynamic>{'temperature': 31.4},
      });
      expect(active.id, 'alarm-1');
      expect(active.severity, AlarmSeverity.warning);
      expect(active.status, AlarmStatus.active);
      expect(active.isActiveUnacknowledged, isTrue);
      expect(active.temperature, 31.4);

      final cleared = AlarmItem.fromCoreIotJson(<String, dynamic>{
        'id': <String, dynamic>{'id': 'alarm-2'},
        'type': 'High Temperature',
        'severity': 'WARNING',
        'status': 'CLEARED_ACK',
        'createdTime': 1765070000000,
        'clearTs': 1765070600000,
      });
      expect(cleared.status, AlarmStatus.cleared);
      expect(cleared.isCleared, isTrue);
    });
  });
}
