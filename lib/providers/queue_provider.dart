import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../local_queue_service.dart';
import '../models/client.dart';
import '../models/queue_state.dart';
import '../models/sync_status.dart';
import '../repositories/queue_repository.dart';
import '../services/geolocation_service.dart';
import '../services/sync_service.dart';
import '../storage/local_queue_storage.dart';

class QueueProvider extends ChangeNotifier {
  final QueueRepository _repository;
  final GeolocationService _geolocationService;
  final LocalQueueStorage _storage;
  final SyncService _syncService;
  final SupabaseClient? _supabase;
  final LocalQueueService? _legacyLocalDb;
  RealtimeChannel? _channel;

  final List<Client> _clients = [];
  QueueState _state = QueueState.initial;
  String? _errorMessage;

  int _page = 0;
  final int _pageSize = 20;
  bool _hasMore = true;
  bool _isLoadingMore = false;

  QueueProvider([
    QueueRepository? repository,
    GeolocationService? geolocationService,
    LocalQueueStorage? storage,
    SyncService? syncService,
  ])  : _supabase = _tryGetSupabaseClient(),
        _legacyLocalDb = null,
        _repository = repository ?? QueueRepository(_tryGetSupabaseClient()),
        _geolocationService = geolocationService ?? GeolocationService(),
        _storage = storage ?? LocalQueueStorage(),
        _syncService = syncService ??
            SyncService(
              storage ?? LocalQueueStorage(),
              repository ?? QueueRepository(_tryGetSupabaseClient()),
            ) {
    if (repository == null && _supabase != null) {
      unawaited(initializeQueue());
    }
  }

  QueueProvider.forTesting(
    SupabaseClient supabase, {
    LocalQueueService? localDb,
    GeolocationService? geoService,
    LocalQueueStorage? storage,
  })  : _supabase = supabase,
        _legacyLocalDb = localDb ?? LocalQueueService(inMemory: true),
        _repository = QueueRepository(supabase),
        _geolocationService = geoService ?? GeolocationService(),
        _storage = storage ?? LocalQueueStorage(inMemory: true),
        _syncService = SyncService(
          storage ?? LocalQueueStorage(inMemory: true),
          QueueRepository(supabase),
        );

  static SupabaseClient? _tryGetSupabaseClient() {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  List<Client> get clients => _clients;
  QueueState get state => _state;
  bool get hasMore => _hasMore;
  bool get isLoadingMore => _isLoadingMore;
  String? get errorMessage => _errorMessage;

  Future<void> initializeQueue() async {
    List<Client> localClients = [];
    try {
      final localRows = await _storage.getClients();
      localClients = localRows.map(Client.fromLocalMap).toList();
      if (localClients.isNotEmpty) {
        _clients
          ..clear()
          ..addAll(localClients);
        _state = QueueState.loaded;
        notifyListeners();
      }
      await synchronizeLocalQueue();
    } catch (_) {}
    await fetchInitialQueue();
    if (_state == QueueState.error) {
      _clients
        ..clear()
        ..addAll(localClients);
      _state = _clients.isEmpty ? QueueState.empty : QueueState.loaded;
      _errorMessage = null;
      notifyListeners();
    }
    setupRealtimeSubscription();
  }

  Future<void> synchronizeLocalQueue() async {
    try {
      await _syncService.synchronize();
    } catch (_) {}
  }

  Future<void> fetchInitialQueue() async {
    _state = QueueState.loading;
    _page = 0;
    _hasMore = true;
    notifyListeners();

    try {
      final data = await _repository.fetchPage(offset: 0, limit: _pageSize);
      _clients.clear();
      _clients.addAll(data);
      _state = _clients.isEmpty ? QueueState.empty : QueueState.loaded;
      if (data.length < _pageSize) _hasMore = false;
    } catch (e) {
      _errorMessage = 'Failed to load queue';
      _state = QueueState.error;
    } finally {
      notifyListeners();
    }
  }

  Future<void> loadMore() async {
    if (_isLoadingMore || !_hasMore) return;
    _isLoadingMore = true;
    notifyListeners();

    try {
      _page++;
      final newClients = await _repository.fetchPage(
        offset: _page * _pageSize,
        limit: _pageSize,
      );

      final existingIds = _clients.map((c) => c.id).toSet();
      final uniqueNewClients =
          newClients.where((c) => !existingIds.contains(c.id));

      _clients.addAll(uniqueNewClients);
      if (newClients.length < _pageSize) _hasMore = false;
    } catch (_) {
      _page--;
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  void handleRealtimeInsert(Client client) {
    final exists = _clients.any((c) => c.id == client.id);
    if (!exists) {
      _clients.insert(0, client);
      if (_state == QueueState.empty) _state = QueueState.loaded;
      notifyListeners();
    }
  }

  void setupRealtimeSubscription() {
    final supabase = _supabase;
    if (supabase == null || _channel != null) return;
    try {
      _channel = supabase
          .channel('public:clients')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'clients',
            callback: (payload) async {
              final newClient = Client.fromSupabaseMap(payload.newRecord);
              try {
                await _storage.saveClient(newClient.toLocalMap());
              } catch (_) {}
              handleRealtimeInsert(newClient);
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.delete,
            schema: 'public',
            table: 'clients',
            callback: (payload) async {
              final deletedId = payload.oldRecord['id']?.toString();
              if (deletedId == null) return;
              try {
                await _storage.deleteClient(deletedId);
              } catch (_) {}
              _clients.removeWhere((client) => client.id == deletedId);
              if (_clients.isEmpty && _state == QueueState.loaded) {
                _state = QueueState.empty;
              }
              notifyListeners();
            },
          )
          .subscribe();
    } catch (_) {}
  }

  Future<void> addClient(String name) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) return;

    final clientId = const Uuid().v4();
    final createdAt = DateTime.now();

    final provisionalClient = Client(
      id: clientId,
      name: trimmedName,
      createdAt: createdAt,
      syncStatus: SyncStatus.pending,
    );

    _clients.add(provisionalClient);
    _clients.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    _state = QueueState.loaded;
    notifyListeners();

    Position? position;
    try {
      position = await _geolocationService.getCurrentPosition();
    } catch (_) {
      position = null;
    }

    final newClient = Client(
      id: clientId,
      name: trimmedName,
      lat: position?.latitude,
      lng: position?.longitude,
      locationAccuracy: position?.accuracy,
      createdAt: createdAt,
      syncStatus: SyncStatus.pending,
    );

    final index = _clients.indexWhere((c) => c.id == clientId);
    if (index != -1) {
      _clients[index] = newClient;
      notifyListeners();
    }

    if (_legacyLocalDb != null) {
      try {
        await _legacyLocalDb.insertClientLocally(
          newClient.toMap(includeSyncStatus: true),
        );
      } catch (_) {}
    } else {
      try {
        await _storage.saveClient(newClient.toLocalMap());
      } catch (_) {}
    }

    if (_legacyLocalDb != null) {
      unawaited(_syncLegacyLocalToRemote());
    } else {
      unawaited(synchronizeLocalQueue());
    }
  }

  Future<void> _syncLegacyLocalToRemote() async {
    final localDb = _legacyLocalDb;
    final supabase = _supabase;
    if (localDb == null || supabase == null) return;

    try {
      final unsynced = await localDb.getUnsyncedClients();
      for (final clientMap in unsynced) {
        try {
          final remoteClient = Map<String, dynamic>.from(clientMap)
            ..remove('is_synced');
          await supabase.from('clients').upsert(remoteClient);
          await localDb.markClientAsSynced(clientMap['id'] as String);
        } catch (_) {}
      }
      final refreshedData = await localDb.getClients();
      _clients
        ..clear()
        ..addAll(refreshedData.map(Client.fromMap));
      notifyListeners();
    } catch (_) {}
  }

  Future<void> removeClient(String id) async {
    final index = _clients.indexWhere((c) => c.id == id || c.name == id);
    final targetId = index != -1 ? _clients[index].id : id;
    if (index != -1) {
      _clients.removeAt(index);
      if (_clients.isEmpty && _state == QueueState.loaded) {
        _state = QueueState.empty;
      }
      notifyListeners();
    }

    try {
      await _repository.deleteClient(targetId);
    } catch (_) {}

    if (_legacyLocalDb != null) {
      try {
        final db = await _legacyLocalDb.database;
        await db.delete(
          LocalQueueService.tableName,
          where: 'id = ?',
          whereArgs: [targetId],
        );
      } catch (_) {}
    } else {
      try {
        await _storage.deleteClient(targetId);
      } catch (_) {}
    }
  }

  Future<void> nextClient() async {
    if (_clients.isEmpty) return;
    final firstClient = _clients.first;
    await removeClient(firstClient.id);
  }

  @override
  void dispose() {
    if (_channel != null && _supabase != null) {
      _supabase.removeChannel(_channel!);
    }
    super.dispose();
  }
}
