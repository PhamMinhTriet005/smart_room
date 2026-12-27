import 'package:material_ui/material_ui.dart';

/// Persistent top banner displayed when a High Temperature alarm is active.
class HighTempBanner extends StatelessWidget {
  const HighTempBanner({
    super.key,
    required this.temperature,
    required this.onViewAlerts,
    required this.onDismiss,
  });

  final double? temperature;
  final VoidCallback onViewAlerts;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final message = _buildMessage();

    return Material(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: scheme.onErrorContainer,
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: onViewAlerts,
              style: TextButton.styleFrom(
                foregroundColor: scheme.onErrorContainer,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('Alerts'),
            ),
            IconButton(
              onPressed: onDismiss,
              tooltip: 'Dismiss alert banner',
              icon: Icon(Icons.close, color: scheme.onErrorContainer, size: 18),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }

  String _buildMessage() {
    final temp = temperature;
    if (temp != null && temp.isFinite) {
      if (temp > 30.0) {
        return 'High Temperature Alert (${temp.toStringAsFixed(1)} °C > 30 °C)';
      }
      return 'High Temperature Alarm Active (${temp.toStringAsFixed(1)} °C · clears ≤29 °C)';
    }
    return 'High Temperature Alarm Active (> 30 °C)';
  }
}
