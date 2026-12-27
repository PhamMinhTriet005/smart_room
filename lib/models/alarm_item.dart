const int _maxEpochMs = 8640000000000000;

/// Severity levels aligned with CoreIOT / ThingsBoard alarms.
enum AlarmSeverity {
  critical(label: 'CRITICAL'),
  major(label: 'MAJOR'),
  minor(label: 'MINOR'),
  warning(label: 'WARNING'),
  indeterminate(label: 'INFO');

  const AlarmSeverity({required this.label});

  final String label;

  static AlarmSeverity fromApi(String? value) {
    switch (value?.trim().toUpperCase()) {
      case 'CRITICAL':
        return AlarmSeverity.critical;
      case 'MAJOR':
        return AlarmSeverity.major;
      case 'MINOR':
        return AlarmSeverity.minor;
      case 'WARNING':
        return AlarmSeverity.warning;
      default:
        return AlarmSeverity.indeterminate;
    }
  }
}

/// Lifecycle status derived from CoreIOT alarm states.
enum AlarmStatus {
  active(label: 'Active'),
  acknowledged(label: 'Acknowledged'),
  cleared(label: 'Cleared');

  const AlarmStatus({required this.label});

  final String label;

  static AlarmStatus fromCoreIotStatus(String? value) {
    final normalized = value?.trim().toUpperCase() ?? '';
    if (normalized.startsWith('CLEARED')) {
      return AlarmStatus.cleared;
    }
    if (normalized == 'ACTIVE_ACK') {
      return AlarmStatus.acknowledged;
    }
    return AlarmStatus.active;
  }
}

/// Represents a SmartRoom High Temperature (>30 C) or CoreIOT device alarm.
class AlarmItem {
  const AlarmItem({
    required this.id,
    required this.type,
    required this.severity,
    required this.status,
    required this.createdAt,
    this.lastTriggeredAt,
    this.clearedAt,
    this.acknowledgedAt,
    this.temperature,
    this.details,
    this.canAcknowledge = true,
  });

  final String id;
  final String type;
  final AlarmSeverity severity;
  final AlarmStatus status;
  final DateTime createdAt;
  final DateTime? lastTriggeredAt;
  final DateTime? clearedAt;
  final DateTime? acknowledgedAt;
  final double? temperature;
  final String? details;
  final bool canAcknowledge;

  bool get isActiveUnacknowledged => status == AlarmStatus.active;
  bool get isCleared => status == AlarmStatus.cleared;
  bool get isHighTemperature => type.toLowerCase().contains('temp');

  AlarmItem copyWith({
    AlarmStatus? status,
    DateTime? lastTriggeredAt,
    DateTime? clearedAt,
    DateTime? acknowledgedAt,
    double? temperature,
    String? details,
  }) {
    return AlarmItem(
      id: id,
      type: type,
      severity: severity,
      status: status ?? this.status,
      createdAt: createdAt,
      lastTriggeredAt: lastTriggeredAt ?? this.lastTriggeredAt,
      clearedAt: clearedAt ?? this.clearedAt,
      acknowledgedAt: acknowledgedAt ?? this.acknowledgedAt,
      temperature: temperature ?? this.temperature,
      details: details ?? this.details,
      canAcknowledge: canAcknowledge,
    );
  }

  /// Parses an entry from `GET /api/alarm/DEVICE/{deviceId}` `data[]`.
  factory AlarmItem.fromCoreIotJson(Map<String, dynamic> json) {
    final idField = json['id'];
    String id = '';
    if (idField is Map<String, dynamic>) {
      id = (idField['id'] ?? '').toString().trim();
    } else if (idField != null) {
      id = idField.toString().trim();
    }

    final createdMs = _parseTimestampMs(json['createdTime']);
    final endMs = _parseTimestampMs(json['endTs']);
    final ackMs = _parseTimestampMs(json['ackTs']);
    final clearMs = _parseTimestampMs(json['clearTs']);

    final detailsMap = json['details'];
    double? temp;
    String? detailsText;
    if (detailsMap is Map<String, dynamic>) {
      final rawTemp = detailsMap['temperature'];
      if (rawTemp is num && rawTemp.isFinite) {
        temp = rawTemp.toDouble();
      } else if (rawTemp is String) {
        final parsed = double.tryParse(rawTemp.trim());
        if (parsed != null && parsed.isFinite) {
          temp = parsed;
        }
      }
      final rawMsg = detailsMap['message'] ?? detailsMap['detail'];
      if (rawMsg != null && rawMsg.toString().trim().isNotEmpty) {
        detailsText = rawMsg.toString().trim();
      }
    }

    final rawStatus = json['status']?.toString().trim() ?? '';
    final ackFlag = json['acknowledged'] == true;
    final clearedFlag = json['cleared'] == true;
    final status = rawStatus.isNotEmpty
        ? AlarmStatus.fromCoreIotStatus(rawStatus)
        : clearedFlag
        ? AlarmStatus.cleared
        : ackFlag
        ? AlarmStatus.acknowledged
        : AlarmStatus.active;

    final createdAt = createdMs != null
        ? DateTime.fromMillisecondsSinceEpoch(createdMs)
        : DateTime.now();
    final lastTriggeredAt = endMs != null
        ? DateTime.fromMillisecondsSinceEpoch(endMs)
        : createdAt;

    return AlarmItem(
      id: id.isEmpty ? 'alarm-${createdMs ?? 0}' : id,
      type: (json['type'] ?? 'High Temperature').toString(),
      severity: AlarmSeverity.fromApi(json['severity']?.toString()),
      status: status,
      createdAt: createdAt,
      lastTriggeredAt: lastTriggeredAt,
      clearedAt: clearMs != null
          ? DateTime.fromMillisecondsSinceEpoch(clearMs)
          : null,
      acknowledgedAt: ackMs != null
          ? DateTime.fromMillisecondsSinceEpoch(ackMs)
          : null,
      temperature: temp,
      details: detailsText,
      canAcknowledge: id.isNotEmpty,
    );
  }
}

int? _parseTimestampMs(dynamic value) {
  int? ms;
  if (value is int) {
    ms = value;
  } else if (value is num) {
    if (!value.isFinite) return null;
    ms = value.round();
  } else if (value is String) {
    ms = int.tryParse(value.trim());
  }
  if (ms == null || ms <= 0 || ms > _maxEpochMs) return null;
  return ms;
}
