import 'dart:async';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';
import '../models/tracking_models.dart';
import '../storage/offline_queue_db.dart';
import 'api_client.dart';
import 'sync_engine.dart';

class TrackingTickResult {
  final double? latitude;
  final double? longitude;
  final double? accuracy;
  final double? speed;
  final double? heading;
  final bool gpsEnabled;
  final bool hasPermission;
  final bool internetConnected;
  final int pendingCount;
  final int syncedCount;
  final String recordedAt;
  final String? errorMessage;

  const TrackingTickResult({
    this.latitude,
    this.longitude,
    this.accuracy,
    this.speed,
    this.heading,
    required this.gpsEnabled,
    required this.hasPermission,
    required this.internetConnected,
    required this.pendingCount,
    required this.syncedCount,
    required this.recordedAt,
    this.errorMessage,
  });

  Map<String, dynamic> toMap() => {
        'latitude': latitude,
        'longitude': longitude,
        'accuracy': accuracy,
        'speed': speed,
        'heading': heading,
        'gpsEnabled': gpsEnabled,
        'hasPermission': hasPermission,
        'internetConnected': internetConnected,
        'pendingCount': pendingCount,
        'syncedCount': syncedCount,
        'recordedAt': recordedAt,
        'errorMessage': errorMessage,
      };

  factory TrackingTickResult.fromMap(Map<dynamic, dynamic> map) {
    return TrackingTickResult(
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      accuracy: (map['accuracy'] as num?)?.toDouble(),
      speed: (map['speed'] as num?)?.toDouble(),
      heading: (map['heading'] as num?)?.toDouble(),
      gpsEnabled: map['gpsEnabled'] == true,
      hasPermission: map['hasPermission'] == true,
      internetConnected: map['internetConnected'] == true,
      pendingCount: (map['pendingCount'] as num?)?.toInt() ?? 0,
      syncedCount: (map['syncedCount'] as num?)?.toInt() ?? 0,
      recordedAt: (map['recordedAt'] as String?) ?? DateTime.now().toUtc().toIso8601String(),
      errorMessage: map['errorMessage'] as String?,
    );
  }
}

class LocationTrackerService {
  final OfflineQueueDb queueDb;
  final MytrackApiClient apiClient;
  final SyncEngine syncEngine;
  final Uuid _uuid = const Uuid();
  final Battery _battery = Battery();
  final Connectivity _connectivity = Connectivity();

  Timer? _timer;
  DeviceSettings _settings;
  bool _running = false;
  bool _tickInFlight = false;

  LocationTrackerService({
    required this.queueDb,
    required this.apiClient,
    required this.syncEngine,
    DeviceSettings initialSettings = const DeviceSettings(),
  }) : _settings = initialSettings;

  bool get isRunning => _running;
  DeviceSettings get settings => _settings;

  void updateLocalSettings(DeviceSettings next) {
    _settings = next;
  }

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

  Future<TrackingTickResult> captureAndSyncOnce() async {
    if (_tickInFlight) {
      final pending = await queueDb.pendingCount();
      final gps = await Geolocator.isLocationServiceEnabled();
      final perm = await Geolocator.checkPermission();
      final hasPerm = perm == LocationPermission.always || perm == LocationPermission.whileInUse;
      final online = await _checkInternetConnected();
      return TrackingTickResult(
        gpsEnabled: gps,
        hasPermission: hasPerm,
        internetConnected: online,
        pendingCount: pending,
        syncedCount: 0,
        recordedAt: DateTime.now().toUtc().toIso8601String(),
      );
    }

    _tickInFlight = true;
    try {
      await _refreshSettingsSafe();
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      final permission = await Geolocator.checkPermission();
      final hasPermission =
          permission == LocationPermission.always || permission == LocationPermission.whileInUse;
      final isOnline = await _checkInternetConnected();

      if (!_settings.trackingEnabled) {
        final pending = await queueDb.pendingCount();
        return TrackingTickResult(
          gpsEnabled: serviceEnabled,
          hasPermission: hasPermission,
          internetConnected: isOnline,
          pendingCount: pending,
          syncedCount: 0,
          recordedAt: nowIso,
          errorMessage: 'Tracking disabled in device settings',
        );
      }

      Position? position;
      String? errorMessage;

      if (serviceEnabled && hasPermission) {
        try {
          position = await Geolocator.getCurrentPosition(
            locationSettings: LocationSettings(
              accuracy: _settings.highAccuracy ? LocationAccuracy.high : LocationAccuracy.medium,
              timeLimit: const Duration(seconds: 15),
            ),
          );
        } catch (e) {
          errorMessage = 'Failed to acquire GPS fix';
          position = await Geolocator.getLastKnownPosition();
        }

        if (position != null) {
          final point = LocationPointPayload(
            idempotencyKey: _uuid.v4(),
            latitude: position.latitude,
            longitude: position.longitude,
            accuracy: position.accuracy,
            altitude: position.altitude,
            speed: position.speed >= 0 ? position.speed : null,
            heading: position.heading >= 0 ? position.heading : null,
            recordedAt: nowIso,
          );
          await queueDb.enqueue(point);
        }
      } else if (!hasPermission) {
        errorMessage = 'Location permission required';
      } else if (!serviceEnabled) {
        errorMessage = 'GPS is turned off';
      }

      int syncedCount = 0;
      if (isOnline) {
        syncedCount = await syncEngine.flushQueue();
        await _reportStatusSafe(gpsEnabled: serviceEnabled, isOnline: isOnline);
      }

      final pendingCount = await queueDb.pendingCount();
      return TrackingTickResult(
        latitude: position?.latitude,
        longitude: position?.longitude,
        accuracy: position?.accuracy,
        speed: position != null && position.speed >= 0 ? position.speed : null,
        heading: position != null && position.heading >= 0 ? position.heading : null,
        gpsEnabled: serviceEnabled,
        hasPermission: hasPermission,
        internetConnected: isOnline,
        pendingCount: pendingCount,
        syncedCount: syncedCount,
        recordedAt: nowIso,
        errorMessage: errorMessage,
      );
    } finally {
      _tickInFlight = false;
    }
  }

  Future<bool> _checkInternetConnected() async {
    try {
      final connectivity = await _connectivity.checkConnectivity();
      return !connectivity.contains(ConnectivityResult.none);
    } catch (_) {
      return false;
    }
  }

  Future<void> _reportStatusSafe({required bool gpsEnabled, required bool isOnline}) async {
    try {
      final batteryLevel = await _battery.batteryLevel;
      final batteryState = await _battery.batteryState;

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
