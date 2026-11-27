import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/tracking_models.dart';

class ApiException implements Exception {
  final int statusCode;
  final String message;

  ApiException(this.statusCode, this.message);

  @override
  String toString() => 'ApiException($statusCode): $message';
}

class MytrackApiClient {
  final String baseUrl;
  final String deviceToken;
  final http.Client _client;

  MytrackApiClient({
    required this.baseUrl,
    required this.deviceToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $deviceToken',
      };

  Future<void> uploadLocations(List<LocationPointPayload> points) async {
    final uri = Uri.parse('$baseUrl/api/device/locations');
    final res = await _client
        .post(
          uri,
          headers: _headers,
          body: jsonEncode({'points': points.map((p) => p.toApiJson()).toList()}),
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(res.statusCode, res.body);
    }
  }

  Future<void> reportStatus(DeviceStatusPayload status) async {
    final uri = Uri.parse('$baseUrl/api/device/status');
    final res = await _client
        .post(
          uri,
          headers: _headers,
          body: jsonEncode(status.toApiJson()),
        )
        .timeout(const Duration(seconds: 10));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(res.statusCode, res.body);
    }
  }

  Future<DeviceSettings> fetchSettings() async {
    final uri = Uri.parse('$baseUrl/api/device/settings');
    final res = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 10));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException(res.statusCode, res.body);
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return DeviceSettings.fromApiJson(json['settings'] as Map<String, dynamic>);
  }
}
