import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../config/app_config.dart';

class RouteResult {
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final bool isFallback;

  const RouteResult({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.isFallback,
  });
}

class RoutingService {
  final http.Client _client;
  static const Distance _distanceCalc = Distance();

  RoutingService({http.Client? client}) : _client = client ?? http.Client();

  static double haversineMeters(LatLng a, LatLng b) {
    return _distanceCalc.as(LengthUnit.Meter, a, b);
  }

  static String formatDistance(double meters) {
    if (meters < 1000) {
      return '${meters.round()} m';
    }
    final km = meters / 1000;
    return km >= 10 ? '${km.toStringAsFixed(0)} km' : '${km.toStringAsFixed(1)} km';
  }

  static String formatDuration(double seconds) {
    final totalMin = (seconds / 60).round();
    if (totalMin < 1) return '< 1 min';
    if (totalMin < 60) return '$totalMin min';
    final hours = totalMin ~/ 60;
    final mins = totalMin % 60;
    return mins == 0 ? '$hours hr' : '$hours hr $mins min';
  }

  Future<RouteResult> fetchRoute({
    required LatLng origin,
    required LatLng destination,
  }) async {
    final url = Uri.parse(
      '${AppConfig.osrmBaseUrl}/route/v1/driving/'
      '${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}'
      '?overview=full&geometries=geojson',
    );

    try {
      final res = await _client.get(url).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final routes = decoded['routes'] as List<dynamic>?;
        if (routes != null && routes.isNotEmpty) {
          final primary = routes.first as Map<String, dynamic>;
          final geometry = primary['geometry'] as Map<String, dynamic>?;
          final coords = geometry?['coordinates'] as List<dynamic>?;
          if (coords != null && coords.isNotEmpty) {
            final points = coords
                .map((c) {
                  final pair = c as List<dynamic>;
                  return LatLng(
                    (pair[1] as num).toDouble(),
                    (pair[0] as num).toDouble(),
                  );
                })
                .toList();

            final dist = (primary['distance'] as num?)?.toDouble() ??
                haversineMeters(origin, destination);
            final dur = (primary['duration'] as num?)?.toDouble() ?? (dist / 9.72);

            return RouteResult(
              points: points,
              distanceMeters: dist,
              durationSeconds: dur,
              isFallback: false,
            );
          }
        }
      }
    } catch (_) {
      // Fall through to direct-line fallback
    }

    return _buildFallbackRoute(origin, destination);
  }

  RouteResult _buildFallbackRoute(LatLng origin, LatLng destination) {
    final dist = haversineMeters(origin, destination);
    // Estimate ~35 km/h (9.72 m/s) when OSRM is unavailable
    final estimatedSeconds = dist <= 10 ? 0.0 : dist / 9.72;
    return RouteResult(
      points: [origin, destination],
      distanceMeters: dist,
      durationSeconds: estimatedSeconds,
      isFallback: true,
    );
  }
}
