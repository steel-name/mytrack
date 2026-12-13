import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../config/app_config.dart';
import '../models/tracking_models.dart';
import 'api_client.dart';

class SessionData {
  final String userToken;
  final String deviceId;
  final String deviceUuid;
  final String deviceToken;
  final String deviceName;
  final bool autoTrackingEnabled;
  final int updateIntervalSeconds;
  final bool highAccuracy;
  final bool notificationsEnabled;

  const SessionData({
    this.userToken = '',
    required this.deviceId,
    required this.deviceUuid,
    required this.deviceToken,
    required this.deviceName,
    this.autoTrackingEnabled = true,
    this.updateIntervalSeconds = AppConfig.defaultUpdateIntervalSeconds,
    this.highAccuracy = true,
    this.notificationsEnabled = true,
  });

  bool get isConfigured => deviceToken.isNotEmpty && deviceId.isNotEmpty;

  String get actorToken => userToken.isNotEmpty ? userToken : deviceToken;

  SessionData copyWith({
    String? userToken,
    String? deviceId,
    String? deviceUuid,
    String? deviceToken,
    String? deviceName,
    bool? autoTrackingEnabled,
    int? updateIntervalSeconds,
    bool? highAccuracy,
    bool? notificationsEnabled,
  }) {
    return SessionData(
      userToken: userToken ?? this.userToken,
      deviceId: deviceId ?? this.deviceId,
      deviceUuid: deviceUuid ?? this.deviceUuid,
      deviceToken: deviceToken ?? this.deviceToken,
      deviceName: deviceName ?? this.deviceName,
      autoTrackingEnabled: autoTrackingEnabled ?? this.autoTrackingEnabled,
      updateIntervalSeconds: updateIntervalSeconds ?? this.updateIntervalSeconds,
      highAccuracy: highAccuracy ?? this.highAccuracy,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
    );
  }
}

class SessionManager {
  static const _kDeviceId = 'mytrack_device_id';
  static const _kDeviceUuid = 'mytrack_device_uuid';
  static const _kDeviceToken = 'mytrack_device_token';
  static const _kDeviceName = 'mytrack_device_name';
  static const _kAutoTracking = 'mytrack_auto_tracking';
  static const _kUpdateInterval = 'mytrack_update_interval';
  static const _kHighAccuracy = 'mytrack_high_accuracy';
  static const _kNotificationsEnabled = 'mytrack_notifications_enabled';

  static const _uuid = Uuid();

  Future<SessionData?> loadSession() async {
    final prefs = await SharedPreferences.getInstance();
    final deviceToken = prefs.getString(_kDeviceToken) ?? '';
    final deviceId = prefs.getString(_kDeviceId) ?? '';
    if (deviceToken.isEmpty || deviceId.isEmpty) {
      return null;
    }

    return SessionData(
      deviceId: deviceId,
      deviceUuid: prefs.getString(_kDeviceUuid) ?? '',
      deviceToken: deviceToken,
      deviceName: prefs.getString(_kDeviceName) ?? 'Android Device',
      autoTrackingEnabled: prefs.getBool(_kAutoTracking) ?? true,
      updateIntervalSeconds: prefs.getInt(_kUpdateInterval) ?? AppConfig.defaultUpdateIntervalSeconds,
      highAccuracy: prefs.getBool(_kHighAccuracy) ?? true,
      notificationsEnabled: prefs.getBool(_kNotificationsEnabled) ?? true,
    );
  }

  Future<String> getDefaultDeviceName() async {
    final info = await readAndroidDeviceInfo();
    return info.name;
  }

  Future<SessionData> enrollDeviceOnFirstSetup({
    required String deviceName,
    int updateIntervalSeconds = AppConfig.defaultUpdateIntervalSeconds,
    bool highAccuracy = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final info = await readAndroidDeviceInfo();
    final cleanName = deviceName.trim().isNotEmpty ? deviceName.trim() : info.name;
    var deviceUuid = prefs.getString(_kDeviceUuid) ?? _uuid.v4();

    final client = MytrackApiClient(baseUrl: AppConfig.apiBaseUrl);
    DeviceRegistrationResult reg;
    try {
      reg = await client.enrollDevice(
        deviceUuid: deviceUuid,
        deviceName: cleanName,
        manufacturer: info.manufacturer,
        model: info.model,
      );
    } on ApiException catch (e) {
      if (e.code == 'DEVICE_EXISTS') {
        deviceUuid = _uuid.v4();
        reg = await client.enrollDevice(
          deviceUuid: deviceUuid,
          deviceName: cleanName,
          manufacturer: info.manufacturer,
          model: info.model,
        );
      } else {
        rethrow;
      }
    }

    await prefs.setString(_kDeviceId, reg.deviceId);
    await prefs.setString(_kDeviceUuid, reg.deviceUuid);
    await prefs.setString(_kDeviceToken, reg.deviceToken);
    await prefs.setString(_kDeviceName, reg.deviceName);
    await prefs.setBool(_kAutoTracking, true);
    await prefs.setInt(_kUpdateInterval, updateIntervalSeconds);
    await prefs.setBool(_kHighAccuracy, highAccuracy);
    await prefs.setBool(_kNotificationsEnabled, true);

    return SessionData(
      deviceId: reg.deviceId,
      deviceUuid: reg.deviceUuid,
      deviceToken: reg.deviceToken,
      deviceName: reg.deviceName,
      autoTrackingEnabled: true,
      updateIntervalSeconds: updateIntervalSeconds,
      highAccuracy: highAccuracy,
      notificationsEnabled: true,
    );
  }

  Future<void> saveTrackingPreferences({
    bool? autoTrackingEnabled,
    int? updateIntervalSeconds,
    bool? highAccuracy,
    bool? notificationsEnabled,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (autoTrackingEnabled != null) {
      await prefs.setBool(_kAutoTracking, autoTrackingEnabled);
    }
    if (updateIntervalSeconds != null) {
      await prefs.setInt(_kUpdateInterval, updateIntervalSeconds);
    }
    if (highAccuracy != null) {
      await prefs.setBool(_kHighAccuracy, highAccuracy);
    }
    if (notificationsEnabled != null) {
      await prefs.setBool(_kNotificationsEnabled, notificationsEnabled);
    }
  }

  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kDeviceId);
    await prefs.remove(_kDeviceToken);
    await prefs.remove(_kDeviceName);
  }

  Future<({String name, String? manufacturer, String? model})> readAndroidDeviceInfo() async {
    try {
      if (Platform.isAndroid) {
        final android = await DeviceInfoPlugin().androidInfo;
        final brand = android.manufacturer.trim();
        final model = android.model.trim();
        final label = [brand, model].where((s) => s.isNotEmpty).join(' ');
        return (
          name: label.isNotEmpty ? label : 'Android Device',
          manufacturer: brand.isNotEmpty ? brand : null,
          model: model.isNotEmpty ? model : null,
        );
      }
    } catch (_) {
      // Fallback if device info plugin fails
    }
    return (name: 'MYTRACK Android', manufacturer: null, model: null);
  }
}
