import 'fan_mode.dart';

const int _maxEpochMs = 8640000000000000;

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

  static Average1m? tryFromJson(Map<String, dynamic> json) {
    final temp = _parseDouble(json['temperature']);
    final hum = _parseDouble(json['humidity']);
    final samples = _parseInt(json['samples']);
    if (temp == null || hum == null || samples == null) {
      return null;
    }
    return Average1m(temperature: temp, humidity: hum, samples: samples);
  }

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
      _isFiniteNonNull(temperature) ||
      _isFiniteNonNull(humidity) ||
      _isFiniteNonNull(predTemperature5m) ||
      _isFiniteNonNull(predHumidity5m);

  /// Merges non-null finite metrics from [other], preferring [other]'s values.
  TelemetryPoint mergeWith(TelemetryPoint other) {
    return TelemetryPoint(
      timestamp: timestamp,
      temperature: other.temperature != null && other.temperature!.isFinite
          ? other.temperature
          : temperature,
      humidity: other.humidity != null && other.humidity!.isFinite
          ? other.humidity
          : humidity,
      predTemperature5m:
          other.predTemperature5m != null && other.predTemperature5m!.isFinite
          ? other.predTemperature5m
          : predTemperature5m,
      predHumidity5m:
          other.predHumidity5m != null && other.predHumidity5m!.isFinite
          ? other.predHumidity5m
          : predHumidity5m,
    );
  }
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
    this.sensorOk = false,
    this.deviceOnline = false,
    this.coreIotConnected,
    this.cloudEnabled,
    this.firmwareTitle,
    this.firmwareVersion,
    this.otaState,
    this.otaTargetVersion,
    this.otaError,
    this.lastUpdatedAt,
    this.sensorTimestamp,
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
  final DateTime? sensorTimestamp;
  final DateTime? lastCloudAt;
  final String? gatewayError;
  final List<GatewayEvent> events;
  final Average1m? avg1m;

  /// Converts this snapshot into a chart point when valid sensor data exists.
  TelemetryPoint? toTelemetryPoint() {
    if (!sensorOk) return null;
    final hasAny =
        _isFiniteNonNull(temperature) ||
        _isFiniteNonNull(humidity) ||
        _isFiniteNonNull(predTemperature5m) ||
        _isFiniteNonNull(predHumidity5m);
    if (!hasAny) {
      return null;
    }
    final ts = sensorTimestamp ?? lastUpdatedAt;
    if (ts == null) return null;
    return TelemetryPoint(
      timestamp: ts,
      temperature: _finiteOrNull(temperature),
      humidity: _finiteOrNull(humidity),
      predTemperature5m: _finiteOrNull(predTemperature5m),
      predHumidity5m: _finiteOrNull(predHumidity5m),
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
    DateTime? sensorTimestamp,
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
      sensorTimestamp: sensorTimestamp ?? this.sensorTimestamp,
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
        ? Average1m.tryFromJson(avgRaw)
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
        sensorOk: false,
        lastUpdatedAt: sampleAt,
        sensorTimestamp: sampleAt,
        lastCloudAt: cloudAt,
        gatewayError: errorText,
        events: events,
        avg1m: avg1m,
      ),
    );
  }

  /// Parses a YoloUNO device object returned directly by Gateway control POSTs.
  ///
  /// Uses `containsKey` so explicit JSON `null` values clear stale cached fields
  /// rather than keeping old values from [previous].
  factory TelemetrySnapshot.fromDeviceJson(
    Map<String, dynamic> device, {
    TelemetrySnapshot? previous,
    bool markOnline = false,
  }) {
    final hasDeviceData = device.isNotEmpty;
    final now = markOnline ? DateTime.now() : null;

    double? readDouble(String key, double? fallback) =>
        device.containsKey(key) ? _parseDouble(device[key]) : fallback;

    String? readString(String key, String? fallback) =>
        device.containsKey(key) ? _parseOptionalString(device[key]) : fallback;

    final temperature = readDouble('temperature', previous?.temperature);
    final humidity = readDouble('humidity', previous?.humidity);
    final predTemp = readDouble(
      'pred_temperature_5m',
      previous?.predTemperature5m,
    );
    final predHum = readDouble('pred_humidity_5m', previous?.predHumidity5m);
    final sensorOk = device.containsKey('sensor_ok')
        ? (_parseBool(device['sensor_ok']) ?? false)
        : (hasDeviceData ? (previous?.sensorOk ?? false) : false);

    return TelemetrySnapshot(
      temperature: temperature,
      humidity: humidity,
      predTemperature5m: predTemp,
      predHumidity5m: predHum,
      fanOn: device.containsKey('fan')
          ? (_parseBool(device['fan']) ?? false)
          : (previous?.fanOn ?? false),
      fanSpeed: device.containsKey('fan_speed')
          ? (_parseInt(device['fan_speed']) ?? 0)
          : (previous?.fanSpeed ?? 0),
      mode: device.containsKey('mode')
          ? FanMode.fromApi(_parseOptionalString(device['mode']))
          : (previous?.mode ?? FanMode.auto),
      sensorOk: sensorOk,
      deviceOnline: markOnline
          ? true
          : (previous?.deviceOnline ?? hasDeviceData),
      coreIotConnected: previous?.coreIotConnected,
      cloudEnabled: previous?.cloudEnabled,
      firmwareTitle: readString('firmware_title', previous?.firmwareTitle),
      firmwareVersion: readString(
        'firmware_version',
        previous?.firmwareVersion,
      ),
      otaState: readString('ota_state', previous?.otaState),
      otaTargetVersion: readString(
        'ota_target_version',
        previous?.otaTargetVersion,
      ),
      otaError: readString('ota_error', previous?.otaError),
      lastUpdatedAt: now ?? previous?.lastUpdatedAt,
      sensorTimestamp: sensorOk ? (now ?? previous?.sensorTimestamp) : null,
      lastCloudAt: previous?.lastCloudAt,
      gatewayError: markOnline ? null : previous?.gatewayError,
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

    _TsEntry? latestEntry(String key) {
      final entries = json[key];
      if (entries is! List || entries.isEmpty) return null;
      _TsEntry? newest;
      for (final raw in entries) {
        if (raw is! Map<String, dynamic>) continue;
        final ts = _parseInt(raw['ts']);
        final entry = _TsEntry(ts: ts, value: raw['value']);
        if (newest == null) {
          newest = entry;
        } else if (ts != null && (newest.ts == null || ts > newest.ts!)) {
          newest = entry;
        }
      }
      return newest;
    }

    _TsEntry? pickNewer(String primary, String fallback) {
      final a = latestEntry(primary);
      final b = latestEntry(fallback);
      if (a == null) return b;
      if (b == null) return a;
      if (a.ts != null && b.ts != null) {
        return a.ts! >= b.ts! ? a : b;
      }
      return a.value != null ? a : b;
    }

    int? maxTsForKeys(Iterable<String> keys) {
      int? maxTs;
      for (final key in keys) {
        final ts = latestEntry(key)?.ts;
        if (ts != null &&
            ts > 0 &&
            ts <= _maxEpochMs &&
            (maxTs == null || ts > maxTs)) {
          maxTs = ts;
        }
      }
      return maxTs;
    }

    const sensorKeys = <String>['temperature', 'humidity'];
    const controlKeys = <String>['fan', 'fan_speed', 'mode'];
    final sensorMaxTs = maxTsForKeys(sensorKeys);
    final controlMaxTs = maxTsForKeys(<String>[...sensorKeys, ...controlKeys]);
    final allMaxTs = maxTsForKeys(json.keys);

    final lastUpdated = _parseEpochDateTime(controlMaxTs ?? allMaxTs);
    final sensorTime = _parseEpochDateTime(sensorMaxTs);
    final inferredOnline =
        lastUpdated != null &&
        referenceNow.difference(lastUpdated).abs() <=
            const Duration(seconds: 60);

    final temperature = _parseDouble(latestEntry('temperature')?.value);
    final humidity = _parseDouble(latestEntry('humidity')?.value);
    final predTemp = _parseDouble(latestEntry('pred_temperature_5m')?.value);
    final predHum = _parseDouble(latestEntry('pred_humidity_5m')?.value);
    final fanOn = _parseBool(latestEntry('fan')?.value) ?? false;
    final fanSpeed = _parseInt(latestEntry('fan_speed')?.value) ?? 0;
    final mode = FanMode.fromApi(
      _parseOptionalString(latestEntry('mode')?.value),
    );
    final fwTitle = _parseOptionalString(
      pickNewer('firmware_title', 'current_fw_title')?.value,
    );
    final fwVersion = _parseOptionalString(
      pickNewer('firmware_version', 'current_fw_version')?.value,
    );
    final otaState = _parseOptionalString(
      pickNewer('ota_state', 'fw_state')?.value,
    );
    final otaError = _parseOptionalString(
      pickNewer('ota_error', 'fw_error')?.value,
    );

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
      firmwareTitle: fwTitle,
      firmwareVersion: fwVersion,
      otaState: otaState,
      otaError: otaError,
      lastUpdatedAt: lastUpdated,
      sensorTimestamp: sensorTime,
      lastCloudAt: lastUpdated,
    );
  }
}

class _TsEntry {
  const _TsEntry({required this.ts, required this.value});

  final int? ts;
  final dynamic value;
}

bool _isFiniteNonNull(double? value) => value != null && value.isFinite;

double? _finiteOrNull(double? value) =>
    (value != null && value.isFinite) ? value : null;

double? _parseDouble(dynamic value) {
  if (value == null) return null;
  double? parsed;
  if (value is num) {
    parsed = value.toDouble();
  } else if (value is String) {
    parsed = double.tryParse(value.trim());
  }
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

int? _parseInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) {
    if (!value.isFinite) return null;
    return value.round();
  }
  if (value is String) {
    final trimmed = value.trim();
    final direct = int.tryParse(trimmed);
    if (direct != null) return direct;
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) return null;
    return parsed.round();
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

DateTime? _parseEpochDateTime(int? ms) {
  if (ms == null || ms <= 0 || ms > _maxEpochMs) return null;
  return DateTime.fromMillisecondsSinceEpoch(ms);
}
