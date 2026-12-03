import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:waiting_room_app/models/app_connectivity.dart';
import 'package:waiting_room_app/providers/connectivity_provider.dart';
import 'package:waiting_room_app/services/connectivity_service.dart';

class FakeConnectivityService extends Fake implements ConnectivityService {
  bool networkConnected = true;
  bool supabaseReachable = true;
  final StreamController<bool> controller = StreamController<bool>.broadcast();

  @override
  Future<bool> hasNetwork() async => networkConnected;

  @override
  Stream<bool> get networkChanges => controller.stream;

  @override
  Future<bool> isSupabaseAvailable() async => supabaseReachable;
}

void main() {
  test('ConnectivityProvider reports offline when device has no network',
      () async {
    final service = FakeConnectivityService()..networkConnected = false;
    final provider = ConnectivityProvider(service);

    await provider.initialize();

    expect(provider.status, AppConnectivity.offline);
    expect(provider.isOnline, isFalse);
    provider.dispose();
    await service.controller.close();
  });

  test('ConnectivityProvider reports online after debounce when backend works',
      () async {
    final service = FakeConnectivityService()
      ..networkConnected = true
      ..supabaseReachable = true;
    final provider = ConnectivityProvider(service);

    await provider.initialize();
    await Future<void>.delayed(const Duration(milliseconds: 800));

    expect(provider.status, AppConnectivity.online);
    expect(provider.isOnline, isTrue);
    provider.dispose();
    await service.controller.close();
  });

  test(
      'ConnectivityProvider reports backendUnavailable when network is up but Supabase fails',
      () async {
    final service = FakeConnectivityService()
      ..networkConnected = true
      ..supabaseReachable = false;
    final provider = ConnectivityProvider(service);

    await provider.initialize();
    await Future<void>.delayed(const Duration(milliseconds: 800));

    expect(provider.status, AppConnectivity.backendUnavailable);
    expect(provider.isOnline, isFalse);
    provider.dispose();
    await service.controller.close();
  });
}
