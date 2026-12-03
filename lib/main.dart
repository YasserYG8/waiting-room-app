import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:waiting_room_app/providers/connectivity_provider.dart';
import 'package:waiting_room_app/providers/queue_provider.dart';
import 'package:waiting_room_app/repositories/queue_repository.dart';
import 'package:waiting_room_app/screens/queue_screen.dart';
import 'package:waiting_room_app/services/connectivity_service.dart';
import 'package:waiting_room_app/services/geolocation_service.dart';
import 'package:waiting_room_app/services/sync_service.dart';
import 'package:waiting_room_app/storage/local_queue_storage.dart';

typedef WaitingRoomScreen = QueueScreen;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await dotenv.load(fileName: ".env");

  final supabaseUrl = dotenv.env['SUPABASE_URL'] ?? dotenv.env['project_url']!;
  final supabaseAnonKey =
      dotenv.env['SUPABASE_ANON_KEY'] ?? dotenv.env['anon_public__key']!;

  await Supabase.initialize(
    url: supabaseUrl,
    // ignore: deprecated_member_use
    anonKey: supabaseAnonKey,
  );

  try {
    await Supabase.instance.client.auth.signInAnonymously();
  } catch (e) {
    debugPrint('Anonymous auth notice: $e');
  }

  final supabaseClient = Supabase.instance.client;
  final storage = LocalQueueStorage();
  final repository = QueueRepository(supabaseClient);
  final syncService = SyncService(storage, repository);
  final geoService = GeolocationService();
  final connectivityService = ConnectivityService(supabaseClient);
  final connectivityProvider = ConnectivityProvider(connectivityService);
  final queueProvider = QueueProvider(
    repository,
    geoService,
    storage,
    syncService,
  );

  connectivityProvider.addListener(() {
    if (connectivityProvider.isOnline) {
      unawaited(queueProvider.synchronizeLocalQueue());
    }
  });

  unawaited(connectivityProvider.initialize());
  unawaited(queueProvider.initializeQueue());

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ConnectivityProvider>.value(
          value: connectivityProvider,
        ),
        ChangeNotifierProvider<QueueProvider>.value(
          value: queueProvider,
        ),
      ],
      child: const WaitingRoomApp(),
    ),
  );
}

class WaitingRoomApp extends StatelessWidget {
  const WaitingRoomApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Waiting Room',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.indigo,
      ),
      home: const QueueScreen(),
    );
  }
}
