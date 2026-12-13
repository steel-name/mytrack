import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

String formatRelativeTime(String? isoTimestamp) {
  if (isoTimestamp == null || isoTimestamp.isEmpty) return 'Never';
  final parsed = DateTime.tryParse(isoTimestamp)?.toLocal();
  if (parsed == null) return 'Unknown';
  final diff = DateTime.now().difference(parsed);
  if (diff.inSeconds < 10) return 'Just now';
  if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}

class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
          ] else ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class BatteryBadge extends StatelessWidget {
  final int? level;
  final bool? isCharging;

  const BatteryBadge({super.key, this.level, this.isCharging});

  @override
  Widget build(BuildContext context) {
    if (level == null) {
      return const Text('—', style: TextStyle(fontSize: 12, color: Colors.grey));
    }
    final color = level! <= 20 ? AppTheme.rose : (level! <= 45 ? AppTheme.amber : AppTheme.emerald);
    final icon = isCharging == true
        ? Icons.battery_charging_full_rounded
        : (level! <= 20 ? Icons.battery_alert_rounded : Icons.battery_std_rounded);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 2),
        Text(
          '$level%',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
        ),
      ],
    );
  }
}
