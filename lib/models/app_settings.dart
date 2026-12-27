import 'connection_mode.dart';

/// User theme preference persisted locally.
enum AppThemePreference {
  system(storageKey: 'system', label: 'System'),
  light(storageKey: 'light', label: 'Light'),
  dark(storageKey: 'dark', label: 'Dark');

  const AppThemePreference({required this.storageKey, required this.label});

  final String storageKey;
  final String label;

  static AppThemePreference fromStorageKey(String? key) {
    for (final value in values) {
      if (value.storageKey == key) {
        return value;
      }
    }
    return AppThemePreference.system;
  }
}

/// Persisted user configuration without any hardcoded secrets.
class AppSettings {
  const AppSettings({
    this.connectionMode = ConnectionMode.mockDemo,
    this.coreIotBaseUrl = defaultCoreIotBaseUrl,
    this.coreIotDeviceId = '',
    this.coreIotUsername = '',
    this.coreIotPassword = '',
    this.gatewayBaseUrl = defaultGatewayBaseUrl,
    this.pollIntervalSeconds = defaultPollIntervalSeconds,
    this.notificationsEnabled = true,
    this.themePreference = AppThemePreference.system,
  });

  static const String defaultCoreIotBaseUrl = 'https://app.coreiot.io';
  static const String defaultGatewayBaseUrl = 'http://192.168.1.100:8000';
  static const int defaultPollIntervalSeconds = 5;

  final ConnectionMode connectionMode;
  final String coreIotBaseUrl;
  final String coreIotDeviceId;
  final String coreIotUsername;
  final String coreIotPassword;
  final String gatewayBaseUrl;
  final int pollIntervalSeconds;
  final bool notificationsEnabled;
  final AppThemePreference themePreference;

  /// Validates an HTTP/HTTPS base URL without query params or fragments.
  /// Returns an error message when invalid, or `null` when valid.
  static String? validateHttpUrl(String raw, {bool requireHttps = false}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'URL is required.';
    }
    if (RegExp(r'\s').hasMatch(trimmed)) {
      return 'URL cannot contain spaces.';
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return 'Enter a valid URL starting with ${requireHttps ? 'https://' : 'http:// or https://'}.';
    }
    final scheme = uri.scheme.toLowerCase();
    if (requireHttps) {
      final isLocal =
          uri.host == 'localhost' ||
          uri.host == '127.0.0.1' ||
          uri.host == '10.0.2.2';
      if (scheme != 'https' && !(scheme == 'http' && isLocal)) {
        return 'Use https:// for CoreIOT Cloud URLs.';
      }
    } else if (scheme != 'http' && scheme != 'https') {
      return 'URL must start with http:// or https://.';
    }
    if (uri.hasQuery || uri.hasFragment) {
      return 'Base URL must not include query parameters or fragments.';
    }
    if (uri.hasPort && (uri.port <= 0 || uri.port > 65535)) {
      return 'Port must be between 1 and 65535.';
    }
    return null;
  }

  /// Validates a CoreIOT Device ID UUID/path token.
  static String? validateDeviceId(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'Device ID is required.';
    }
    if (RegExp(r'[\s/?#%]').hasMatch(trimmed)) {
      return 'Device ID contains invalid characters.';
    }
    return null;
  }

  String get normalizedCoreIotBaseUrl {
    final stripped = _stripTrailingSlash(coreIotBaseUrl.trim());
    return stripped.isEmpty ? defaultCoreIotBaseUrl : stripped;
  }

  String get normalizedGatewayBaseUrl {
    final stripped = _stripTrailingSlash(gatewayBaseUrl.trim());
    return stripped.isEmpty ? defaultGatewayBaseUrl : stripped;
  }

  bool get isCoreIotConfigured =>
      validateHttpUrl(normalizedCoreIotBaseUrl, requireHttps: true) == null &&
      validateDeviceId(coreIotDeviceId) == null &&
      coreIotUsername.trim().isNotEmpty &&
      coreIotPassword.isNotEmpty;

  bool get isGatewayConfigured =>
      validateHttpUrl(normalizedGatewayBaseUrl) == null;

  AppSettings copyWith({
    ConnectionMode? connectionMode,
    String? coreIotBaseUrl,
    String? coreIotDeviceId,
    String? coreIotUsername,
    String? coreIotPassword,
    String? gatewayBaseUrl,
    int? pollIntervalSeconds,
    bool? notificationsEnabled,
    AppThemePreference? themePreference,
  }) {
    return AppSettings(
      connectionMode: connectionMode ?? this.connectionMode,
      coreIotBaseUrl: coreIotBaseUrl ?? this.coreIotBaseUrl,
      coreIotDeviceId: coreIotDeviceId ?? this.coreIotDeviceId,
      coreIotUsername: coreIotUsername ?? this.coreIotUsername,
      coreIotPassword: coreIotPassword ?? this.coreIotPassword,
      gatewayBaseUrl: gatewayBaseUrl ?? this.gatewayBaseUrl,
      pollIntervalSeconds: pollIntervalSeconds ?? this.pollIntervalSeconds,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      themePreference: themePreference ?? this.themePreference,
    );
  }

  static String _stripTrailingSlash(String url) {
    var result = url;
    while (result.endsWith('/')) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }
}
