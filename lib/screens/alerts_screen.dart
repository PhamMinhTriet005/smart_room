import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../state/smart_room_controller.dart';
import '../theme/app_theme.dart';

/// Displays High Temperature (>30 C) alarms with severity, timestamps, ack & clear.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({
    super.key,
    required this.controller,
    required this.onShowMessage,
  });

  final SmartRoomController controller;
  final void Function(String message, {bool isError}) onShowMessage;

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  final Set<String> _busyAlarmIds = <String>{};

  Future<void> _runAlarmAction(
    String alarmId,
    Future<CommandResult> Function() action,
  ) async {
    if (_busyAlarmIds.contains(alarmId)) return;
    setState(() => _busyAlarmIds.add(alarmId));
    try {
      final result = await action();
      if (!mounted) return;
      widget.onShowMessage(result.message, isError: !result.success);
    } finally {
      if (mounted) {
        setState(() => _busyAlarmIds.remove(alarmId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final alarms = controller.alarms;
    final alarmError = controller.alarmErrorMessage;

    return RefreshIndicator(
      onRefresh: controller.refreshNow,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _AlertsHeaderCard(
            unackCount: controller.activeUnacknowledgedAlarmCount,
            activeCount: controller.activeAlarmCount,
            hasActiveHighTempAlert: controller.hasActiveHighTempAlert,
            isMockMode: controller.isMockMode,
            onSimulateSpike: () async {
              await controller.triggerMockHighTempSpike();
              widget.onShowMessage(
                'Simulated High Temperature (>30 °C) alarm.',
              );
            },
            onCoolDown: () async {
              await controller.resetMockNormalTemperature();
              widget.onShowMessage('Simulated temperature drop (<=29 °C).');
            },
          ),
          if (alarmError != null) ...[
            const SizedBox(height: 12),
            _AlarmErrorCard(
              message: alarmError,
              onRetry: controller.refreshNow,
            ),
          ],
          const SizedBox(height: 14),
          if (alarms.isEmpty && alarmError == null)
            const _EmptyAlarmsCard()
          else
            for (final alarm in alarms) ...[
              _AlarmTileCard(
                alarm: alarm,
                isBusy: _busyAlarmIds.contains(alarm.id),
                onAcknowledge:
                    alarm.isActiveUnacknowledged && alarm.canAcknowledge
                    ? () => _runAlarmAction(
                        alarm.id,
                        () => controller.acknowledgeAlarm(alarm.id),
                      )
                    : null,
                onClear: !alarm.isCleared && alarm.canAcknowledge
                    ? () => _runAlarmAction(
                        alarm.id,
                        () => controller.clearAlarm(alarm.id),
                      )
                    : null,
              ),
              const SizedBox(height: 10),
            ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _AlertsHeaderCard extends StatelessWidget {
  const _AlertsHeaderCard({
    required this.unackCount,
    required this.activeCount,
    required this.hasActiveHighTempAlert,
    required this.isMockMode,
    required this.onSimulateSpike,
    required this.onCoolDown,
  });

  final int unackCount;
  final int activeCount;
  final bool hasActiveHighTempAlert;
  final bool isMockMode;
  final VoidCallback onSimulateSpike;
  final VoidCallback onCoolDown;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final warningColor = AppTheme.warningColorFor(Theme.of(context).brightness);

    final bool hasUnack = unackCount > 0;
    final bool hasActiveAck =
        !hasUnack && (activeCount > 0 || hasActiveHighTempAlert);

    final IconData icon;
    final Color color;
    final String title;

    if (hasUnack) {
      icon = Icons.notifications_active_outlined;
      color = scheme.error;
      title =
          '$unackCount Unacknowledged High-Temp Alarm${unackCount == 1 ? '' : 's'}';
    } else if (hasActiveAck) {
      icon = Icons.warning_amber_rounded;
      color = warningColor;
      title = 'High-Temp Alarm Active (Acknowledged)';
    } else {
      icon = Icons.notifications_none_outlined;
      color = scheme.primary;
      title = 'All Clear · Threshold >30 °C';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'SmartRoom T12 RuleChain triggers an alarm above 30 °C and clears below or at 29 °C.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            if (isMockMode) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: onSimulateSpike,
                    icon: const Icon(Icons.warning_amber_rounded),
                    label: const Text('Simulate High Temp Alarm'),
                  ),
                  if (hasActiveHighTempAlert)
                    OutlinedButton.icon(
                      onPressed: onCoolDown,
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Cool Down (<=29 °C)'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AlarmErrorCard extends StatelessWidget {
  const _AlarmErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: scheme.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: scheme.onErrorContainer),
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _AlarmTileCard extends StatelessWidget {
  const _AlarmTileCard({
    required this.alarm,
    required this.isBusy,
    this.onAcknowledge,
    this.onClear,
  });

  final AlarmItem alarm;
  final bool isBusy;
  final VoidCallback? onAcknowledge;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final brightness = Theme.of(context).brightness;
    final fmt = DateFormat('dd/MM/yyyy HH:mm:ss');

    final statusColor = switch (alarm.status) {
      AlarmStatus.active => scheme.error,
      AlarmStatus.acknowledged => AppTheme.warningColorFor(brightness),
      AlarmStatus.cleared => AppTheme.onlineColorFor(brightness),
    };

    final lastTriggered = alarm.lastTriggeredAt;
    final hasSeparateLastTriggered =
        lastTriggered != null &&
        lastTriggered.difference(alarm.createdAt).inSeconds.abs() >= 2;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  alarm.isCleared
                      ? Icons.check_circle_outline
                      : Icons.thermostat_auto_outlined,
                  color: statusColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    alarm.type,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    alarm.status.label,
                    style: textTheme.labelSmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  'Severity: ${alarm.severity.label}',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (alarm.temperature != null)
                  Text(
                    'Temp: ${alarm.temperature!.toStringAsFixed(1)} °C',
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (hasSeparateLastTriggered)
              Text(
                'Last triggered: ${fmt.format(lastTriggered.toLocal())}',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            Text(
              'Started: ${fmt.format(alarm.createdAt.toLocal())}',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (alarm.acknowledgedAt != null)
              Text(
                'Acknowledged: ${fmt.format(alarm.acknowledgedAt!.toLocal())}',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            if (alarm.clearedAt != null)
              Text(
                'Cleared: ${fmt.format(alarm.clearedAt!.toLocal())}',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            if (alarm.details != null) ...[
              const SizedBox(height: 6),
              Text(alarm.details!, style: textTheme.bodySmall),
            ],
            if (onAcknowledge != null || onClear != null) ...[
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (onClear != null)
                    OutlinedButton(
                      onPressed: isBusy ? null : onClear,
                      child: const Text('Clear'),
                    ),
                  if (onAcknowledge != null)
                    FilledButton.tonal(
                      onPressed: isBusy ? null : onAcknowledge,
                      child: Text(isBusy ? 'Working...' : 'Acknowledge'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyAlarmsCard extends StatelessWidget {
  const _EmptyAlarmsCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 36),
        child: Column(
          children: [
            Icon(
              Icons.verified_user_outlined,
              size: 42,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              'No High Temperature alarms recorded',
              style: Theme.of(context).textTheme.titleSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Alarms appear here whenever temperature exceeds 30 °C.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
