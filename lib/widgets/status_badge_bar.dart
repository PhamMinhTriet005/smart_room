import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';

/// Displays status badges for Connection Mode, Device Online, CoreIOT, and T14 OTA.
class StatusBadgeBar extends StatelessWidget {
  const StatusBadgeBar({super.key, required this.mode, required this.snapshot});

  final ConnectionMode mode;
  final TelemetrySnapshot? snapshot;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onlineColor = AppTheme.onlineColorFor(Theme.of(context).brightness);
    final online = snapshot?.deviceOnline ?? false;
    final coreIotText = _coreIotStatusLabel();
    final fwText = snapshot?.firmwareVersion ?? '--';
    final otaText = snapshot?.otaState ?? '--';

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _StatusChip(
          icon: Icons.hub_outlined,
          label: mode.shortLabel,
          color: scheme.primary,
        ),
        _StatusChip(
          icon: online ? Icons.check_circle_outline : Icons.cloud_off_outlined,
          label: online ? 'Device ONLINE' : 'Device OFFLINE',
          color: online ? onlineColor : scheme.error,
        ),
        _StatusChip(
          icon: Icons.cloud_done_outlined,
          label: 'CoreIOT: $coreIotText',
          color: _coreIotStatusColor(scheme, onlineColor),
        ),
        _StatusChip(
          icon: Icons.memory_outlined,
          label: 'FW: $fwText · OTA: $otaText',
          color: scheme.secondary,
        ),
      ],
    );
  }

  String _coreIotStatusLabel() {
    if (mode == ConnectionMode.mockDemo) {
      return 'SIMULATED';
    }
    if (mode == ConnectionMode.coreIotCloud) {
      return (snapshot?.coreIotConnected ?? false)
          ? 'CONNECTED'
          : 'DISCONNECTED';
    }
    final cloudEnabled = snapshot?.cloudEnabled ?? false;
    if (!cloudEnabled) return 'TEST MODE';
    return (snapshot?.coreIotConnected ?? false) ? 'CONNECTED' : 'OFFLINE';
  }

  Color _coreIotStatusColor(ColorScheme scheme, Color onlineColor) {
    if (mode == ConnectionMode.mockDemo) {
      return scheme.tertiary;
    }
    final connected = snapshot?.coreIotConnected ?? false;
    if (mode == ConnectionMode.localGateway &&
        !(snapshot?.cloudEnabled ?? false)) {
      return scheme.onSurfaceVariant;
    }
    return connected ? onlineColor : scheme.error;
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: color, fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
