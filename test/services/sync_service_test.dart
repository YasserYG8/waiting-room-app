import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:waiting_room_app/models/client.dart';
import 'package:waiting_room_app/models/sync_status.dart';
import 'package:waiting_room_app/repositories/queue_repository.dart';
import 'package:waiting_room_app/services/sync_service.dart';
import 'package:waiting_room_app/storage/local_queue_storage.dart';

class FakeQueueRepository extends Fake implements QueueRepository {
  final List<Client> registeredClients = [];
  bool shouldThrow = false;

  @override
  Future<void> registerOnServer(Client client) async {
    if (shouldThrow) {
      throw Exception('Network error');
    }
    registeredClients.add(client);
  }
}

void main() {
  setUpAll(() {
    databaseFactory = databaseFactoryFfi;
  });

  test('SyncService marks pending records as synced on success', () async {
    final storage = LocalQueueStorage(inMemory: true);
    final repo = FakeQueueRepository();
    final syncService = SyncService(storage, repo);

    final client = Client(
      id: 'c1',
      name: 'Yasser',
      createdAt: DateTime(2026, 1, 1),
      syncStatus: SyncStatus.pending,
    );

    await storage.saveClient(client.toLocalMap());
    await syncService.synchronize();

    expect(repo.registeredClients.length, 1);
    final pendingAfter = await storage.getPendingClients();
    expect(pendingAfter, isEmpty);
    await storage.close();
  });

  test('SyncService marks record as failed when repository throws', () async {
    final storage = LocalQueueStorage(inMemory: true);
    final repo = FakeQueueRepository()..shouldThrow = true;
    final syncService = SyncService(storage, repo);

    final client = Client(
      id: 'c2',
      name: 'Offline User',
      createdAt: DateTime(2026, 1, 1),
      syncStatus: SyncStatus.pending,
    );

    await storage.saveClient(client.toLocalMap());
    await syncService.synchronize();

    final pendingAfter = await storage.getPendingClients();
    expect(pendingAfter.length, 1);
    expect(pendingAfter.first['sync_status'], 'failed');
    await storage.close();
  });
}
