import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../../config/app_config.dart';
import '../../models/tracking_models.dart';
import '../../services/api_client.dart';
import '../../services/foreground_tracking_service.dart';
import '../../services/location_tracker_service.dart';
import '../../services/routing_service.dart';
import '../../services/session_manager.dart';
import '../../storage/offline_queue_db.dart';
import '../theme/app_theme.dart';
import '../widgets/status_badges.dart';
import 'device_detail_screen.dart';
import 'navigation_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final SessionData session;
  final ValueChanged<SessionData> onSessionUpdated;
  final VoidCallback onResetSetup;

  const HomeScreen({
    super.key,
    required this.session,
    required this.onSessionUpdated,
    required this.onResetSetup,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final MapController _mapController = MapController();
  final OfflineQueueDb _queueDb = OfflineQueueDb();

  late SessionData _session;
  List<TrackedDeviceOverview> _devices = [];
  LatLng? _userPos;
  bool _hasLocationPermission = true;
  bool _gpsEnabled = true;
  bool _internetConnected = true;
  bool _trackingRunning = false;
  int _pendingCount = 0;
  String? _lastTickTime;
  bool _loadingDevices = true;
  bool _permissionDialogShown = false;

  Timer? _devicesPollTimer;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  @override
  void initState() {
    super.initState();
    _session = widget.session;
    WidgetsBinding.instance.addObserver(this);
    FlutterForegroundTask.addTaskDataCallback(_onForegroundData);

    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final online = !results.contains(ConnectivityResult.none);
      if (mounted) setState(() => _internetConnected = online);
      if (online && _trackingRunning) {
        ForegroundTrackingController.requestImmediateSync();
      }
    });

    _initializeEverything();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    FlutterForegroundTask.removeTaskDataCallback(_onForegroundData);
    _devicesPollTimer?.cancel();
    _connectivitySub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissionsAndAutoStart(allowPrompt: false);
      _fetchDevices();
    }
  }

  void _onForegroundData(Object data) {
    if (data is! Map) return;
    final event = data['event'];
    if (event == 'stopped_from_notification') {
      if (mounted) setState(() => _trackingRunning = false);
      return;
    }
    if (event == 'tick' && data['data'] is Map) {
      final tick = TrackingTickResult.fromMap(data['data'] as Map);
      if (!mounted) return;
      setState(() {
        if (tick.latitude != null && tick.longitude != null) {
          _userPos = LatLng(tick.latitude!, tick.longitude!);
        }
        _gpsEnabled = tick.gpsEnabled;
        _hasLocationPermission = tick.hasPermission;
        _internetConnected = tick.internetConnected;
        _pendingCount = tick.pendingCount;
        _lastTickTime = tick.recordedAt;
      });
    }
  }

  Future<void> _initializeEverything() async {
    await _refreshLocalStatus();
    await _checkPermissionsAndAutoStart(allowPrompt: true);
    await _fetchDevices();

    _devicesPollTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _fetchDevices(),
    );
  }

  Future<void> _refreshLocalStatus() async {
    final pending = await _queueDb.pendingCount();
    final gps = await Geolocator.isLocationServiceEnabled();
    final conn = await Connectivity().checkConnectivity();
    final online = !conn.contains(ConnectivityResult.none);
    final running = await ForegroundTrackingController.isRunning();

    if (!mounted) return;
    setState(() {
      _pendingCount = pending;
      _gpsEnabled = gps;
      _internetConnected = online;
      _trackingRunning = running;
    });
  }

  Future<void> _checkPermissionsAndAutoStart({required bool allowPrompt}) async {
    final notifStatus = await FlutterForegroundTask.checkNotificationPermission();
    if (notifStatus != NotificationPermission.granted && allowPrompt) {
      await FlutterForegroundTask.requestNotificationPermission();
    }

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied && allowPrompt && !_permissionDialogShown) {
      _permissionDialogShown = true;
      if (mounted) {
        final shouldRequest = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Location Permission Needed'),
            content: const Text(
              'MYTRACK needs location access to automatically track this device and show your position on the map—even when minimized.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Not Now'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Allow Location'),
              ),
            ],
          ),
        );
        if (shouldRequest == true) {
          perm = await Geolocator.requestPermission();
        }
      }
    }

    final granted = perm == LocationPermission.always || perm == LocationPermission.whileInUse;
    final gps = await Geolocator.isLocationServiceEnabled();

    if (mounted) {
      setState(() {
        _hasLocationPermission = granted;
        _gpsEnabled = gps;
      });
    }

    if (granted) {
      try {
        final pos = await Geolocator.getLastKnownPosition() ??
            await Geolocator.getCurrentPosition(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.medium,
                timeLimit: Duration(seconds: 8),
              ),
            );
        if (mounted) {
          final next = LatLng(pos.latitude, pos.longitude);
          final shouldMove = _userPos == null;
          setState(() => _userPos = next);
          if (shouldMove) {
            _mapController.move(next, 14.5);
          }
        }
      } catch (_) {}

      if (_session.autoTrackingEnabled) {
        await ForegroundTrackingController.ensureStarted(
          intervalSeconds: _session.updateIntervalSeconds,
        );
        final running = await ForegroundTrackingController.isRunning();
        if (mounted) setState(() => _trackingRunning = running);
      }
    }
  }

  Future<void> _fetchDevices() async {
    try {
      final api = MytrackApiClient(
        baseUrl: AppConfig.apiBaseUrl,
        deviceToken: _session.deviceToken,
        userToken: _session.userToken,
      );
      final devices = await api.getDashboardOverview();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _loadingDevices = false;
      });
    } on ApiException catch (e) {
      if (e.statusCode == 401 && mounted) {
        await ForegroundTrackingController.stop();
        await SessionManager().clearSession();
        widget.onResetSetup();
      } else if (mounted) {
        setState(() => _loadingDevices = false);
      }
    } catch (_) {
      if (mounted) setState(() => _loadingDevices = false);
    }
  }

  void _centerOnUser() {
    if (_userPos != null) {
      _mapController.move(_userPos!, 15.5);
    } else {
      _checkPermissionsAndAutoStart(allowPrompt: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onlineCount = _devices.where((d) => d.isOnline).length;

    final markers = <Marker>[
      // Connected devices markers
      for (final device in _devices)
        if (device.latestLocation != null)
          Marker(
            point: LatLng(device.latestLocation!.latitude, device.latestLocation!.longitude),
            width: 110,
            height: 62,
            child: GestureDetector(
              onTap: () => _openDeviceDetail(device),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                    ),
                    child: Text(
                      device.deviceName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: device.isOnline ? AppTheme.emerald : AppTheme.rose,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2.5),
                      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                    ),
                    child: const Icon(Icons.smartphone_rounded, color: Colors.white, size: 15),
                  ),
                ],
              ),
            ),
          ),
      // Current user marker
      if (_userPos != null)
        Marker(
          point: _userPos!,
          width: 30,
          height: 30,
          child: Container(
            decoration: BoxDecoration(
              color: AppTheme.primaryBlue,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
            ),
          ),
        ),
    ];

    final trackingColor = !_hasLocationPermission || !_gpsEnabled
        ? AppTheme.amber
        : (_trackingRunning ? AppTheme.emerald : Colors.grey);
    final trackingLabel = !_hasLocationPermission
        ? 'Permission Needed'
        : (!_gpsEnabled
            ? 'GPS Off'
            : (_trackingRunning ? 'Tracking Active' : 'Tracking Paused'));

    return WithForegroundTask(
      child: Scaffold(
        body: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _userPos ?? const LatLng(-6.200000, 106.816666),
                initialZoom: 14,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.mytrack.mytrack_mobile',
                ),
                MarkerLayer(markers: markers),
              ],
            ),
            // Top Status Bar
            Positioned(
              top: MediaQuery.of(context).padding.top + 12,
              left: 14,
              right: 14,
              child: Card(
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      StatusPill(label: trackingLabel, color: trackingColor),
                      const SizedBox(width: 8),
                      Icon(
                        _gpsEnabled ? Icons.gps_fixed_rounded : Icons.gps_off_rounded,
                        size: 18,
                        color: _gpsEnabled ? AppTheme.emerald : AppTheme.rose,
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        _internetConnected ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                        size: 18,
                        color: _internetConnected ? AppTheme.emerald : AppTheme.amber,
                      ),
                      if (_pendingCount > 0) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.amber.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$_pendingCount q',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.amber,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.settings_outlined),
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Settings',
                        onPressed: _openSettings,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // Right-side Map Controls
            Positioned(
              right: 16,
              bottom: MediaQuery.of(context).size.height * 0.34,
              child: Column(
                children: [
                  FloatingActionButton.small(
                    heroTag: 'home_my_location',
                    tooltip: 'My Location',
                    onPressed: _centerOnUser,
                    child: const Icon(Icons.my_location_rounded),
                  ),
                  const SizedBox(height: 10),
                  FloatingActionButton.small(
                    heroTag: 'home_refresh',
                    tooltip: 'Refresh Devices',
                    onPressed: _fetchDevices,
                    child: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            // Draggable One-Handed Devices Sheet
            DraggableScrollableSheet(
              initialChildSize: 0.32,
              minChildSize: 0.18,
              maxChildSize: 0.72,
              builder: (context, scrollController) {
                return Container(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                    boxShadow: const [
                      BoxShadow(color: Colors.black12, blurRadius: 12, offset: Offset(0, -2)),
                    ],
                  ),
                  child: ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Text(
                            'Connected Devices',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const Spacer(),
                          Text(
                            '$onlineCount/${_devices.length} online',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      if (_userPos != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'My Location: ${_userPos!.latitude.toStringAsFixed(5)}, '
                          '${_userPos!.longitude.toStringAsFixed(5)}'
                          '${_lastTickTime != null ? ' • ${formatRelativeTime(_lastTickTime)}' : ''}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (!_hasLocationPermission || !_gpsEnabled) ...[
                        const SizedBox(height: 12),
                        _ActionBanner(
                          message: !_hasLocationPermission
                              ? 'Location permission is required for automatic tracking.'
                              : 'GPS is turned off. Enable GPS for accurate tracking.',
                          buttonLabel: !_hasLocationPermission ? 'Grant' : 'Enable GPS',
                          onPressed: () async {
                            if (!_hasLocationPermission) {
                              final perm = await Geolocator.requestPermission();
                              if (perm == LocationPermission.deniedForever) {
                                await Geolocator.openAppSettings();
                              }
                            } else {
                              await Geolocator.openLocationSettings();
                            }
                            await _checkPermissionsAndAutoStart(allowPrompt: false);
                          },
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (_loadingDevices)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_devices.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(child: Text('No devices linked to this account yet.')),
                        )
                      else
                        ..._devices.map((device) => _DeviceListCard(
                              device: device,
                              isCurrentDevice: device.id == _session.deviceId,
                              userPosition: _userPos,
                              onTap: () => _openDeviceDetail(device),
                              onNavigate: device.latestLocation == null
                                  ? null
                                  : () => _openNavigation(device),
                            )),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openDeviceDetail(TrackedDeviceOverview device) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DeviceDetailScreen(
          session: _session,
          device: device,
          userPosition: _userPos,
        ),
      ),
    );
  }

  void _openNavigation(TrackedDeviceOverview device) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NavigationScreen(
          session: _session,
          targetDevice: device,
          initialUserPosition: _userPos,
        ),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          session: _session,
          onSessionUpdated: (updated) {
            setState(() => _session = updated);
            widget.onSessionUpdated(updated);
          },
          onResetSetup: widget.onResetSetup,
        ),
      ),
    );
  }
}

class _ActionBanner extends StatelessWidget {
  final String message;
  final String buttonLabel;
  final VoidCallback onPressed;

  const _ActionBanner({
    required this.message,
    required this.buttonLabel,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.amber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.amber.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: AppTheme.amber, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
          ),
          TextButton(onPressed: onPressed, child: Text(buttonLabel)),
        ],
      ),
    );
  }
}

class _DeviceListCard extends StatelessWidget {
  final TrackedDeviceOverview device;
  final bool isCurrentDevice;
  final LatLng? userPosition;
  final VoidCallback onTap;
  final VoidCallback? onNavigate;

  const _DeviceListCard({
    required this.device,
    required this.isCurrentDevice,
    this.userPosition,
    required this.onTap,
    this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final loc = device.latestLocation;
    String subtitle = 'No location yet';
    if (loc != null) {
      final timeText = formatRelativeTime(loc.recordedAt);
      if (userPosition != null && !isCurrentDevice) {
        final dist = RoutingService.haversineMeters(
          userPosition!,
          LatLng(loc.latitude, loc.longitude),
        );
        subtitle = '${RoutingService.formatDistance(dist)} away • $timeText';
      } else {
        subtitle = '${loc.latitude.toStringAsFixed(4)}, ${loc.longitude.toStringAsFixed(4)} • $timeText';
      }
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: (device.isOnline ? AppTheme.emerald : Colors.grey).withValues(alpha: 0.14),
          child: Icon(
            Icons.smartphone_rounded,
            color: device.isOnline ? AppTheme.emerald : Colors.grey,
          ),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                device.deviceName,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isCurrentDevice) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'This device',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppTheme.primaryBlue),
                ),
              ),
            ],
          ],
        ),
        subtitle: Row(
          children: [
            Expanded(
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ),
            const SizedBox(width: 6),
            BatteryBadge(
              level: device.latestStatus?.batteryLevel,
              isCharging: device.latestStatus?.isCharging,
            ),
          ],
        ),
        trailing: IconButton(
          icon: const Icon(Icons.directions_rounded),
          color: AppTheme.primaryBlue,
          tooltip: 'Navigate',
          onPressed: onNavigate,
        ),
      ),
    );
  }
}
