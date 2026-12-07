import 'fan_mode.dart';

/// A log event reported by the Python Local Gateway.
class GatewayEvent {
  const GatewayEvent({required this.at, required this.text});

  final String at;
  final String text;

  factory GatewayEvent.fromJson(Map<String, dynamic> json) {
    return GatewayEvent(
      at: (json['at'] ?? '--:--:--').toString(),
      text: (json['text'] ?? '').toString(),
    );
  }
}

/// 1-minute rolling average returned by the Local Gateway.
class Average1m {
  const Average1m({
    required this.temperature,
    required this.humidity,
    required this.samples,
  });

  final double temperature;
  final double humidity;
  final int samples;

  factory Average1m.fromJson(Map<String, dynamic> json) {
    return Average1m(
      temperature: _parseDouble(json['temperature']) ?? 0.0,
      humidity: _parseDouble(json['humidity']) ?? 0.0,
      samples: _parseInt(json['samples']) ?? 0,
    );
  }
}

/// A single timestamped sample used for line charts.
class TelemetryPoint {
  const TelemetryPoint({
    required this.timestamp,
    this.temperature,
    this.humidity,
    this.predTemperature5m,
    this.predHumidity5m,
  });

  final DateTime timestamp;
  final double? temperature;
  final double? humidity;
  final double? predTemperature5m;
  final double? predHumidity5m;

  bool get hasAnyMetric =>
      temperature != null ||
      humidity != null ||
      predTemperature5m != null ||
      predHumidity5m != null;
}

/// Unified telemetry and status snapshot across Mock, Gateway LAN, and CoreIOT.
class TelemetrySnapshot {
  const TelemetrySnapshot({
    this.temperature,
    this.humidity,
    this.predTemperature5m,
    this.predHumidity5m,
    this.fanOn = false,
    this.fanSpeed = 0,
    this.mode = FanMode.auto,
    this.sensorOk = true,
    this.deviceOnline = false,
    this.coreIotConnected,
    this.cloudEnabled,
    this.firmwareTitle,
    this.firmwareVersion,
    this.otaState,
    this.otaTargetVersion,
    this.otaError,
    this.lastUpdatedAt,
    this.lastCloudAt,
    this.gatewayError,
    this.events = const <GatewayEvent>[],
    this.avg1m,
  });

  final double? temperature;
  final double? humidity;
  final double? predTemperature5m;
  final double? predHumidity5m;
  final bool fanOn;
  final int fanSpeed;
  final FanMode mode;
  final bool sensorOk;
  final bool deviceOnline;
  final bool? coreIotConnected;
  final bool? cloudEnabled;
  final String? firmwareTitle;
  final String? firmwareVersion;
  final String? otaState;
  final String? otaTargetVersion;
  final String? otaError;
  final DateTime? lastUpdatedAt;
  final DateTime? lastCloudAt;
  final String? gatewayError;
  final List<GatewayEvent> events;
  final Average1m? avg1m;

  TelemetryPoint? toTelemetryPoint() {
    if (temperature == null &&
        humidity == null &&
        predTemperature5m == null &&
        predHumidity5m == null) {
      return null;
    }
    return TelemetryPoint(
      timestamp: lastUpdatedAt ?? DateTime.now(),
      temperature: temperature,
      humidity: humidity,
      predTemperature5m: predTemperature5m,
      predHumidity5m: predHumidity5m,
    );
  }

  TelemetrySnapshot copyWith({
    double? temperature,
    bool clearTemperature = false,
    double? humidity,
    bool clearHumidity = false,
    double? predTemperature5m,
    bool clearPredTemperature5m = false,
    double? predHumidity5m,
    bool clearPredHumidity5m = false,
    bool? fanOn,
    int? fanSpeed,
    FanMode? mode,
    bool? sensorOk,
    bool? deviceOnline,
    bool? coreIotConnected,
    bool? cloudEnabled,
    String? firmwareTitle,
    String? firmwareVersion,
    String? otaState,
    String? otaTargetVersion,
    String? otaError,
    DateTime? lastUpdatedAt,
    DateTime? lastCloudAt,
    String? gatewayError,
    bool clearGatewayError = false,
    List<GatewayEvent>? events,
    Average1m? avg1m,
  }) {
    return TelemetrySnapshot(
      temperature: clearTemperature ? null : (temperature ?? this.temperature),
      humidity: clearHumidity ? null : (humidity ?? this.humidity),
      predTemperature5m: clearPredTemperature5m
          ? null
          : (predTemperature5m ?? this.predTemperature5m),
      predHumidity5m: clearPredHumidity5m
          ? null
          : (predHumidity5m ?? this.predHumidity5m),
      fanOn: fanOn ?? this.fanOn,
      fanSpeed: fanSpeed ?? this.fanSpeed,
      mode: mode ?? this.mode,
      sensorOk: sensorOk ?? this.sensorOk,
      deviceOnline: deviceOnline ?? this.deviceOnline,
      coreIotConnected: coreIotConnected ?? this.coreIotConnected,
      cloudEnabled: cloudEnabled ?? this.cloudEnabled,
      firmwareTitle: firmwareTitle ?? this.firmwareTitle,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      otaState: otaState ?? this.otaState,
      otaTargetVersion: otaTargetVersion ?? this.otaTargetVersion,
      otaError: otaError ?? this.otaError,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
      lastCloudAt: lastCloudAt ?? this.lastCloudAt,
      gatewayError: clearGatewayError
          ? null
          : (gatewayError ?? this.gatewayError),
      events: events ?? this.events,
      avg1m: avg1m ?? this.avg1m,
    );
  }

  /// Parses `GET /api/status` from `gateway/gateway.py`.
  factory TelemetrySnapshot.fromGatewayStatusJson(Map<String, dynamic> json) {
    final deviceRaw = json['device'];
    final device = deviceRaw is Map<String, dynamic>
        ? deviceRaw
        : const <String, dynamic>{};

    final rawEvents = json['events'];
    final events = <GatewayEvent>[];
    if (rawEvents is List) {
      for (final item in rawEvents) {
        if (item is Map<String, dynamic>) {
          events.add(GatewayEvent.fromJson(item));
        }
      }
    }

    final avgRaw = json['avg_1m'];
    final avg1m = avgRaw is Map<String, dynamic>
        ? Average1m.fromJson(avgRaw)
        : null;

    final deviceOnline = _parseBool(json['device_online']) ?? false;
    final mqttOnline = _parseBool(json['mqtt_online']);
    final cloudEnabled = _parseBool(json['cloud_enabled']);
    final sampleAt = _parseIsoDate(json['last_sample_at']);
    final cloudAt = _parseIsoDate(json['last_cloud_at']);
    final errorText = _parseOptionalString(json['error']);

    return TelemetrySnapshot.fromDeviceJson(
      device,
      previous: TelemetrySnapshot(
        deviceOnline: deviceOnline,
        coreIotConnected: mqttOnline,
        cloudEnabled: cloudEnabled,
        lastUpdatedAt: sampleAt ?? DateTime.now(),
        lastCloudAt: cloudAt,
        gatewayError: errorText,
        events: events,
        avg1m: avg1m,
      ),
    );
  }

  /// Parses a YoloUNO device object returned directly by Gateway control POSTs.
  factory TelemetrySnapshot.fromDeviceJson(
    Map<String, dynamic> device, {
    TelemetrySnapshot? previous,
  }) {
    final hasDeviceData = device.isNotEmpty;
    return TelemetrySnapshot(
      temperature: _parseDouble(device['temperature']) ?? previous?.temperature,
      humidity: _parseDouble(device['humidity']) ?? previous?.humidity,
      predTemperature5m:
          _parseDouble(device['pred_temperature_5m']) ??
          previous?.predTemperature5m,
      predHumidity5m:
          _parseDouble(device['pred_humidity_5m']) ?? previous?.predHumidity5m,
      fanOn: _parseBool(device['fan']) ?? previous?.fanOn ?? false,
      fanSpeed: _parseInt(device['fan_speed']) ?? previous?.fanSpeed ?? 0,
      mode: device.containsKey('mode')
          ? FanMode.fromApi(_parseOptionalString(device['mode']))
          : (previous?.mode ?? FanMode.auto),
      sensorOk: _parseBool(device['sensor_ok']) ?? previous?.sensorOk ?? true,
      deviceOnline: previous?.deviceOnline ?? hasDeviceData,
      coreIotConnected: previous?.coreIotConnected,
      cloudEnabled: previous?.cloudEnabled,
      firmwareTitle:
          _parseOptionalString(device['firmware_title']) ??
          previous?.firmwareTitle,
      firmwareVersion:
          _parseOptionalString(device['firmware_version']) ??
          previous?.firmwareVersion,
      otaState: _parseOptionalString(device['ota_state']) ?? previous?.otaState,
      otaTargetVersion:
          _parseOptionalString(device['ota_target_version']) ??
          previous?.otaTargetVersion,
      otaError: _parseOptionalString(device['ota_error']) ?? previous?.otaError,
      lastUpdatedAt: previous?.lastUpdatedAt ?? DateTime.now(),
      lastCloudAt: previous?.lastCloudAt,
      gatewayError: previous?.gatewayError,
      events: previous?.events ?? const <GatewayEvent>[],
      avg1m: previous?.avg1m,
    );
  }

  /// Parses CoreIOT `/api/plugins/telemetry/DEVICE/{id}/values/timeseries`.
  factory TelemetrySnapshot.fromCoreIotTimeseries(
    Map<String, dynamic> json, {
    bool? activeOverride,
    DateTime? now,
  }) {
    final referenceNow = now ?? DateTime.now();

    dynamic latestValue(String key) {
      final entries = json[key];
      if (entries is List && entries.isNotEmpty) {
        final first = entries.first;
        if (first is Map<String, dynamic>) {
          return first['value'];
        }
      }
      return null;
    }

    int? latestTs(String key) {
      final entries = json[key];
      if (entries is List && entries.isNotEmpty) {
        final first = entries.first;
        if (first is Map<String, dynamic>) {
          return _parseInt(first['ts']);
        }
      }
      return null;
    }

    int? maxTs;
    for (final key in json.keys) {
      final ts = latestTs(key);
      if (ts != null && (maxTs == null || ts > maxTs)) {
        maxTs = ts;
      }
    }

    final lastUpdated = maxTs != null
        ? DateTime.fromMillisecondsSinceEpoch(maxTs)
        : null;
    final inferredOnline =
        lastUpdated != null &&
        referenceNow.difference(lastUpdated).abs() <=
            const Duration(seconds: 60);

    final temperature = _parseDouble(latestValue('temperature'));
    final humidity = _parseDouble(latestValue('humidity'));
    final predTemp = _parseDouble(latestValue('pred_temperature_5m'));
    final predHum = _parseDouble(latestValue('pred_humidity_5m'));
    final fanOn = _parseBool(latestValue('fan')) ?? false;
    final fanSpeed = _parseInt(latestValue('fan_speed')) ?? 0;
    final mode = FanMode.fromApi(_parseOptionalString(latestValue('mode')));
    final fwVersion =
        _parseOptionalString(latestValue('firmware_version')) ??
        _parseOptionalString(latestValue('current_fw_version'));
    final otaState =
        _parseOptionalString(latestValue('ota_state')) ??
        _parseOptionalString(latestValue('fw_state'));

    return TelemetrySnapshot(
      temperature: temperature,
      humidity: humidity,
      predTemperature5m: predTemp,
      predHumidity5m: predHum,
      fanOn: fanOn,
      fanSpeed: fanSpeed,
      mode: mode,
      sensorOk: temperature != null || humidity != null,
      deviceOnline: activeOverride ?? inferredOnline,
      coreIotConnected: true,
      cloudEnabled: true,
      firmwareVersion: fwVersion,
      otaState: otaState,
      lastUpdatedAt: lastUpdated,
      lastCloudAt: lastUpdated,
    );
  }
}

double? _parseDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

int? _parseInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) {
    final trimmed = value.trim();
    return int.tryParse(trimmed) ?? double.tryParse(trimmed)?.round();
  }
  return null;
}

bool? _parseBool(dynamic value) {
  if (value == null) return null;
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final lower = value.trim().toLowerCase();
    if (lower == 'true' || lower == '1' || lower == 'on') return true;
    if (lower == 'false' || lower == '0' || lower == 'off') return false;
  }
  return null;
}

String? _parseOptionalString(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

DateTime? _parseIsoDate(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text);
}
