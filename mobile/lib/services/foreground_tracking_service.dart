import 'dart:async';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../models/tracking_models.dart';
import '../storage/offline_queue_db.dart';
import 'api_client.dart';
import 'location_tracker_service.dart';
import 'sync_engine.dart';

@pragma('vm:entry-point')
void startMytrackForegroundCallback() {
  FlutterForegroundTask.setTaskHandler(MytrackTaskHandler());
}

class MytrackTaskHandler extends TaskHandler {
  LocationTrackerService? _tracker;
  final OfflineQueueDb _queueDb = OfflineQueueDb();

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    await _initTrackerFromPrefs();
    await _runTickAndReport();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    unawaited(_runTickAndReport());
  }

  @override
  void onReceiveData(Object data) {
    if (data is Map) {
      final action = data['action'];
      if (action == 'sync_now') {
        unawaited(_runTickAndReport());
      } else if (action == 'reload_settings') {
        unawaited(_reloadAndTick());
      }
    }
  }

  @override
  void onNotificationButtonPressed(String id) {
    if (id == 'stop_tracking') {
      FlutterForegroundTask.sendDataToMain({'event': 'stopped_from_notification'});
      unawaited(FlutterForegroundTask.stopService());
    }
  }

  @override
  Future<void> onDestroy(DateTime timestamp) async {
    _tracker?.stop();
    _tracker = null;
  }

  Future<void> _initTrackerFromPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final deviceToken = prefs.getString('mytrack_device_token') ?? '';
    if (deviceToken.isEmpty) return;

    final interval = prefs.getInt('mytrack_update_interval') ?? AppConfig.defaultUpdateIntervalSeconds;
    final highAccuracy = prefs.getBool('mytrack_high_accuracy') ?? true;
    final autoEnabled = prefs.getBool('mytrack_auto_tracking') ?? true;

    final apiClient = MytrackApiClient(
      baseUrl: AppConfig.apiBaseUrl,
      deviceToken: deviceToken,
    );
    final syncEngine = SyncEngine(queueDb: _queueDb, apiClient: apiClient);
    _tracker = LocationTrackerService(
      queueDb: _queueDb,
      apiClient: apiClient,
      syncEngine: syncEngine,
      initialSettings: DeviceSettings(
        trackingEnabled: autoEnabled,
        updateIntervalSeconds: interval,
        highAccuracy: highAccuracy,
      ),
    );
  }

  Future<void> _reloadAndTick() async {
    await _initTrackerFromPrefs();
    await _runTickAndReport();
  }

  Future<void> _runTickAndReport() async {
    if (_tracker == null) {
      await _initTrackerFromPrefs();
    }
    final tracker = _tracker;
    if (tracker == null) return;

    final result = await tracker.captureAndSyncOnce();
    FlutterForegroundTask.sendDataToMain({
      'event': 'tick',
      'data': result.toMap(),
    });

    final statusParts = <String>[];
    if (!result.hasPermission) {
      statusParts.add('Location permission needed');
    } else if (!result.gpsEnabled) {
      statusParts.add('GPS off');
    } else if (!result.internetConnected) {
      statusParts.add('Offline (queued: ${result.pendingCount})');
    } else {
      statusParts.add('Tracking active');
      if (result.pendingCount > 0) {
        statusParts.add('Pending: ${result.pendingCount}');
      }
    }

    await FlutterForegroundTask.updateService(
      notificationTitle: 'MYTRACK Background Tracking',
      notificationText: statusParts.join(' • '),
    );
  }
}

class ForegroundTrackingController {
  static void init({int intervalSeconds = AppConfig.defaultUpdateIntervalSeconds}) {
    final safeIntervalMs = (intervalSeconds < 5 ? 5 : intervalSeconds) * 1000;
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'mytrack_location_channel',
        channelName: 'MYTRACK Location Tracking',
        channelDescription: 'Persistent notification while MYTRACK shares your location in the background.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: true,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(safeIntervalMs),
        autoRunOnBoot: false,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  static Future<bool> isRunning() => FlutterForegroundTask.isRunningService;

  static Future<ServiceRequestResult> ensureStarted({
    int intervalSeconds = AppConfig.defaultUpdateIntervalSeconds,
  }) async {
    init(intervalSeconds: intervalSeconds);

    if (await FlutterForegroundTask.isRunningService) {
      final safeIntervalMs = (intervalSeconds < 5 ? 5 : intervalSeconds) * 1000;
      return FlutterForegroundTask.updateService(
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.repeat(safeIntervalMs),
          autoRunOnBoot: false,
          autoRunOnMyPackageReplaced: true,
          allowWakeLock: true,
          allowWifiLock: true,
        ),
      );
    }

    return FlutterForegroundTask.startService(
      serviceId: 256,
      notificationTitle: 'MYTRACK Background Tracking',
      notificationText: 'Initializing GPS tracking...',
      notificationButtons: const [
        NotificationButton(id: 'stop_tracking', text: 'Stop'),
      ],
      callback: startMytrackForegroundCallback,
    );
  }

  static Future<ServiceRequestResult> stop() async {
    if (!(await FlutterForegroundTask.isRunningService)) {
      return const ServiceRequestSuccess();
    }
    return FlutterForegroundTask.stopService();
  }

  static void requestImmediateSync() {
    FlutterForegroundTask.sendDataToTask({'action': 'sync_now'});
  }

  static void notifySettingsChanged() {
    FlutterForegroundTask.sendDataToTask({'action': 'reload_settings'});
  }
}
