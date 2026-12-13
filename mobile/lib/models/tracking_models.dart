class LocationPointPayload {
  final int? localId;
  final String idempotencyKey;
  final double latitude;
  final double longitude;
  final double? accuracy;
  final double? altitude;
  final double? speed;
  final double? heading;
  final String recordedAt;
  final int retryCount;
  final int nextRetryAtMs;

  const LocationPointPayload({
    this.localId,
    required this.idempotencyKey,
    required this.latitude,
    required this.longitude,
    this.accuracy,
    this.altitude,
    this.speed,
    this.heading,
    required this.recordedAt,
    this.retryCount = 0,
    this.nextRetryAtMs = 0,
  });

  Map<String, dynamic> toApiJson() => {
        'idempotency_key': idempotencyKey,
        'latitude': latitude,
        'longitude': longitude,
        if (accuracy != null) 'accuracy': accuracy,
        if (altitude != null) 'altitude': altitude,
        if (speed != null) 'speed': speed,
        if (heading != null) 'heading': heading,
        'recorded_at': recordedAt,
      };

  Map<String, dynamic> toDbMap() => {
        if (localId != null) 'id': localId,
        'idempotency_key': idempotencyKey,
        'latitude': latitude,
        'longitude': longitude,
        'accuracy': accuracy,
        'altitude': altitude,
        'speed': speed,
        'heading': heading,
        'recorded_at': recordedAt,
        'retry_count': retryCount,
        'next_retry_at_ms': nextRetryAtMs,
      };

  factory LocationPointPayload.fromDbMap(Map<String, dynamic> map) {
    return LocationPointPayload(
      localId: map['id'] as int?,
      idempotencyKey: map['idempotency_key'] as String,
      latitude: (map['latitude'] as num).toDouble(),
      longitude: (map['longitude'] as num).toDouble(),
      accuracy: (map['accuracy'] as num?)?.toDouble(),
      altitude: (map['altitude'] as num?)?.toDouble(),
      speed: (map['speed'] as num?)?.toDouble(),
      heading: (map['heading'] as num?)?.toDouble(),
      recordedAt: map['recorded_at'] as String,
      retryCount: (map['retry_count'] as int?) ?? 0,
      nextRetryAtMs: (map['next_retry_at_ms'] as int?) ?? 0,
    );
  }
}

class DeviceStatusPayload {
  final int? batteryLevel;
  final bool? isCharging;
  final bool? internetConnected;
  final bool? gpsEnabled;
  final String recordedAt;

  const DeviceStatusPayload({
    this.batteryLevel,
    this.isCharging,
    this.internetConnected,
    this.gpsEnabled,
    required this.recordedAt,
  });

  Map<String, dynamic> toApiJson() => {
        'battery_level': batteryLevel,
        'is_charging': isCharging,
        'internet_connected': internetConnected,
        'gps_enabled': gpsEnabled,
        'recorded_at': recordedAt,
      };
}

class DeviceSettings {
  final bool trackingEnabled;
  final int updateIntervalSeconds;
  final bool highAccuracy;
  final int historyRetentionDays;

  const DeviceSettings({
    this.trackingEnabled = true,
    this.updateIntervalSeconds = 30,
    this.highAccuracy = true,
    this.historyRetentionDays = 30,
  });

  DeviceSettings copyWith({
    bool? trackingEnabled,
    int? updateIntervalSeconds,
    bool? highAccuracy,
    int? historyRetentionDays,
  }) {
    return DeviceSettings(
      trackingEnabled: trackingEnabled ?? this.trackingEnabled,
      updateIntervalSeconds: updateIntervalSeconds ?? this.updateIntervalSeconds,
      highAccuracy: highAccuracy ?? this.highAccuracy,
      historyRetentionDays: historyRetentionDays ?? this.historyRetentionDays,
    );
  }

  factory DeviceSettings.fromApiJson(Map<String, dynamic> json) {
    return DeviceSettings(
      trackingEnabled: json['tracking_enabled'] == true,
      updateIntervalSeconds: (json['update_interval'] as num?)?.toInt() ?? 30,
      highAccuracy: json['high_accuracy'] != false,
      historyRetentionDays: (json['history_retention_days'] as num?)?.toInt() ?? 30,
    );
  }
}

class UserProfile {
  final String id;
  final String name;
  final String email;

  const UserProfile({
    required this.id,
    required this.name,
    required this.email,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'] as String,
      name: json['name'] as String,
      email: json['email'] as String,
    );
  }
}

class AuthResult {
  final UserProfile user;
  final String token;
  final String expiresAt;

  const AuthResult({
    required this.user,
    required this.token,
    required this.expiresAt,
  });

  factory AuthResult.fromJson(Map<String, dynamic> json) {
    return AuthResult(
      user: UserProfile.fromJson(json['user'] as Map<String, dynamic>),
      token: json['token'] as String,
      expiresAt: json['expires_at'] as String,
    );
  }
}

class DeviceRegistrationResult {
  final String deviceId;
  final String deviceUuid;
  final String deviceName;
  final String deviceToken;

  const DeviceRegistrationResult({
    required this.deviceId,
    required this.deviceUuid,
    required this.deviceName,
    required this.deviceToken,
  });

  factory DeviceRegistrationResult.fromJson(Map<String, dynamic> json) {
    final device = json['device'] as Map<String, dynamic>;
    return DeviceRegistrationResult(
      deviceId: device['id'] as String,
      deviceUuid: device['device_uuid'] as String,
      deviceName: device['device_name'] as String,
      deviceToken: json['device_token'] as String,
    );
  }
}

class DeviceLocationInfo {
  final double latitude;
  final double longitude;
  final double? accuracy;
  final double? altitude;
  final double? speed;
  final double? heading;
  final String recordedAt;
  final String receivedAt;
  final bool isStale;

  const DeviceLocationInfo({
    required this.latitude,
    required this.longitude,
    this.accuracy,
    this.altitude,
    this.speed,
    this.heading,
    required this.recordedAt,
    required this.receivedAt,
    this.isStale = false,
  });

  factory DeviceLocationInfo.fromJson(Map<String, dynamic> json) {
    return DeviceLocationInfo(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      accuracy: (json['accuracy'] as num?)?.toDouble(),
      altitude: (json['altitude'] as num?)?.toDouble(),
      speed: (json['speed'] as num?)?.toDouble(),
      heading: (json['heading'] as num?)?.toDouble(),
      recordedAt: json['recorded_at'] as String,
      receivedAt: json['received_at'] as String,
      isStale: json['is_stale'] == true,
    );
  }
}

class DeviceStatusInfo {
  final int? batteryLevel;
  final bool? isCharging;
  final bool? internetConnected;
  final bool? gpsEnabled;
  final String recordedAt;
  final String receivedAt;
  final bool isStale;

  const DeviceStatusInfo({
    this.batteryLevel,
    this.isCharging,
    this.internetConnected,
    this.gpsEnabled,
    required this.recordedAt,
    required this.receivedAt,
    this.isStale = false,
  });

  factory DeviceStatusInfo.fromJson(Map<String, dynamic> json) {
    return DeviceStatusInfo(
      batteryLevel: (json['battery_level'] as num?)?.toInt(),
      isCharging: json['is_charging'] as bool?,
      internetConnected: json['internet_connected'] as bool?,
      gpsEnabled: json['gps_enabled'] as bool?,
      recordedAt: json['recorded_at'] as String,
      receivedAt: json['received_at'] as String,
      isStale: json['is_stale'] == true,
    );
  }
}

class TrackedDeviceOverview {
  final String id;
  final String deviceUuid;
  final String deviceName;
  final String? manufacturer;
  final String platform;
  final String? model;
  final String status;
  final bool isOnline;
  final String registeredAt;
  final String? lastSeenAt;
  final DeviceLocationInfo? latestLocation;
  final DeviceStatusInfo? latestStatus;
  final DeviceSettings settings;

  const TrackedDeviceOverview({
    required this.id,
    required this.deviceUuid,
    required this.deviceName,
    this.manufacturer,
    required this.platform,
    this.model,
    required this.status,
    required this.isOnline,
    required this.registeredAt,
    this.lastSeenAt,
    this.latestLocation,
    this.latestStatus,
    this.settings = const DeviceSettings(),
  });

  factory TrackedDeviceOverview.fromJson(Map<String, dynamic> json) {
    return TrackedDeviceOverview(
      id: json['id'] as String,
      deviceUuid: json['device_uuid'] as String,
      deviceName: json['device_name'] as String,
      manufacturer: json['manufacturer'] as String?,
      platform: (json['platform'] as String?) ?? 'android',
      model: json['model'] as String?,
      status: (json['status'] as String?) ?? 'active',
      isOnline: json['is_online'] == true,
      registeredAt: json['registered_at'] as String,
      lastSeenAt: json['last_seen_at'] as String?,
      latestLocation: json['latest_location'] != null
          ? DeviceLocationInfo.fromJson(json['latest_location'] as Map<String, dynamic>)
          : null,
      latestStatus: json['latest_status'] != null
          ? DeviceStatusInfo.fromJson(json['latest_status'] as Map<String, dynamic>)
          : null,
      settings: json['settings'] != null
          ? DeviceSettings.fromApiJson(json['settings'] as Map<String, dynamic>)
          : const DeviceSettings(),
    );
  }
}

class LocationHistoryPoint {
  final String id;
  final double latitude;
  final double longitude;
  final double? accuracy;
  final double? speed;
  final String recordedAt;

  const LocationHistoryPoint({
    required this.id,
    required this.latitude,
    required this.longitude,
    this.accuracy,
    this.speed,
    required this.recordedAt,
  });

  factory LocationHistoryPoint.fromJson(Map<String, dynamic> json) {
    return LocationHistoryPoint(
      id: json['id'] as String,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      accuracy: (json['accuracy'] as num?)?.toDouble(),
      speed: (json['speed'] as num?)?.toDouble(),
      recordedAt: json['recorded_at'] as String,
    );
  }
}
