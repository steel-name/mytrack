import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../config/app_config.dart';
import '../../models/tracking_models.dart';
import '../../services/api_client.dart';
import '../../services/routing_service.dart';
import '../../services/session_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/status_badges.dart';

class NavigationScreen extends StatefulWidget {
  final SessionData session;
  final TrackedDeviceOverview targetDevice;
  final LatLng? initialUserPosition;

  const NavigationScreen({
    super.key,
    required this.session,
    required this.targetDevice,
    this.initialUserPosition,
  });

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  final MapController _mapController = MapController();
  final RoutingService _routingService = RoutingService();

  late TrackedDeviceOverview _targetDevice;
  LatLng? _userPos;
  LatLng? _lastRoutedOrigin;
  LatLng? _lastRoutedDest;
  RouteResult? _route;
  bool _loadingRoute = true;
  bool _followingUser = false;

  StreamSubscription<Position>? _positionSub;
  Timer? _targetPollTimer;

  @override
  void initState() {
    super.initState();
    _targetDevice = widget.targetDevice;
    _userPos = widget.initialUserPosition;
    _initNavigation();
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _targetPollTimer?.cancel();
    super.dispose();
  }

  LatLng? get _targetLatLng {
    final loc = _targetDevice.latestLocation;
    if (loc == null) return null;
    return LatLng(loc.latitude, loc.longitude);
  }

  Future<void> _initNavigation() async {
    if (_userPos == null) {
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 10),
          ),
        );
        if (mounted) {
          setState(() => _userPos = LatLng(pos.latitude, pos.longitude));
        }
      } catch (_) {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null && mounted) {
          setState(() => _userPos = LatLng(last.latitude, last.longitude));
        }
      }
    }

    await _recalculateRoute(force: true);
    _fitBothMarkers();

    _positionSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      ),
    ).listen((pos) {
      if (!mounted) return;
      final next = LatLng(pos.latitude, pos.longitude);
      setState(() => _userPos = next);
      if (_followingUser) {
        _mapController.move(next, _mapController.camera.zoom);
      }
      _checkAndRecalculate();
    });

    _targetPollTimer = Timer.periodic(const Duration(seconds: 10), (_) => _pollTargetDevice());
  }

  Future<void> _pollTargetDevice() async {
    try {
      final api = MytrackApiClient(
        baseUrl: AppConfig.apiBaseUrl,
        deviceToken: widget.session.deviceToken,
        userToken: widget.session.userToken,
      );
      final updated = await api.getDeviceOverview(_targetDevice.id);
      if (!mounted) return;
      setState(() => _targetDevice = updated);
      _checkAndRecalculate();
    } catch (_) {
      // Keep last known target position on transient network error
    }
  }

  void _checkAndRecalculate() {
    final origin = _userPos;
    final dest = _targetLatLng;
    if (origin == null || dest == null) return;

    final originMoved = _lastRoutedOrigin == null ||
        RoutingService.haversineMeters(_lastRoutedOrigin!, origin) > 30;
    final destMoved = _lastRoutedDest == null ||
        RoutingService.haversineMeters(_lastRoutedDest!, dest) > 30;

    if (originMoved || destMoved) {
      _recalculateRoute();
    }
  }

  Future<void> _recalculateRoute({bool force = false}) async {
    final origin = _userPos;
    final dest = _targetLatLng;
    if (origin == null || dest == null) {
      if (mounted) setState(() => _loadingRoute = false);
      return;
    }

    if (force && mounted) {
      setState(() => _loadingRoute = true);
    }

    final result = await _routingService.fetchRoute(origin: origin, destination: dest);
    if (!mounted) return;
    setState(() {
      _route = result;
      _lastRoutedOrigin = origin;
      _lastRoutedDest = dest;
      _loadingRoute = false;
    });
  }

  void _centerOnUser() {
    final pos = _userPos;
    if (pos == null) return;
    setState(() => _followingUser = true);
    _mapController.move(pos, 16);
  }

  void _centerOnTarget() {
    final dest = _targetLatLng;
    if (dest == null) return;
    setState(() => _followingUser = false);
    _mapController.move(dest, 16);
  }

  void _fitBothMarkers() {
    final origin = _userPos;
    final dest = _targetLatLng;
    if (origin == null && dest == null) return;
    setState(() => _followingUser = false);
    if (origin != null && dest != null) {
      final bounds = LatLngBounds.fromPoints([origin, dest]);
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.fromLTRB(56, 100, 56, 260),
        ),
      );
    } else {
      _mapController.move(origin ?? dest!, 15);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final origin = _userPos;
    final dest = _targetLatLng;
    final initialCenter = origin ?? dest ?? const LatLng(-6.200000, 106.816666);

    final markers = <Marker>[
      if (origin != null)
        Marker(
          point: origin,
          width: 38,
          height: 38,
          child: Container(
            decoration: BoxDecoration(
              color: AppTheme.primaryBlue,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
            ),
            child: const Icon(Icons.navigation_rounded, color: Colors.white, size: 18),
          ),
        ),
      if (dest != null)
        Marker(
          point: dest,
          width: 44,
          height: 44,
          child: Container(
            decoration: BoxDecoration(
              color: _targetDevice.isOnline ? AppTheme.emerald : AppTheme.rose,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
            ),
            child: const Icon(Icons.smartphone_rounded, color: Colors.white, size: 20),
          ),
        ),
    ];

    final polylines = <Polyline>[
      if (_route != null && _route!.points.isNotEmpty)
        Polyline(
          points: _route!.points,
          strokeWidth: 5,
          color: _route!.isFallback ? AppTheme.amber : AppTheme.primaryBlue,
        ),
    ];

    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: initialCenter,
              initialZoom: 14,
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _followingUser) {
                  setState(() => _followingUser = false);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.mytrack.mytrack_mobile',
              ),
              PolylineLayer(polylines: polylines),
              MarkerLayer(markers: markers),
            ],
          ),
          // Top Header
          Positioned(
            top: MediaQuery.of(context).padding.top + 12,
            left: 16,
            right: 16,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                      visualDensity: VisualDensity.compact,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Navigating to ${_targetDevice.deviceName}',
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'Target updated ${formatRelativeTime(_targetDevice.latestLocation?.recordedAt)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    StatusPill(
                      label: _targetDevice.isOnline ? 'Online' : 'Offline',
                      color: _targetDevice.isOnline ? AppTheme.emerald : AppTheme.rose,
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Right-side Map Controls
          Positioned(
            right: 16,
            bottom: 240,
            child: Column(
              children: [
                FloatingActionButton.small(
                  heroTag: 'nav_center_user',
                  tooltip: 'Center on My Location',
                  onPressed: _centerOnUser,
                  child: Icon(
                    Icons.my_location_rounded,
                    color: _followingUser ? AppTheme.primaryBlue : null,
                  ),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.small(
                  heroTag: 'nav_center_target',
                  tooltip: 'Center on Target Device',
                  onPressed: _centerOnTarget,
                  child: const Icon(Icons.location_searching_rounded),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.small(
                  heroTag: 'nav_fit_route',
                  tooltip: 'Fit Route',
                  onPressed: _fitBothMarkers,
                  child: const Icon(Icons.zoom_out_map_rounded),
                ),
              ],
            ),
          ),
          // Bottom Navigation Summary Panel
          Positioned(
            left: 16,
            right: 16,
            bottom: MediaQuery.of(context).padding.bottom + 16,
            child: Card(
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_loadingRoute)
                      const LinearProgressIndicator(minHeight: 3)
                    else if (_route != null) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  RoutingService.formatDistance(_route!.distanceMeters),
                                  style: theme.textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.primaryBlue,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Est. ${RoutingService.formatDuration(_route!.durationSeconds)}',
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_route!.isFallback)
                            const StatusPill(
                              label: 'Direct Line',
                              color: AppTheme.amber,
                              icon: Icons.alt_route_rounded,
                            )
                          else
                            const StatusPill(
                              label: 'OSRM Route',
                              color: AppTheme.emerald,
                              icon: Icons.directions_rounded,
                            ),
                        ],
                      ),
                      if (_route!.isFallback) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Routing server unavailable — showing direct-line distance and estimated time.',
                          style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.amber),
                        ),
                      ],
                    ] else
                      const Text('Waiting for GPS location to calculate route...'),
                    const SizedBox(height: 14),
                    FilledButton.tonalIcon(
                      onPressed: () => Navigator.of(context).pop(),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.rose.withValues(alpha: 0.12),
                        foregroundColor: AppTheme.rose,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: const Text(
                        'Stop Navigation',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
