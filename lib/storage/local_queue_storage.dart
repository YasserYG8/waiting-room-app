import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/sync_status.dart';

class LocalQueueStorage {
  static Database? _sharedDatabase;
  static final List<Map<String, dynamic>> _webStore = [];
  Database? _instanceDatabase;
  final List<Map<String, dynamic>> _instanceWebStore = [];
  final bool inMemory;
  bool _useFallbackStore = kIsWeb;

  LocalQueueStorage({this.inMemory = false});

  List<Map<String, dynamic>> get _fallbackList =>
      inMemory ? _instanceWebStore : _webStore;

  Future<Database?> _getDbOrNull() async {
    if (_useFallbackStore) return null;
    try {
      return await database;
    } catch (_) {
      _useFallbackStore = true;
      return null;
    }
  }

  Future<Database> get database async {
    if (inMemory) {
      if (_instanceDatabase != null) return _instanceDatabase!;
      _instanceDatabase = await _initDB();
      return _instanceDatabase!;
    }
    if (_sharedDatabase != null) return _sharedDatabase!;
    _sharedDatabase = await _initDB();
    return _sharedDatabase!;
  }

  Future<Database> _initDB() async {
    final dbPath = inMemory
        ? inMemoryDatabasePath
        : join(await getDatabasesPath(), 'waiting_queue.db');

    return openDatabase(
      dbPath,
      version: 1,
      singleInstance: !inMemory,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE clients (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            lat REAL,
            lng REAL,
            location_accuracy_m REAL,
            created_at TEXT NOT NULL,
            sync_status TEXT NOT NULL
          )
        ''');
      },
    );
  }

  Future<void> saveClient(Map<String, dynamic> client) async {
    final db = await _getDbOrNull();
    if (db == null) {
      final copy = Map<String, dynamic>.from(client);
      final idx = _fallbackList.indexWhere((e) => e['id'] == copy['id']);
      if (idx >= 0) {
        _fallbackList[idx] = copy;
      } else {
        _fallbackList.add(copy);
      }
      return;
    }
    await db.insert(
      'clients',
      client,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getClients() async {
    final db = await _getDbOrNull();
    if (db == null) {
      final list = _fallbackList.map(Map<String, dynamic>.from).toList();
      list.sort((a, b) =>
          (b['created_at'] as String).compareTo(a['created_at'] as String));
      return list;
    }
    return db.query('clients', orderBy: 'created_at DESC, id DESC');
  }

  Future<List<Map<String, dynamic>>> getPendingClients() async {
    final db = await _getDbOrNull();
    if (db == null) {
      final list = _fallbackList
          .where((e) =>
              e['sync_status'] == 'pending' || e['sync_status'] == 'failed')
          .map(Map<String, dynamic>.from)
          .toList();
      list.sort((a, b) =>
          (a['created_at'] as String).compareTo(b['created_at'] as String));
      return list;
    }
    return db.query(
      'clients',
      where: 'sync_status = ? OR sync_status = ?',
      whereArgs: ['pending', 'failed'],
      orderBy: 'created_at ASC, id ASC',
    );
  }

  Future<void> updateSyncStatus(String id, SyncStatus status) async {
    final db = await _getDbOrNull();
    if (db == null) {
      for (final item in _fallbackList) {
        if (item['id'] == id) {
          item['sync_status'] = status.name;
        }
      }
      return;
    }
    await db.update(
      'clients',
      {'sync_status': status.name},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteClient(String id) async {
    final db = await _getDbOrNull();
    if (db == null) {
      _fallbackList.removeWhere((e) => e['id'] == id);
      return;
    }
    await db.delete(
      'clients',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> close() async {
    if (_useFallbackStore) {
      _fallbackList.clear();
      return;
    }
    final db = inMemory ? _instanceDatabase : _sharedDatabase;
    if (db != null) {
      await db.close();
      if (inMemory) {
        _instanceDatabase = null;
      } else {
        _sharedDatabase = null;
      }
    }
  }
}
