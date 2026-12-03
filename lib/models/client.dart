import 'sync_status.dart';

class Client {
  final String id;
  final String name;
  final double? lat;
  final double? lng;
  final double? locationAccuracy;
  final DateTime createdAt;
  final SyncStatus syncStatus;
  final int isSynced;

  const Client({
    required this.id,
    required this.name,
    this.lat,
    this.lng,
    this.locationAccuracy,
    required this.createdAt,
    this.syncStatus = SyncStatus.synced,
    int? isSynced,
  }) : isSynced = isSynced ?? (syncStatus == SyncStatus.synced ? 1 : 0);

  bool get hasLocation => lat != null && lng != null;

  String get locationText {
    if (!hasLocation) {
      return 'Location not captured';
    }
    return '${lat!.toStringAsFixed(4)}, ${lng!.toStringAsFixed(4)}';
  }

  Map<String, dynamic> toSupabaseMap() {
    return {
      'id': id,
      'name': name,
      'lat': lat,
      'lng': lng,
      'location_accuracy_m': locationAccuracy,
      'created_at': createdAt.toIso8601String(),
    };
  }

  Map<String, dynamic> toLocalMap() {
    return {
      'id': id,
      'name': name,
      'lat': lat,
      'lng': lng,
      'location_accuracy_m': locationAccuracy,
      'created_at': createdAt.toIso8601String(),
      'sync_status': syncStatus.name,
    };
  }

  factory Client.fromSupabaseMap(Map<String, dynamic> map) {
    return Client(
      id: map['id'].toString(),
      name: map['name'] as String,
      lat: (map['lat'] as num?)?.toDouble(),
      lng: (map['lng'] as num?)?.toDouble(),
      locationAccuracy: (map['location_accuracy_m'] as num?)?.toDouble(),
      createdAt: DateTime.parse(map['created_at'] as String),
      syncStatus: SyncStatus.synced,
    );
  }

  factory Client.fromLocalMap(Map<String, dynamic> map) {
    return Client(
      id: map['id'] as String,
      name: map['name'] as String,
      lat: (map['lat'] as num?)?.toDouble(),
      lng: (map['lng'] as num?)?.toDouble(),
      locationAccuracy: (map['location_accuracy_m'] as num?)?.toDouble(),
      createdAt: DateTime.parse(map['created_at'] as String),
      syncStatus: SyncStatus.values.firstWhere(
        (status) => status.name == map['sync_status'],
        orElse: () => SyncStatus.pending,
      ),
    );
  }

  factory Client.fromMap(Map<String, dynamic> map) {
    final syncedFlag = map['is_synced'] as int?;
    final statusStr = map['sync_status'] as String?;
    final resolvedStatus = statusStr != null
        ? SyncStatus.values.firstWhere(
            (s) => s.name == statusStr,
            orElse: () => SyncStatus.pending,
          )
        : (syncedFlag == 0 ? SyncStatus.pending : SyncStatus.synced);

    return Client(
      id: map['id'].toString(),
      name: map['name'] as String,
      lat: (map['lat'] as num?)?.toDouble(),
      lng: (map['lng'] as num?)?.toDouble(),
      locationAccuracy: (map['location_accuracy_m'] as num?)?.toDouble(),
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'] as String)
          : DateTime.now(),
      syncStatus: resolvedStatus,
      isSynced: syncedFlag ?? (resolvedStatus == SyncStatus.synced ? 1 : 0),
    );
  }

  Map<String, dynamic> toMap({bool includeSyncStatus = false}) {
    final map = <String, dynamic>{
      'id': id,
      'name': name,
      'lat': lat,
      'lng': lng,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
    if (includeSyncStatus) {
      map['is_synced'] = isSynced;
    }
    return map;
  }

  @override
  // ignore: hash_and_equals
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is String) return name == other || id == other;
    return other is Client && other.id == id && other.name == name;
  }

  @override
  String toString() {
    return 'Client(id: $id, name: $name, lat: $lat, lng: $lng, createdAt: $createdAt, syncStatus: ${syncStatus.name})';
  }
}
