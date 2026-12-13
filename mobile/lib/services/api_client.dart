import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/tracking_models.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;
  final String? code;

  ApiException(this.statusCode, this.message, {this.code});

  @override
  String toString() => 'ApiException($statusCode${code != null ? ', $code' : ''}): $message';
}

class MytrackApiClient {
  final String baseUrl;
  final String deviceToken;
  final String userToken;
  final http.Client _client;

  MytrackApiClient({
    required this.baseUrl,
    this.deviceToken = '',
    this.userToken = '',
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> _headersFor(String token) => {
        'Content-Type': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  Map<String, String> get _deviceHeaders => _headersFor(deviceToken);
  Map<String, String> get _userHeaders => _headersFor(userToken);
  Map<String, String> get _actorHeaders => _headersFor(userToken.isNotEmpty ? userToken : deviceToken);

  ApiException _parseError(http.Response res) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        final msg = (decoded['error'] ?? decoded['message'] ?? res.body).toString();
        final code = decoded['code']?.toString();
        return ApiException(res.statusCode, msg, code: code);
      }
    } catch (_) {
      // Fallback to raw body
    }
    return ApiException(res.statusCode, res.body);
  }

  // ==================== Device Telemetry APIs ====================

  Future<void> uploadLocations(List<LocationPointPayload> points) async {
    final uri = Uri.parse('$baseUrl/api/device/locations');
    final res = await _client
        .post(
          uri,
          headers: _deviceHeaders,
          body: jsonEncode({'points': points.map((p) => p.toApiJson()).toList()}),
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }
  }

  Future<void> reportStatus(DeviceStatusPayload status) async {
    final uri = Uri.parse('$baseUrl/api/device/status');
    final res = await _client
        .post(
          uri,
          headers: _deviceHeaders,
          body: jsonEncode(status.toApiJson()),
        )
        .timeout(const Duration(seconds: 10));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }
  }

  Future<DeviceSettings> fetchSettings() async {
    final uri = Uri.parse('$baseUrl/api/device/settings');
    final res = await _client.get(uri, headers: _deviceHeaders).timeout(const Duration(seconds: 10));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return DeviceSettings.fromApiJson(json['settings'] as Map<String, dynamic>);
  }

  // ==================== User Auth & Dashboard APIs ====================

  Future<AuthResult> register({
    required String name,
    required String email,
    required String password,
  }) async {
    final uri = Uri.parse('$baseUrl/api/auth/register');
    final res = await _client
        .post(
          uri,
          headers: _headersFor(''),
          body: jsonEncode({'name': name, 'email': email, 'password': password}),
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }

    return AuthResult.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<AuthResult> login({
    required String email,
    required String password,
  }) async {
    final uri = Uri.parse('$baseUrl/api/auth/login');
    final res = await _client
        .post(
          uri,
          headers: _headersFor(''),
          body: jsonEncode({'email': email, 'password': password}),
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }

    return AuthResult.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<void> logout() async {
    if (userToken.isEmpty) return;
    final uri = Uri.parse('$baseUrl/api/auth/logout');
    final res = await _client
        .post(uri, headers: _userHeaders)
        .timeout(const Duration(seconds: 10));

    if (res.statusCode < 200 || res.statusCode >= 300 && res.statusCode != 401) {
      throw _parseError(res);
    }
  }

  Future<UserProfile> getMe() async {
    final uri = Uri.parse('$baseUrl/api/auth/me');
    final res = await _client.get(uri, headers: _userHeaders).timeout(const Duration(seconds: 10));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return UserProfile.fromJson(json['user'] as Map<String, dynamic>);
  }

  Future<DeviceRegistrationResult> registerDevice({
    required String deviceUuid,
    required String deviceName,
    String? manufacturer,
    String? model,
  }) async {
    final uri = Uri.parse('$baseUrl/api/devices');
    final res = await _client
        .post(
          uri,
          headers: _userHeaders,
          body: jsonEncode({
            'device_uuid': deviceUuid,
            'device_name': deviceName,
            if (manufacturer != null) 'manufacturer': manufacturer,
            'platform': 'android',
            if (model != null) 'model': model,
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }

    return DeviceRegistrationResult.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<DeviceRegistrationResult> enrollDevice({
    required String deviceUuid,
    required String deviceName,
    String? manufacturer,
    String? model,
  }) async {
    final uri = Uri.parse('$baseUrl/api/device/enroll');
    final res = await _client
        .post(
          uri,
          headers: _headersFor(''),
          body: jsonEncode({
            'device_uuid': deviceUuid,
            'device_name': deviceName,
            if (manufacturer != null) 'manufacturer': manufacturer,
            'platform': 'android',
            if (model != null) 'model': model,
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }

    return DeviceRegistrationResult.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<List<TrackedDeviceOverview>> getDashboardOverview() async {
    final uri = Uri.parse('$baseUrl/api/dashboard/overview');
    final res = await _client.get(uri, headers: _actorHeaders).timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (json['devices'] as List<dynamic>? ?? []);
    return list.map((e) => TrackedDeviceOverview.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<TrackedDeviceOverview> getDeviceOverview(String deviceId) async {
    final uri = Uri.parse('$baseUrl/api/devices/$deviceId/overview');
    final res = await _client.get(uri, headers: _actorHeaders).timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return TrackedDeviceOverview.fromJson(json['device'] as Map<String, dynamic>);
  }

  Future<List<LocationHistoryPoint>> getDeviceHistory(
    String deviceId, {
    String? date,
    int limit = 100,
    int offset = 0,
  }) async {
    final queryParams = <String, String>{
      'limit': limit.toString(),
      'offset': offset.toString(),
      'order': 'desc',
      if (date != null && date.isNotEmpty) 'date': date,
    };
    final uri = Uri.parse('$baseUrl/api/devices/$deviceId/history').replace(queryParameters: queryParams);
    final res = await _client.get(uri, headers: _actorHeaders).timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (json['points'] as List<dynamic>? ?? []);
    return list.map((e) => LocationHistoryPoint.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<DeviceSettings> updateDeviceSettings(
    String deviceId, {
    bool? trackingEnabled,
    int? updateIntervalSeconds,
    bool? highAccuracy,
  }) async {
    final uri = Uri.parse('$baseUrl/api/devices/$deviceId/settings');
    final res = await _client
        .put(
          uri,
          headers: _actorHeaders,
          body: jsonEncode({
            if (trackingEnabled != null) 'tracking_enabled': trackingEnabled,
            if (updateIntervalSeconds != null) 'update_interval': updateIntervalSeconds,
            if (highAccuracy != null) 'high_accuracy': highAccuracy,
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _parseError(res);
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return DeviceSettings.fromApiJson(json['settings'] as Map<String, dynamic>);
  }
}
