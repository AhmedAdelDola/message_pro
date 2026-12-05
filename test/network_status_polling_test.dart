import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/core/network/websocket_client.dart';
import 'package:message_pro/core/services/network_status_service.dart';
import 'package:message_pro/core/storage/secure_storage_service.dart';

class ControlledNetworkStatusService extends NetworkStatusService {
  ControlledNetworkStatusService()
    : super(ws: ActionCableClient(), storage: SecureStorageService());

  final Completer<void> firstProbe = Completer<void>();
  int probeCount = 0;
  int activeProbes = 0;
  int maxActiveProbes = 0;

  @override
  Future<bool> hasInternetAccess() async {
    probeCount++;
    activeProbes++;
    if (activeProbes > maxActiveProbes) maxActiveProbes = activeProbes;
    if (probeCount == 1) await firstProbe.future;
    activeProbes--;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('overlapping API errors coalesce reachability checks', () async {
    final service = ControlledNetworkStatusService();
    service.start();
    addTearDown(service.dispose);

    service.reportConnectionError();
    await Future<void>.delayed(Duration.zero);
    service.reportConnectionError();
    await Future<void>.delayed(Duration.zero);
    expect(service.probeCount, 1);

    service.firstProbe.complete();
    for (var i = 0; i < 10 && service.probeCount < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }

    expect(service.probeCount, 2);
    expect(service.maxActiveProbes, 1);
  });
}
