import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/client.dart';

class QueueRepository {
  final SupabaseClient? _supabase;

  QueueRepository([SupabaseClient? supabase])
      : _supabase = supabase ?? _tryGetSupabaseClient();

  static SupabaseClient? _tryGetSupabaseClient() {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  Future<List<Client>> fetchPage({
    required int offset,
    required int limit,
  }) async {
    final supabase = _supabase;
    if (supabase == null) return [];

    final response = await supabase
        .from('clients')
        .select()
        .order('created_at', ascending: true)
        .range(offset, offset + limit - 1);

    final rows = List<Map<String, dynamic>>.from(response as List);
    return rows.map(Client.fromSupabaseMap).toList();
  }

  Future<void> registerOnServer(Client client) async {
    final supabase = _supabase;
    if (supabase == null) return;

    final payload = Map<String, dynamic>.from(client.toSupabaseMap());
    try {
      await supabase.from('clients').upsert(payload);
    } catch (_) {
      payload.remove('location_accuracy_m');
      await supabase.from('clients').upsert(payload);
    }
  }

  Future<void> deleteClient(String id) async {
    final supabase = _supabase;
    if (supabase == null) return;

    await supabase.from('clients').delete().match({'id': id});
  }
}
