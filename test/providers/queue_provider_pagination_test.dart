import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:waiting_room_app/models/client.dart';
import 'package:waiting_room_app/models/queue_state.dart';
import 'package:waiting_room_app/providers/queue_provider.dart';
import 'package:waiting_room_app/repositories/queue_repository.dart';
import 'package:waiting_room_app/services/geolocation_service.dart';

class FakePaginatedRepository extends Fake implements QueueRepository {
  final List<Client> allClients;
  bool shouldThrow = false;

  FakePaginatedRepository(this.allClients);

  @override
  Future<List<Client>> fetchPage({
    required int offset,
    required int limit,
  }) async {
    if (shouldThrow) throw Exception('Server error');
    if (offset >= allClients.length) return [];
    final end = (offset + limit) > allClients.length
        ? allClients.length
        : (offset + limit);
    return allClients.sublist(offset, end);
  }
}

class FakeGeoService extends Fake implements GeolocationService {
  @override
  Future<Position?> getCurrentPosition() async => null;
}

void main() {
  test('fetchInitialQueue loads first page and sets loaded state', () async {
    final clients = List.generate(
      25,
      (i) => Client(
        id: 'id-$i',
        name: 'Client $i',
        createdAt: DateTime(2026, 1, 1).add(Duration(minutes: i)),
      ),
    );
    final repo = FakePaginatedRepository(clients);
    final provider = QueueProvider(repo, FakeGeoService());

    await provider.fetchInitialQueue();

    expect(provider.state, QueueState.loaded);
    expect(provider.clients.length, 20);
    expect(provider.hasMore, isTrue);
  });

  test('loadMore appends second page without duplicates', () async {
    final clients = List.generate(
      25,
      (i) => Client(
        id: 'id-$i',
        name: 'Client $i',
        createdAt: DateTime(2026, 1, 1).add(Duration(minutes: i)),
      ),
    );
    final repo = FakePaginatedRepository(clients);
    final provider = QueueProvider(repo, FakeGeoService());

    await provider.fetchInitialQueue();
    await provider.loadMore();

    expect(provider.clients.length, 25);
    expect(provider.hasMore, isFalse);
  });

  test('handleRealtimeInsert prevents duplicate records', () async {
    final initial = [
      Client(
        id: 'id-1',
        name: 'Client 1',
        createdAt: DateTime(2026, 1, 1),
      ),
    ];
    final repo = FakePaginatedRepository(initial);
    final provider = QueueProvider(repo, FakeGeoService());

    await provider.fetchInitialQueue();
    provider.handleRealtimeInsert(initial.first);
    expect(provider.clients.length, 1);

    provider.handleRealtimeInsert(
      Client(
        id: 'id-2',
        name: 'Client 2',
        createdAt: DateTime(2026, 1, 2),
      ),
    );
    expect(provider.clients.length, 2);
    expect(provider.clients.first.id, 'id-2');
  });
}
