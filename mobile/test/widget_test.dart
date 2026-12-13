import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:mytrack_mobile/config/app_config.dart';
import 'package:mytrack_mobile/main.dart';
import 'package:mytrack_mobile/services/routing_service.dart';
import 'package:mytrack_mobile/services/sync_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('MytrackApp renders first-time device setup screen when unconfigured', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MytrackApp());
    await tester.pumpAndSettle();

    expect(find.text('MYTRACK'), findsOneWidget);
    expect(find.text('Save Setup & Start Tracking'), findsOneWidget);
    expect(find.text('Sign In'), findsNothing);
    expect(find.text('Create Account'), findsNothing);
    expect(find.text('API Base URL'), findsNothing);
  });

  test('AppConfig uses embedded production API URL by default', () {
    expect(AppConfig.environment, 'production');
    expect(AppConfig.apiBaseUrl, 'https://mytrack-api.loktra.workers.dev');
  });

  test('RoutingService falls back to direct-line route when OSRM is unavailable', () async {
    final mockClient = MockClient((_) async => http.Response('Service Unavailable', 503));
    final routing = RoutingService(client: mockClient);

    const origin = LatLng(-6.200000, 106.816666);
    const dest = LatLng(-6.210000, 106.826666);
    final route = await routing.fetchRoute(origin: origin, destination: dest);

    expect(route.isFallback, isTrue);
    expect(route.points, hasLength(2));
    expect(route.distanceMeters, greaterThan(1000));
    expect(route.durationSeconds, greaterThan(60));
  });

  test('RoutingService formats distance and duration cleanly', () {
    expect(RoutingService.formatDistance(450), '450 m');
    expect(RoutingService.formatDistance(2450), '2.5 km');
    expect(RoutingService.formatDuration(40), '1 min');
    expect(RoutingService.formatDuration(4500), '1 hr 15 min');
  });

  test('SyncEngine computes capped exponential backoff', () {
    expect(SyncEngine.computeBackoffMs(0), 5000);
    expect(SyncEngine.computeBackoffMs(1), 10000);
    expect(SyncEngine.computeBackoffMs(2), 20000);
    expect(SyncEngine.computeBackoffMs(10), 15 * 60 * 1000);
  });
}
