import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/api_client.dart';
import 'services/location_tracker_service.dart';
import 'services/sync_engine.dart';
import 'storage/offline_queue_db.dart';

void main() {
  runApp(const MytrackApp());
}

class MytrackApp extends StatelessWidget {
  const MytrackApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MYTRACK',
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF0F172A),
        useMaterial3: true,
      ),
      home: const TrackerHomePage(),
    );
  }
}

class TrackerHomePage extends StatefulWidget {
  const TrackerHomePage({super.key});

  @override
  State<TrackerHomePage> createState() => _TrackerHomePageState();
}

class _TrackerHomePageState extends State<TrackerHomePage> {
  final _baseUrlController = TextEditingController(text: 'https://api.mytrack.example');
  final _tokenController = TextEditingController();
  final _queueDb = OfflineQueueDb();

  LocationTrackerService? _tracker;
  int _pendingCount = 0;
  bool _isTracking = false;
  String _statusMessage = 'Idle';

  @override
  void initState() {
    super.initState();
    _loadSavedConfig();
  }

  Future<void> _loadSavedConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString('base_url');
    final savedToken = prefs.getString('device_token');
    if (savedUrl != null) _baseUrlController.text = savedUrl;
    if (savedToken != null) _tokenController.text = savedToken;
    await _refreshPendingCount();
  }

  Future<void> _refreshPendingCount() async {
    final count = await _queueDb.pendingCount();
    if (mounted) {
      setState(() => _pendingCount = count);
    }
  }

  Future<void> _toggleTracking() async {
    if (_isTracking) {
      _tracker?.stop();
      setState(() {
        _isTracking = false;
        _statusMessage = 'Tracking stopped by user';
      });
      return;
    }

    final permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      setState(() => _statusMessage = 'Location permission denied');
      return;
    }

    final baseUrl = _baseUrlController.text.trim();
    final token = _tokenController.text.trim();
    if (baseUrl.isEmpty || token.isEmpty) {
      setState(() => _statusMessage = 'Enter API Base URL and Device Token');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('base_url', baseUrl);
    await prefs.setString('device_token', token);

    final apiClient = MytrackApiClient(baseUrl: baseUrl, deviceToken: token);
    final syncEngine = SyncEngine(queueDb: _queueDb, apiClient: apiClient);
    _tracker = LocationTrackerService(
      queueDb: _queueDb,
      apiClient: apiClient,
      syncEngine: syncEngine,
    );

    await _tracker!.start();
    await _refreshPendingCount();
    if (mounted) {
      setState(() {
        _isTracking = true;
        _statusMessage = 'Tracking active';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('MYTRACK Tracker')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _baseUrlController,
              decoration: const InputDecoration(labelText: 'API Base URL', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _tokenController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Device Token (myt_dev_...)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _toggleTracking,
              child: Text(_isTracking ? 'Stop Tracking' : 'Start Tracking'),
            ),
            const SizedBox(height: 16),
            Text('Status: $_statusMessage'),
            Text('Offline Queue Pending: $_pendingCount points'),
          ],
        ),
      ),
    );
  }
}
