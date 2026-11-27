import 'dart:async';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../models/tracking_models.dart';
import '../storage/offline_queue_db.dart';
import 'api_client.dart';
import 'sync_engine.dart';

class LocationTrackerService {
  final OfflineQueueDb queueDb;
  final MytrackApiClient apiClient;
  final SyncEngine syncEngine;
  final Uuid _uuid = const Uuid();
  final Battery _battery = Battery();
  final Connectivity _connectivity = Connectivity();

  Timer? _timer;
  DeviceSettings _settings = const DeviceSettings();
  bool _running = false;

  LocationTrackerService({
    required this.queueDb,
    required this.apiClient,
    required this.syncEngine,
  });

  bool get isRunning => _running;
  DeviceSettings get settings => _settings;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    await _refreshSettingsSafe();
    await captureAndSyncOnce();
    _scheduleNextTick();
  }

  void stop() {
    _running = false;
    _timer?.cancel();
    _timer = null;
  }

  void _scheduleNextTick() {
    _timer?.cancel();
    if (!_running) return;
    _timer = Timer(Duration(seconds: _settings.updateIntervalSeconds), () async {
      await captureAndSyncOnce();
      _scheduleNextTick();
    });
  }

  Future<void> _refreshSettingsSafe() async {
    try {
      _settings = await apiClient.fetchSettings();
    } catch (_) {
      // Keep last known settings when offline
    }
  }

  Future<void> captureAndSyncOnce() async {
    await _refreshSettingsSafe();
    if (!_settings.trackingEnabled) return;

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    final permission = await Geolocator.checkPermission();
    final hasPermission =
        permission == LocationPermission.always || permission == LocationPermission.whileInUse;

    if (serviceEnabled && hasPermission) {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: _settings.highAccuracy ? LocationAccuracy.high : LocationAccuracy.balanced,
        ),
      );

      final point = LocationPointPayload(
        idempotencyKey: _uuid.v4(),
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        altitude: position.altitude,
        speed: position.speed >= 0 ? position.speed : null,
        heading: position.heading >= 0 ? position.heading : null,
        recordedAt: DateTime.now().toUtc().toIso8601String(),
      );

      await queueDb.enqueue(point);
    }

    await syncEngine.flushQueue();
    await _reportStatusSafe(gpsEnabled: serviceEnabled);
  }

  Future<void> _reportStatusSafe({required bool gpsEnabled}) async {
    try {
      final batteryLevel = await _battery.batteryLevel;
      final batteryState = await _battery.batteryState;
      final connectivity = await _connectivity.checkConnectivity();
      final isOnline = !connectivity.contains(ConnectivityResult.none);

      await apiClient.reportStatus(
        DeviceStatusPayload(
          batteryLevel: batteryLevel,
          isCharging: batteryState == BatteryState.charging || batteryState == BatteryState.full,
          internetConnected: isOnline,
          gpsEnabled: gpsEnabled,
          recordedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    } catch (_) {
      // Status report failure should not crash background tracking
    }
  }
}
