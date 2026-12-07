/// Supported backend connection modes for SmartRoom Mobile.
enum ConnectionMode {
  coreIotCloud(
    storageKey: 'coreiot_cloud',
    label: 'CoreIOT Cloud',
    shortLabel: 'CoreIOT',
    description:
        'Remote monitoring and RPC control over any network via CoreIOT Cloud.',
  ),
  localGateway(
    storageKey: 'local_gateway',
    label: 'Local Gateway LAN',
    shortLabel: 'Gateway LAN',
    description:
        'Direct HTTP polling and control through the FastAPI Local Gateway.',
  ),
  mockDemo(
    storageKey: 'mock_demo',
    label: 'Mock Demo Mode',
    shortLabel: 'Mock Demo',
    description: 'Hardware-free simulator for testing telemetry, TinyML, PWM, and alerts.',
  );

  const ConnectionMode({
    required this.storageKey,
    required this.label,
    required this.shortLabel,
    required this.description,
  });

  final String storageKey;
  final String label;
  final String shortLabel;
  final String description;

  static ConnectionMode fromStorageKey(String? key) {
    for (final mode in values) {
      if (mode.storageKey == key) {
        return mode;
      }
    }
    return ConnectionMode.mockDemo;
  }
}
