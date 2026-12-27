import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smartroom_mobile/models/models.dart';
import 'package:smartroom_mobile/services/services.dart';
import 'package:smartroom_mobile/state/smart_room_controller.dart';

void main() {
  group('LocalAlarmTracker', () {
    test(
      'ignores Infinity, preserves peak temp on clear, and clears manually',
      () {
        final tracker = LocalAlarmTracker();
        tracker.evaluateTemperature(double.infinity);
        expect(tracker.alarms, isEmpty);

        final t1 = DateTime.utc(2026, 12, 11, 10, 0, 0);
        final t2 = DateTime.utc(2026, 12, 11, 10, 5, 0);
        final t3 = DateTime.utc(2026, 12, 11, 10, 10, 0);

        tracker.evaluateTemperature(31.2, at: t1);
        tracker.evaluateTemperature(33.4, at: t2);
        tracker.evaluateTemperature(
          32.1,
          at: t2.add(const Duration(seconds: 30)),
        );
        expect(tracker.alarms.single.temperature, 33.4);

        tracker.evaluateTemperature(28.5, at: t3);
        expect(tracker.alarms.single.status, AlarmStatus.cleared);
        expect(tracker.alarms.single.temperature, 33.4);

        tracker.evaluateTemperature(
          31.0,
          at: t3.add(const Duration(minutes: 2)),
        );
        tracker.clear(
          tracker.alarms.first.id,
          at: t3.add(const Duration(minutes: 3)),
        );
        expect(tracker.alarms.first.isCleared, isTrue);
      },
    );
  });

  group('GatewayApiService', () {
    test('polls /api/status, handles setFan/setFanSpeed/422, skips offline history', () async {
      var callLog = <String>[];
      var currentTemp = 31.2;
      var currentMode = 'auto';
      var currentFan = true;
      var currentSpeed = 60;
      var online = false;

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
              'device_online': online,
              'mqtt_online': true,
              'cloud_enabled': true,
              'last_sample_at': DateTime.now().toUtc().toIso8601String(),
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
        if (request.method == 'POST' && request.url.path == '/api/fan-speed') {
          if (payload['fan_speed'] == 99) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'detail': <Map<String, dynamic>>[
                  <String, dynamic>{'msg': 'Input should be valid'},
                ],
              }),
              422,
            );
          }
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

        return http.Response('Not found', 404);
      });

      final service = GatewayApiService(
        baseUrl: 'http://192.168.1.100:8000',
        client: mockClient,
      );
      addTearDown(service.dispose);

      // Offline sample must not be added to history or trigger alarms.
      await service.fetchLatest();
      expect(
        await service.fetchHistory(ChartTimeWindow.last15Minutes),
        isEmpty,
      );
      expect(await service.fetchAlarms(), isEmpty);

      online = true;
      final snap = await service.fetchLatest();
      expect(snap.temperature, 31.2);
      expect(
        await service.fetchHistory(ChartTimeWindow.last15Minutes),
        hasLength(1),
      );

      await service.setMode(FanMode.manual);
      final fanOff = await service.setFan(false);
      expect(fanOff?.fanOn, isFalse);
      final afterPwm = await service.setFanSpeed(25);
      expect(afterPwm?.fanSpeed, 40);

      await expectLater(
        () => service.setFanSpeed(99),
        throwsA(
          isA<SmartRoomApiException>().having(
            (e) => e.message,
            'message',
            'Input should be valid',
          ),
        ),
      );

      currentTemp = 28.9;
      await service.fetchLatest();
      final alarms = await service.fetchAlarms();
      expect(alarms.first.status, AlarmStatus.cleared);
      expect(alarms.first.temperature, 31.2);
      expect(callLog, contains('POST /api/fan'));
    });

    test('rejects invalid URL cleanly as SmartRoomApiException', () async {
      final service = GatewayApiService(baseUrl: '192.168.1.100:8000');
      addTearDown(service.dispose);
      await expectLater(
        service.fetchLatest,
        throwsA(isA<SmartRoomApiException>()),
      );
    });
  });

  group('CoreIotApiService', () {
    test('coalesces concurrent 401 refresh, fetches 1h history, clears alarm', () async {
      var loginCalls = 0;
      var refreshCalls = 0;
      var historyLimit = '';
      var historyOrder = '';
      var clearedAlarmId = '';
      final rpcMethods = <Map<String, dynamic>>[];

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (path == '/api/auth/login') {
          loginCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return http.Response(
            jsonEncode(<String, dynamic>{
              'token': 'jwt-token-2',
              'refreshToken': 'refresh-2',
            }),
            200,
          );
        }
        if (path == '/api/auth/token') {
          refreshCalls++;
          return http.Response('Expired refresh token', 401);
        }
        if (path == '/api/plugins/telemetry/DEVICE/dev-123/values/timeseries') {
          if (request.headers['X-Authorization'] == 'Bearer stale-jwt') {
            return http.Response('Unauthorized', 401);
          }
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (request.url.queryParameters.containsKey('startTs')) {
            historyLimit = request.url.queryParameters['limit'] ?? '';
            historyOrder = request.url.queryParameters['orderBy'] ?? '';
            return http.Response(
              jsonEncode(<String, dynamic>{
                'temperature': <Map<String, dynamic>>[
                  <String, dynamic>{'ts': nowMs - 60000, 'value': 29.1},
                  <String, dynamic>{'ts': nowMs, 'value': 29.4},
                ],
                'humidity': <Map<String, dynamic>>[
                  <String, dynamic>{'ts': nowMs - 59950, 'value': 60.0},
                  <String, dynamic>{'ts': nowMs + 50, 'value': 59.5},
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
        if (path == '/api/alarm/a-1/clear') {
          clearedAlarmId = 'a-1';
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

      // Fire 2 concurrent requests with stale token; auth must coalesce to 1 login.
      final results = await Future.wait<Object>(<Future<Object>>[
        service.fetchLatest(),
        service.fetchHistory(ChartTimeWindow.last1Hour),
      ]);
      expect(refreshCalls, 1);
      expect(loginCalls, 1);
      expect(historyLimit, '800');
      expect(historyOrder, 'ASC');

      final history = results[1] as List<TelemetryPoint>;
      expect(history.length, lessThanOrEqualTo(2));

      await service.setMode(FanMode.manual);
      await service.setFan(true);
      await service.setFanSpeed(80);
      expect(rpcMethods.map((m) => m['method']).toList(), <String>[
        'setMode',
        'setFan',
        'setFanSpeed',
      ]);

      await service.clearAlarm('a-1');
      expect(clearedAlarmId, 'a-1');
    });

    test('wraps invalid CoreIOT URL in SmartRoomApiException', () async {
      final service = CoreIotApiService(
        baseUrl: 'http://app.coreiot.io',
        deviceId: 'dev-123',
        username: 'user@example.com',
        password: 'demo-password',
      );
      addTearDown(service.dispose);
      await expectLater(
        service.fetchLatest,
        throwsA(isA<SmartRoomApiException>()),
      );
    });
  });

  group('SmartRoomController concurrency & lifecycle', () {
    test(
      'enforces MANUAL lock/clamp, notifies once, resets banner, clears alarm',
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

        // Concurrent initialize() calls are safe.
        await Future.wait(<Future<void>>[
          controller.initialize(),
          controller.initialize(),
        ]);
        expect(notifier.initialized, isTrue);

        final autoBlocked = await controller.setFanSpeed(50);
        expect(autoBlocked.success, isFalse);

        await controller.setMode(FanMode.manual);
        final speedRes = await controller.setFanSpeed(20);
        expect(speedRes.success, isTrue);
        expect(controller.snapshot?.fanSpeed, 40);

        await controller.triggerMockHighTempSpike();
        expect(controller.hasActiveHighTempAlert, isTrue);
        expect(notifier.sent.length, 1);

        controller.dismissBanner();
        expect(controller.shouldShowHighTempBanner, isFalse);

        // Cool down resets _bannerDismissed so a future spike re-shows banner.
        await controller.resetMockNormalTemperature();
        expect(controller.hasActiveHighTempAlert, isFalse);

        await controller.triggerMockHighTempSpike();
        expect(controller.shouldShowHighTempBanner, isTrue);

        final ackRes = await controller.acknowledgeAlarm(
          controller.alarms.first.id,
        );
        expect(ackRes.success, isTrue);
        expect(controller.activeUnacknowledgedAlarmCount, 0);
        expect(controller.activeAlarmCount, 1);

        final clearRes = await controller.clearAlarm(
          controller.alarms.first.id,
        );
        expect(clearRes.success, isTrue);
        expect(controller.activeAlarmCount, 0);
      },
    );

    test(
      'ignores stale in-flight refresh after updateSettings mode switch',
      () async {
        final slowCompleter = Completer<TelemetrySnapshot>();
        var callCount = 0;

        final controller = SmartRoomController(
          storage: InMemorySettingsStorage(
            const AppSettings(
              connectionMode: ConnectionMode.localGateway,
              gatewayBaseUrl: 'http://192.168.1.50:8000',
              pollIntervalSeconds: 60,
            ),
          ),
          alertNotifier: NoopAlertNotifier(),
          serviceBuilder: (settings, _) {
            callCount++;
            if (callCount == 1) {
              return _FakeService(onFetchLatest: () => slowCompleter.future);
            }
            return _FakeService(
              onFetchLatest: () async => const TelemetrySnapshot(
                temperature: 25.0,
                humidity: 50.0,
                deviceOnline: true,
                sensorOk: true,
              ),
            );
          },
        );
        addTearDown(controller.dispose);

        final initFuture = controller.initialize();
        // Give initialize() a microtask to start the slow fetchLatest().
        await Future<void>.delayed(const Duration(milliseconds: 10));

        // Switch to Mock Demo while old fetchLatest() is still pending.
        await controller.updateSettings(
          const AppSettings(
            connectionMode: ConnectionMode.mockDemo,
            pollIntervalSeconds: 60,
          ),
        );
        expect(controller.snapshot?.temperature, 25.0);

        // Now complete the stale request with old temp 99.9 -> must be ignored.
        slowCompleter.complete(
          const TelemetrySnapshot(
            temperature: 99.9,
            humidity: 10.0,
            deviceOnline: true,
            sensorOk: true,
          ),
        );
        await initFuture;
        await Future<void>.delayed(const Duration(milliseconds: 10));

        expect(controller.snapshot?.temperature, 25.0);
      },
    );

    test(
      'testConnection does not overwrite active stored CoreIOT tokens',
      () async {
        final storage = InMemorySettingsStorage(
          const AppSettings(
            connectionMode: ConnectionMode.coreIotCloud,
            coreIotBaseUrl: 'https://app.coreiot.io',
            coreIotDeviceId: 'dev-a',
            coreIotUsername: 'a@example.com',
            coreIotPassword: 'secret-a',
            pollIntervalSeconds: 60,
          ),
        );
        await storage.saveTokens('token-a', 'refresh-a');

        final controller = SmartRoomController(
          storage: storage,
          alertNotifier: NoopAlertNotifier(),
        );
        addTearDown(controller.dispose);

        // Test an invalid candidate; active tokens must remain untouched.
        final res = await controller.testConnection(
          const AppSettings(
            connectionMode: ConnectionMode.coreIotCloud,
            coreIotBaseUrl: 'http://app.coreiot.io',
            coreIotDeviceId: 'dev-b',
            coreIotUsername: 'b@example.com',
            coreIotPassword: 'secret-b',
          ),
        );
        expect(res.success, isFalse);

        final tokens = await storage.loadTokens();
        expect(tokens.token, 'token-a');
        expect(tokens.refreshToken, 'refresh-a');
      },
    );

    test('dispose during initialize does not leak timers or throw', () async {
      final storage = _DelayedSettingsStorage();
      final controller = SmartRoomController(
        storage: storage,
        alertNotifier: NoopAlertNotifier(),
      );

      final initFuture = controller.initialize();
      controller.dispose();
      storage.complete();
      await initFuture;
    });
  });
}

class _FakeService implements SmartRoomService {
  _FakeService({required this.onFetchLatest});

  final Future<TelemetrySnapshot> Function() onFetchLatest;

  @override
  Future<void> acknowledgeAlarm(String alarmId) async {}

  @override
  Future<void> clearAlarm(String alarmId) async {}

  @override
  void dispose() {}

  @override
  Future<List<AlarmItem>> fetchAlarms() async => const <AlarmItem>[];

  @override
  Future<List<TelemetryPoint>> fetchHistory(ChartTimeWindow window) async =>
      const <TelemetryPoint>[];

  @override
  Future<TelemetrySnapshot> fetchLatest() => onFetchLatest();

  @override
  Future<TelemetrySnapshot?> setFan(bool on) async => null;

  @override
  Future<TelemetrySnapshot?> setFanSpeed(int speedPercent) async => null;

  @override
  Future<TelemetrySnapshot?> setMode(FanMode mode) async => null;

  @override
  Future<ConnectionTestResult> testConnection() async =>
      const ConnectionTestResult(success: true, message: 'OK');
}

class _DelayedSettingsStorage implements SettingsStorage {
  final Completer<void> _gate = Completer<void>();

  void complete() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<void> clearTokens() async {}

  @override
  Future<AppSettings> loadSettings() async {
    await _gate.future;
    return const AppSettings();
  }

  @override
  Future<AuthTokens> loadTokens() async => const AuthTokens();

  @override
  Future<void> saveSettings(AppSettings settings) async {}

  @override
  Future<void> saveTokens(String? token, String? refreshToken) async {}
}
