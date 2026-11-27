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

  factory DeviceSettings.fromApiJson(Map<String, dynamic> json) {
    return DeviceSettings(
      trackingEnabled: json['tracking_enabled'] == true,
      updateIntervalSeconds: (json['update_interval'] as int?) ?? 30,
      highAccuracy: json['high_accuracy'] != false,
      historyRetentionDays: (json['history_retention_days'] as int?) ?? 30,
    );
  }
}
