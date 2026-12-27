import 'package:flutter_test/flutter_test.dart';
import 'package:smartroom_mobile/models/models.dart';

void main() {
  group('FanPwmPolicy', () {
    test('clamps MANUAL non-zero speed below 40% to 40%', () {
      expect(FanPwmPolicy.clampManualSpeed(-5), 0);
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
      expect(FanPwmPolicy.initialAutoStep(double.nan), 0);
      expect(FanPwmPolicy.initialAutoStep(double.infinity), 0);
      expect(
        FanPwmPolicy.nextAutoStep(currentStep: 2, temperature: double.nan),
        2,
      );

      // Step 1 (40%) stays 40% until >= 30.25 C (hysteresis +0.25 C)
      expect(FanPwmPolicy.nextAutoStep(currentStep: 1, temperature: 30.10), 1);
      expect(FanPwmPolicy.nextAutoStep(currentStep: 1, temperature: 30.25), 2);

      // Step 2 (60%) stays 60% until < 29.75 C (hysteresis -0.25 C)
      expect(FanPwmPolicy.nextAutoStep(currentStep: 2, temperature: 29.80), 2);
      expect(FanPwmPolicy.nextAutoStep(currentStep: 2, temperature: 29.74), 1);
    });
  });

  group('AppSettings validation & normalization', () {
    test('normalizes slash-only URLs to defaults and validates URLs', () {
      const settings = AppSettings(
        coreIotBaseUrl: '///',
        gatewayBaseUrl: '///',
      );
      expect(
        settings.normalizedCoreIotBaseUrl,
        AppSettings.defaultCoreIotBaseUrl,
      );
      expect(
        settings.normalizedGatewayBaseUrl,
        AppSettings.defaultGatewayBaseUrl,
      );

      expect(AppSettings.validateHttpUrl('http://192.168.1.100:8000'), isNull);
      expect(AppSettings.validateHttpUrl('192.168.1.100:8000'), isNotNull);
      expect(
        AppSettings.validateHttpUrl(
          'https://app.coreiot.io',
          requireHttps: true,
        ),
        isNull,
      );
      expect(
        AppSettings.validateHttpUrl(
          'http://app.coreiot.io',
          requireHttps: true,
        ),
        isNotNull,
      );
      expect(
        AppSettings.validateHttpUrl('http://10.0.2.2:8080', requireHttps: true),
        isNull,
      );
      expect(
        AppSettings.validateHttpUrl('https://app.coreiot.io?foo=bar'),
        isNotNull,
      );
      expect(AppSettings.validateDeviceId('abc-123'), isNull);
      expect(AppSettings.validateDeviceId('abc/123'), isNotNull);
    });
  });

  group('TelemetrySnapshot parsers', () {
    test(
      'parses Gateway /api/status JSON accurately and handles empty device',
      () {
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

        final empty = TelemetrySnapshot.fromGatewayStatusJson(<String, dynamic>{
          'device': <String, dynamic>{},
          'device_online': false,
          'last_sample_at': null,
        });
        expect(empty.deviceOnline, isFalse);
        expect(empty.sensorOk, isFalse);
        expect(empty.lastUpdatedAt, isNull);
      },
    );

    test('fromDeviceJson clears explicit null fields and marks online', () {
      const previous = TelemetrySnapshot(
        temperature: 28.5,
        humidity: 60.0,
        predTemperature5m: 29.0,
        deviceOnline: false,
        sensorOk: true,
        gatewayError: 'YoloUNO unavailable',
      );
      final updated = TelemetrySnapshot.fromDeviceJson(
        <String, dynamic>{
          'temperature': null,
          'humidity': null,
          'pred_temperature_5m': null,
          'sensor_ok': false,
          'mode': 'manual',
          'fan': false,
          'fan_speed': 0,
        },
        previous: previous,
        markOnline: true,
      );

      expect(updated.temperature, isNull);
      expect(updated.humidity, isNull);
      expect(updated.predTemperature5m, isNull);
      expect(updated.sensorOk, isFalse);
      expect(updated.deviceOnline, isTrue);
      expect(updated.gatewayError, isNull);
      expect(updated.mode, FanMode.manual);
    });

    test('rejects NaN/Infinity and separates OTA timestamps in CoreIOT', () {
      final now = DateTime.utc(2026, 12, 7, 5, 0, 0);
      final sensorTs = now
          .subtract(const Duration(seconds: 90))
          .millisecondsSinceEpoch;
      final otaTs = now
          .subtract(const Duration(seconds: 5))
          .millisecondsSinceEpoch;

      final snapshot = TelemetrySnapshot.fromCoreIotTimeseries(
        <String, dynamic>{
          'temperature': <Map<String, dynamic>>[
            <String, dynamic>{'ts': sensorTs, 'value': '30.45'},
          ],
          'humidity': <Map<String, dynamic>>[
            <String, dynamic>{'ts': sensorTs, 'value': 'NaN'},
          ],
          'pred_temperature_5m': <Map<String, dynamic>>[
            <String, dynamic>{'ts': sensorTs, 'value': 'Infinity'},
          ],
          'fan': <Map<String, dynamic>>[
            <String, dynamic>{'ts': sensorTs, 'value': 'true'},
          ],
          'fan_speed': <Map<String, dynamic>>[
            <String, dynamic>{'ts': sensorTs, 'value': 'Infinity'},
          ],
          'mode': <Map<String, dynamic>>[
            <String, dynamic>{'ts': sensorTs, 'value': 'manual'},
          ],
          'firmware_version': <Map<String, dynamic>>[
            <String, dynamic>{'ts': sensorTs, 'value': 'T14-OTA-PWM-v4'},
          ],
          'current_fw_version': <Map<String, dynamic>>[
            <String, dynamic>{'ts': otaTs, 'value': 'T14-OTA-PWM-v5'},
          ],
          'current_fw_title': <Map<String, dynamic>>[
            <String, dynamic>{'ts': otaTs, 'value': 'SmartRoom-YoloUNO'},
          ],
          'fw_state': <Map<String, dynamic>>[
            <String, dynamic>{'ts': otaTs, 'value': 'UPDATED'},
          ],
          'fw_error': <Map<String, dynamic>>[
            <String, dynamic>{'ts': otaTs, 'value': 'None'},
          ],
        },
        now: now,
      );

      expect(snapshot.temperature, 30.45);
      expect(snapshot.humidity, isNull);
      expect(snapshot.predTemperature5m, isNull);
      expect(snapshot.fanSpeed, 0);
      expect(snapshot.firmwareTitle, 'SmartRoom-YoloUNO');
      expect(snapshot.firmwareVersion, 'T14-OTA-PWM-v5');
      expect(snapshot.otaState, 'UPDATED');
      expect(snapshot.otaError, 'None');
      expect(snapshot.sensorTimestamp?.millisecondsSinceEpoch, sensorTs);
      expect(snapshot.deviceOnline, isFalse);
    });
  });

  group('AlarmItem parser', () {
    test('parses endTs, status edge cases, and rejects non-finite temp', () {
      final active = AlarmItem.fromCoreIotJson(<String, dynamic>{
        'id': <String, dynamic>{'id': 'alarm-1'},
        'type': 'High Temperature',
        'severity': 'WARNING',
        'status': 'ACTIVE_ACK',
        'createdTime': 1765080000000,
        'endTs': 1765083600000,
        'details': <String, dynamic>{'temperature': 'NaN'},
      });
      expect(active.id, 'alarm-1');
      expect(active.status, AlarmStatus.acknowledged);
      expect(active.isHighTemperature, isTrue);
      expect(active.temperature, isNull);
      expect(active.lastTriggeredAt?.millisecondsSinceEpoch, 1765083600000);

      final whitespaceCleared = AlarmItem.fromCoreIotJson(<String, dynamic>{
        'id': <String, dynamic>{'id': 'alarm-2'},
        'type': 'Device Offline',
        'severity': 'WARNING',
        'status': '   ',
        'cleared': true,
        'createdTime': 1765070000000,
        'clearTs': 1765070600000,
      });
      expect(whitespaceCleared.status, AlarmStatus.cleared);
      expect(whitespaceCleared.isCleared, isTrue);
      expect(whitespaceCleared.isHighTemperature, isFalse);
    });
  });
}
