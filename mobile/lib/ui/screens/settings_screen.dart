import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:geolocator/geolocator.dart';
import '../../config/app_config.dart';
import '../../services/api_client.dart';
import '../../services/foreground_tracking_service.dart';
import '../../services/session_manager.dart';
import '../../storage/offline_queue_db.dart';
import '../theme/app_theme.dart';
import '../widgets/status_badges.dart';

class SettingsScreen extends StatefulWidget {
  final SessionData session;
  final ValueChanged<SessionData> onSessionUpdated;
  final VoidCallback onResetSetup;

  const SettingsScreen({
    super.key,
    required this.session,
    required this.onSessionUpdated,
    required this.onResetSetup,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _sessionManager = SessionManager();
  final _queueDb = OfflineQueueDb();

  late SessionData _session;
  LocationPermission _locationPermission = LocationPermission.denied;
  bool _gpsEnabled = true;
  NotificationPermission _notificationPermission = NotificationPermission.denied;
  int _pendingQueue = 0;
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();
    _session = widget.session;
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    final perm = await Geolocator.checkPermission();
    final gps = await Geolocator.isLocationServiceEnabled();
    final notif = await FlutterForegroundTask.checkNotificationPermission();
    final pending = await _queueDb.pendingCount();

    if (!mounted) return;
    setState(() {
      _locationPermission = perm;
      _gpsEnabled = gps;
      _notificationPermission = notif;
      _pendingQueue = pending;
    });
  }

  Future<void> _updateAutoTracking(bool enabled) async {
    await _sessionManager.saveTrackingPreferences(autoTrackingEnabled: enabled);
    final updated = _session.copyWith(autoTrackingEnabled: enabled);
    setState(() => _session = updated);
    widget.onSessionUpdated(updated);

    if (enabled) {
      await ForegroundTrackingController.ensureStarted(
        intervalSeconds: updated.updateIntervalSeconds,
      );
    } else {
      await ForegroundTrackingController.stop();
    }

    try {
      final api = MytrackApiClient(
        baseUrl: AppConfig.apiBaseUrl,
        deviceToken: _session.deviceToken,
        userToken: _session.userToken,
      );
      await api.updateDeviceSettings(_session.deviceId, trackingEnabled: enabled);
    } catch (_) {
      // Offline; local state still preserved
    }
  }

  Future<void> _updateInterval(int seconds) async {
    await _sessionManager.saveTrackingPreferences(updateIntervalSeconds: seconds);
    final updated = _session.copyWith(updateIntervalSeconds: seconds);
    setState(() => _session = updated);
    widget.onSessionUpdated(updated);

    if (updated.autoTrackingEnabled) {
      await ForegroundTrackingController.ensureStarted(intervalSeconds: seconds);
      ForegroundTrackingController.notifySettingsChanged();
    }

    try {
      final api = MytrackApiClient(
        baseUrl: AppConfig.apiBaseUrl,
        deviceToken: _session.deviceToken,
        userToken: _session.userToken,
      );
      await api.updateDeviceSettings(_session.deviceId, updateIntervalSeconds: seconds);
    } catch (_) {}
  }

  Future<void> _updateHighAccuracy(bool highAccuracy) async {
    await _sessionManager.saveTrackingPreferences(highAccuracy: highAccuracy);
    final updated = _session.copyWith(highAccuracy: highAccuracy);
    setState(() => _session = updated);
    widget.onSessionUpdated(updated);
    ForegroundTrackingController.notifySettingsChanged();

    try {
      final api = MytrackApiClient(
        baseUrl: AppConfig.apiBaseUrl,
        deviceToken: _session.deviceToken,
        userToken: _session.userToken,
      );
      await api.updateDeviceSettings(_session.deviceId, highAccuracy: highAccuracy);
    } catch (_) {}
  }

  Future<void> _resetSetup() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Device Setup'),
        content: const Text(
          'Background location tracking will stop on this device and you will return to the first-time setup screen. Continue?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.rose),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    setState(() => _loggingOut = true);

    await ForegroundTrackingController.stop();
    await _sessionManager.clearSession();
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onResetSetup();
  }

  String _permissionLabel(LocationPermission perm) {
    switch (perm) {
      case LocationPermission.always:
        return 'Always (Background Ready)';
      case LocationPermission.whileInUse:
        return 'While Using App';
      case LocationPermission.denied:
        return 'Denied';
      case LocationPermission.deniedForever:
        return 'Permanently Denied';
      case LocationPermission.unableToDetermine:
        return 'Unknown';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasAlways = _locationPermission == LocationPermission.always;
    final hasNotif = _notificationPermission == NotificationPermission.granted;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: RefreshIndicator(
        onRefresh: _refreshStatus,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.12),
                  child: const Icon(Icons.smartphone_rounded, color: AppTheme.primaryBlue),
                ),
                title: Text(_session.deviceName, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('Device ID: ${_session.deviceId}'),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'TRACKING',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Automatic Tracking'),
                    subtitle: const Text('Automatically track location when app opens and in background'),
                    value: _session.autoTrackingEnabled,
                    onChanged: _updateAutoTracking,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    title: const Text('Update Interval'),
                    subtitle: const Text('Target interval for GPS location sync'),
                    trailing: DropdownButton<int>(
                      value: [15, 30, 60, 120].contains(_session.updateIntervalSeconds)
                          ? _session.updateIntervalSeconds
                          : 30,
                      underline: const SizedBox.shrink(),
                      items: const [
                        DropdownMenuItem(value: 15, child: Text('15 sec')),
                        DropdownMenuItem(value: 30, child: Text('30 sec')),
                        DropdownMenuItem(value: 60, child: Text('1 min')),
                        DropdownMenuItem(value: 120, child: Text('2 min')),
                      ],
                      onChanged: (val) {
                        if (val != null) _updateInterval(val);
                      },
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('High Accuracy GPS'),
                    subtitle: const Text('Uses GPS hardware for precise coordinates'),
                    value: _session.highAccuracy,
                    onChanged: _updateHighAccuracy,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'PERMISSIONS & NOTIFICATIONS',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.location_on_outlined,
                      color: hasAlways ? AppTheme.emerald : AppTheme.amber,
                    ),
                    title: const Text('Location Permission'),
                    subtitle: Text(_permissionLabel(_locationPermission)),
                    trailing: TextButton(
                      onPressed: () async {
                        await Geolocator.openAppSettings();
                        await _refreshStatus();
                      },
                      child: const Text('Configure'),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(
                      Icons.gps_fixed_rounded,
                      color: _gpsEnabled ? AppTheme.emerald : AppTheme.rose,
                    ),
                    title: const Text('Device GPS Service'),
                    subtitle: Text(_gpsEnabled ? 'Enabled' : 'Disabled'),
                    trailing: TextButton(
                      onPressed: () async {
                        await Geolocator.openLocationSettings();
                        await _refreshStatus();
                      },
                      child: const Text('Settings'),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(
                      Icons.notifications_outlined,
                      color: hasNotif ? AppTheme.emerald : AppTheme.amber,
                    ),
                    title: const Text('Tracking Notification'),
                    subtitle: Text(
                      hasNotif
                          ? 'Allowed (permanent notification active in background)'
                          : 'Permission needed for background notification',
                    ),
                    trailing: TextButton(
                      onPressed: () async {
                        await FlutterForegroundTask.requestNotificationPermission();
                        await _refreshStatus();
                      },
                      child: const Text('Allow'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'SYNC & APP INFO',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: const Text('Offline Location Queue'),
                    subtitle: Text('$_pendingQueue point(s) waiting to sync'),
                    trailing: FilledButton.tonal(
                      onPressed: () {
                        ForegroundTrackingController.requestImmediateSync();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Sync requested')),
                        );
                      },
                      child: const Text('Sync Now'),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    title: const Text('App Version'),
                    trailing: Text(
                      'v${AppConfig.appVersion} (${AppConfig.environment})',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    title: const Text('Device ID'),
                    subtitle: Text(
                      _session.deviceId,
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const StatusPill(label: 'Linked', color: AppTheme.emerald),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.tonalIcon(
              onPressed: _loggingOut ? null : _resetSetup,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.rose.withValues(alpha: 0.12),
                foregroundColor: AppTheme.rose,
                minimumSize: const Size.fromHeight(50),
              ),
              icon: _loggingOut
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.restart_alt_rounded),
              label: const Text('Reset Device Setup', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
