import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartroom_mobile/models/models.dart';
import 'package:smartroom_mobile/services/services.dart';
import 'package:smartroom_mobile/state/smart_room_controller.dart';

void main() {
  group('GatewayApiService', () {
    test(
      'polls /api/status, dispatches mode/fan/pwm, and tracks T12 alarms',
      () async {
        var callLog = <String>[];
        var currentTemp = 31.2;
        var currentMode = 'auto';
        var currentFan = true;
        var currentSpeed = 60;

        final mockClient = MockClient((request) async {
          callLog.add('${request.method} ${request.url.path}');
          if (request.method == 'GET' && request.url.path == '/api/status') {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'device': <String, dynamic>{
                  'temperature': currentTemp,
                  'humidity': 58.0,
                  'pred_temperature_5m': 31.5,
                  'pred_humidity_5m': 57.5,
                  'fan': currentFan,
                  'fan_speed': currentSpeed,
                  'mode': currentMode,
                  'sensor_ok': true,
                  'firmware_version': 'T14-OTA-PWM-v4',
                  'ota_state': 'IDLE',
                },
                'device_online': true,
                'mqtt_online': true,
                'cloud_enabled': true,
              }),
              200,
            );
          }

          final payload =
              jsonDecode(request.body) as Map<String, dynamic>? ??
              <String, dynamic>{};
          if (request.method == 'POST' && request.url.path == '/api/mode') {
            currentMode = payload['mode'] as String;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'mode': currentMode,
                'fan': currentFan,
                'fan_speed': currentSpeed,
                'sensor_ok': true,
              }),
              200,
            );
          }
          if (request.method == 'POST' &&
              request.url.path == '/api/fan-speed') {
            currentSpeed = FanPwmPolicy.clampManualSpeed(
              payload['fan_speed'] as int,
            );
            currentFan = currentSpeed > 0;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'mode': currentMode,
                'fan': currentFan,
                'fan_speed': currentSpeed,
                'sensor_ok': true,
              }),
              200,
            );
          }
          if (request.method == 'POST' && request.url.path == '/api/fan') {
            currentFan = payload['fan'] as bool;
            currentSpeed = currentFan ? 60 : 0;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'mode': currentMode,
                'fan': currentFan,
                'fan_speed': currentSpeed,
                'sensor_ok': true,
              }),
              200,
            );
          }

          return http.Response('Not found', 404);
        });

        final service = GatewayApiService(
          baseUrl: 'http://192.168.1.100:8000',
          client: mockClient,
        );
        addTearDown(service.dispose);

        final snap = await service.fetchLatest();
        expect(snap.temperature, 31.2);
        var alarms = await service.fetchAlarms();
        expect(alarms.length, 1);
        expect(alarms.first.status, AlarmStatus.active);

        await service.setMode(FanMode.manual);
        final afterPwm = await service.setFanSpeed(25);
        expect(afterPwm?.fanSpeed, 40);

        // T12 hysteresis: 29.5 C preserves active alarm; 28.9 C clears it.
        currentTemp = 29.5;
        await service.fetchLatest();
        alarms = await service.fetchAlarms();
        expect(alarms.first.status, AlarmStatus.active);

        currentTemp = 28.9;
        await service.fetchLatest();
        alarms = await service.fetchAlarms();
        expect(alarms.first.status, AlarmStatus.cleared);

        expect(callLog, contains('POST /api/mode'));
        expect(callLog, contains('POST /api/fan-speed'));
      },
    );
  });

  group('CoreIotApiService', () {
    test('authenticates, retries on 401, reads telemetry/history/alarms, sends RPC', () async {
      var telemetryCalls = 0;
      final rpcMethods = <Map<String, dynamic>>[];

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/auth/login') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'token': 'jwt-token-2',
              'refreshToken': 'refresh-2',
            }),
            200,
          );
        }
        if (path == '/api/auth/token') {
          return http.Response('Expired refresh token', 401);
        }
        if (path == '/api/plugins/telemetry/DEVICE/dev-123/values/timeseries') {
          telemetryCalls++;
          if (request.headers['X-Authorization'] == 'Bearer stale-jwt') {
            return http.Response('Unauthorized', 401);
          }
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (request.url.queryParameters.containsKey('startTs')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'temperature': <Map<String, dynamic>>[
                  <String, dynamic>{'ts': nowMs - 60000, 'value': 29.1},
                  <String, dynamic>{'ts': nowMs, 'value': 29.4},
                ],
                'humidity': <Map<String, dynamic>>[
                  <String, dynamic>{'ts': nowMs - 60000, 'value': 60.0},
                  <String, dynamic>{'ts': nowMs, 'value': 59.5},
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode(<String, dynamic>{
              'temperature': <Map<String, dynamic>>[
                <String, dynamic>{'ts': nowMs, 'value': 29.4},
              ],
              'humidity': <Map<String, dynamic>>[
                <String, dynamic>{'ts': nowMs, 'value': 59.5},
              ],
              'fan': <Map<String, dynamic>>[
                <String, dynamic>{'ts': nowMs, 'value': true},
              ],
              'fan_speed': <Map<String, dynamic>>[
                <String, dynamic>{'ts': nowMs, 'value': 40},
              ],
              'mode': <Map<String, dynamic>>[
                <String, dynamic>{'ts': nowMs, 'value': 'auto'},
              ],
            }),
            200,
          );
        }
        if (path ==
            '/api/plugins/telemetry/DEVICE/dev-123/values/attributes/SERVER_SCOPE') {
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{'key': 'active', 'value': true},
            ]),
            200,
          );
        }
        if (path == '/api/plugins/rpc/oneway/dev-123') {
          rpcMethods.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response('', 200);
        }
        if (path == '/api/alarm/DEVICE/dev-123') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'data': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': <String, dynamic>{'id': 'a-1'},
                  'type': 'High Temperature',
                  'severity': 'WARNING',
                  'status': 'ACTIVE_UNACK',
                  'createdTime': DateTime.now().millisecondsSinceEpoch,
                },
              ],
            }),
            200,
          );
        }
        if (path == '/api/alarm/a-1/ack') {
          return http.Response('', 200);
        }
        return http.Response('Not found', 404);
      });

      final service = CoreIotApiService(
        baseUrl: 'https://app.coreiot.io',
        deviceId: 'dev-123',
        username: 'user@example.com',
        password: 'demo-password',
        initialToken: 'stale-jwt',
        initialRefreshToken: 'stale-refresh',
        client: mockClient,
      );
      addTearDown(service.dispose);

      final snap = await service.fetchLatest();
      expect(snap.temperature, 29.4);
      expect(snap.deviceOnline, isTrue);
      expect(telemetryCalls, 2); // 1st 401 -> refresh failed -> login -> retry

      final history = await service.fetchHistory(ChartTimeWindow.last15Minutes);
      expect(history.length, 2);

      await service.setMode(FanMode.manual);
      await service.setFan(true);
      await service.setFanSpeed(80);
      expect(rpcMethods.map((m) => m['method']).toList(), <String>[
        'setMode',
        'setFan',
        'setFanSpeed',
      ]);

      final alarms = await service.fetchAlarms();
      expect(alarms.single.id, 'a-1');
      await service.acknowledgeAlarm('a-1');
    });
  });

  group('MockSmartRoomService & SmartRoomController', () {
    test(
      'enforces MANUAL lock/clamp and notifies once per High Temp alarm',
      () async {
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

        await controller.initialize();
        expect(notifier.initialized, isTrue);
        expect(controller.snapshot, isNotNull);
        expect(controller.filteredHistory, isNotEmpty);

        // Fan speed rejected while in AUTO mode
        final autoBlocked = await controller.setFanSpeed(50);
        expect(autoBlocked.success, isFalse);

        // Switch to MANUAL and clamp 20% -> 40%
        final modeRes = await controller.setMode(FanMode.manual);
        expect(modeRes.success, isTrue);
        final speedRes = await controller.setFanSpeed(20);
        expect(speedRes.success, isTrue);
        expect(controller.snapshot?.fanSpeed, 40);
        expect(controller.snapshot?.fanOn, isTrue);

        // Trigger high-temp spike -> fires 1 notification, never spams on repeat poll
        await controller.triggerMockHighTempSpike();
        expect(controller.hasActiveHighTempAlert, isTrue);
        expect(controller.activeUnacknowledgedAlarmCount, 1);
        expect(notifier.sent.length, 1);

        await controller.refreshNow();
        expect(notifier.sent.length, 1);

        final alarmId = controller.alarms.first.id;
        final ackRes = await controller.acknowledgeAlarm(alarmId);
        expect(ackRes.success, isTrue);
        expect(controller.activeUnacknowledgedAlarmCount, 0);
      },
    );
  });
}
