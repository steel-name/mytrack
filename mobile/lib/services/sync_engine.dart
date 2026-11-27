import 'dart:math';
import '../storage/offline_queue_db.dart';
import 'api_client.dart';

class SyncEngine {
  final OfflineQueueDb queueDb;
  final MytrackApiClient apiClient;

  SyncEngine({required this.queueDb, required this.apiClient});

  /// Exponential backoff in milliseconds: 5s, 10s, 20s, 40s, ... capped at 15 minutes.
  static int computeBackoffMs(int retryCount) {
    const baseMs = 5000;
    const maxMs = 15 * 60 * 1000;
    final multiplier = pow(2, min(retryCount, 8)).toInt();
    return min(baseMs * multiplier, maxMs);
  }

  Future<int> flushQueue() async {
    int totalSynced = 0;

    while (true) {
      final batch = await queueDb.fetchReadyBatch(limit: 50);
      if (batch.isEmpty) break;

      try {
        await apiClient.uploadLocations(batch);
        final ids = batch.map((p) => p.localId).whereType<int>().toList();
        await queueDb.deleteByIds(ids);
        totalSynced += batch.length;
      } catch (err) {
        final maxRetry = batch.map((p) => p.retryCount).reduce(max);
        final nextRetryAtMs = DateTime.now().millisecondsSinceEpoch + computeBackoffMs(maxRetry);
        await queueDb.markRetryFailed(batch, nextRetryAtMs);
        await queueDb.logSyncFailure('Sync failed: $err');
        break;
      }
    }

    return totalSynced;
  }
}
