import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../config/app_config.dart';
import '../../models/tracking_models.dart';
import '../../services/api_client.dart';
import '../../services/routing_service.dart';
import '../../services/session_manager.dart';
import '../theme/app_theme.dart';
import '../widgets/status_badges.dart';
import 'navigation_screen.dart';

class DeviceDetailScreen extends StatefulWidget {
  final SessionData session;
  final TrackedDeviceOverview device;
  final LatLng? userPosition;

  const DeviceDetailScreen({
    super.key,
    required this.session,
    required this.device,
    this.userPosition,
  });

  @override
  State<DeviceDetailScreen> createState() => _DeviceDetailScreenState();
}

class _DeviceDetailScreenState extends State<DeviceDetailScreen> {
  late TrackedDeviceOverview _device;
  List<LocationHistoryPoint> _history = [];
  bool _loadingHistory = true;

  @override
  void initState() {
    super.initState();
    _device = widget.device;
    _loadDetailsAndHistory();
  }

  Future<void> _loadDetailsAndHistory() async {
    final api = MytrackApiClient(
      baseUrl: AppConfig.apiBaseUrl,
      deviceToken: widget.session.deviceToken,
      userToken: widget.session.userToken,
    );

    try {
      final results = await Future.wait([
        api.getDeviceOverview(_device.id),
        api.getDeviceHistory(_device.id, limit: 50),
      ]);
      if (!mounted) return;
      setState(() {
        _device = results[0] as TrackedDeviceOverview;
        _history = results[1] as List<LocationHistoryPoint>;
        _loadingHistory = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = _device.latestLocation;
    final status = _device.latestStatus;

    String distanceText = 'Unavailable';
    if (loc != null && widget.userPosition != null) {
      final meters = RoutingService.haversineMeters(
        widget.userPosition!,
        LatLng(loc.latitude, loc.longitude),
      );
      distanceText = RoutingService.formatDistance(meters);
    }

    final subtitleParts = [_device.manufacturer, _device.model]
        .where((e) => e != null && e.trim().isNotEmpty)
        .join(' • ');

    final historyLatLngs = _history
        .map((p) => LatLng(p.latitude, p.longitude))
        .toList()
        .reversed
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(_device.deviceName),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadDetailsAndHistory,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadDetailsAndHistory,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _device.deviceName,
                                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              if (subtitleParts.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subtitleParts,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        StatusPill(
                          label: _device.isOnline ? 'Online' : 'Offline',
                          color: _device.isOnline ? AppTheme.emerald : AppTheme.rose,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _StatTile(
                          label: 'Battery',
                          child: BatteryBadge(
                            level: status?.batteryLevel,
                            isCharging: status?.isCharging,
                          ),
                        ),
                        _StatTile(
                          label: 'Distance',
                          child: Text(
                            distanceText,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                        _StatTile(
                          label: 'Last Seen',
                          child: Text(
                            formatRelativeTime(_device.lastSeenAt),
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: loc == null
                          ? null
                          : () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => NavigationScreen(
                                    session: widget.session,
                                    targetDevice: _device,
                                    initialUserPosition: widget.userPosition,
                                  ),
                                ),
                              );
                            },
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.directions_rounded),
                      label: const Text(
                        'Navigate to Device',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Last Known Location',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    if (loc == null)
                      const Text('No location points reported yet.')
                    else ...[
                      _InfoRow(
                        icon: Icons.location_on_outlined,
                        label: 'Coordinates',
                        value: '${loc.latitude.toStringAsFixed(6)}, ${loc.longitude.toStringAsFixed(6)}',
                      ),
                      _InfoRow(
                        icon: Icons.access_time_rounded,
                        label: 'Recorded',
                        value: formatRelativeTime(loc.recordedAt),
                      ),
                      if (loc.accuracy != null)
                        _InfoRow(
                          icon: Icons.gps_fixed_rounded,
                          label: 'Accuracy',
                          value: '±${loc.accuracy!.toStringAsFixed(0)} m',
                        ),
                      if (loc.speed != null)
                        _InfoRow(
                          icon: Icons.speed_rounded,
                          label: 'Speed',
                          value: '${(loc.speed! * 3.6).toStringAsFixed(1)} km/h',
                        ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Recent Location History',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const Spacer(),
                        if (!_loadingHistory)
                          Text(
                            '${_history.length} pts',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_loadingHistory)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: CircularProgressIndicator(),
                        ),
                      )
                    else if (_history.isEmpty)
                      const Text('No recent location history available.')
                    else ...[
                      SizedBox(
                        height: 180,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: FlutterMap(
                            options: MapOptions(
                              initialCenter: historyLatLngs.last,
                              initialZoom: 14,
                              interactionOptions: const InteractionOptions(
                                flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                              ),
                            ),
                            children: [
                              TileLayer(
                                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                userAgentPackageName: 'com.mytrack.mytrack_mobile',
                              ),
                              PolylineLayer(
                                polylines: [
                                  Polyline(
                                    points: historyLatLngs,
                                    strokeWidth: 4,
                                    color: AppTheme.primaryBlue,
                                  ),
                                ],
                              ),
                              MarkerLayer(
                                markers: [
                                  Marker(
                                    point: historyLatLngs.last,
                                    width: 28,
                                    height: 28,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryBlue,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Colors.white, width: 2.5),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ..._history.take(8).map(
                            (pt) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  const Icon(Icons.fiber_manual_record, size: 8, color: AppTheme.primaryBlue),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      '${pt.latitude.toStringAsFixed(5)}, ${pt.longitude.toStringAsFixed(5)}',
                                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                  Text(
                                    formatRelativeTime(pt.recordedAt),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final Widget child;

  const _StatTile({required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 4),
            child,
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Text(
            label,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13),
          ),
          const Spacer(),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ],
      ),
    );
  }
}
