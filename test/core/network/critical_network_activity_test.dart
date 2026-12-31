import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/network/critical_network_activity.dart';

void main() {
  test('nested leases notify only on inactive-active boundaries', () {
    final coordinator = CriticalNetworkActivityCoordinator();
    expect(coordinator.isActive, isFalse);
    var notifications = 0;
    void listener() => notifications++;
    coordinator.addListener(listener);
    addTearDown(() => coordinator.removeListener(listener));

    final generation = coordinator.acquire(
      CriticalNetworkActivityType.imageGeneration,
    );
    final vibe = coordinator.acquire(CriticalNetworkActivityType.vibeEncoding);
    expect(coordinator.activeLeaseCount, 2);
    expect(notifications, 1);

    vibe.release();
    vibe.release();
    expect(coordinator.isActive, isTrue);
    expect(notifications, 1);

    generation.release();
    expect(coordinator.isActive, isFalse);
    expect(notifications, 2);
  });

  test('counts each end of activity once, however many leases it held', () {
    final coordinator = CriticalNetworkActivityCoordinator();
    final generation = coordinator.acquire(
      CriticalNetworkActivityType.imageGeneration,
    );
    final vibe = coordinator.acquire(CriticalNetworkActivityType.vibeEncoding);

    vibe.release();
    expect(coordinator.endedActivityCount, 0);
    generation.release();
    generation.release();
    expect(coordinator.endedActivityCount, 1);

    coordinator.acquire(CriticalNetworkActivityType.cloudUpscale).release();
    expect(coordinator.endedActivityCount, 2);
    expect(coordinator.endedBilledActivityCount, 2);
  });

  test('unbilled leases do not advance endedBilledActivityCount', () {
    final coordinator = CriticalNetworkActivityCoordinator();

    coordinator
        .acquire(CriticalNetworkActivityType.imageGeneration)
        .release(mayHaveBilled: false);
    expect(coordinator.endedActivityCount, 1);
    expect(coordinator.endedBilledActivityCount, 0);

    final unbilled = coordinator.acquire(
      CriticalNetworkActivityType.imageGeneration,
    );
    final billed = coordinator.acquire(
      CriticalNetworkActivityType.vibeEncoding,
    );
    unbilled.release(mayHaveBilled: false);
    billed.release(mayHaveBilled: true);
    expect(coordinator.endedActivityCount, 2);
    expect(coordinator.endedBilledActivityCount, 1);

    final first = coordinator.acquire(
      CriticalNetworkActivityType.imageGeneration,
    );
    final second = coordinator.acquire(
      CriticalNetworkActivityType.cloudUpscale,
    );
    first.release(mayHaveBilled: false);
    second.release(mayHaveBilled: false);
    expect(coordinator.endedActivityCount, 3);
    expect(coordinator.endedBilledActivityCount, 1);
  });
}
