import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_review_selection_provider.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_ui_provider.dart';

import '../screens/cloud_sync/cloud_sync_review_samples.dart';

class _State extends Notifier<CloudSyncUiState> {
  @override
  CloudSyncUiState build() => const CloudSyncUiState();

  void show(CloudSyncUiState next) => state = next;
}

final _state = NotifierProvider<_State, CloudSyncUiState>(_State.new);

void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        cloudSyncUiStateProvider.overrideWith((ref) => ref.watch(_state)),
      ],
    );
    container.listen(cloudSyncReviewSelectionProvider, (_, _) {});
  });
  tearDown(() => container.dispose());

  Set<String> selection() => container.read(cloudSyncReviewSelectionProvider);
  CloudSyncReviewSelection choice() =>
      container.read(cloudSyncReviewSelectionProvider.notifier);
  void show(CloudSyncUiState state) =>
      container.read(_state.notifier).show(state);

  test('a pull starts with what only the cloud changed', () {
    show(
      CloudSyncUiState(
        pendingPreview: CloudSyncPreviewView.items(reviewSamples),
      ),
    );

    expect(selection(), {
      'light',
      'link',
      'folder',
      'dress',
      'order',
      'watermark',
    });
    expect(choice().isDefault, isTrue);
  });

  test('a restore also brings back what was deleted here', () {
    show(
      CloudSyncUiState(
        pendingPreview: CloudSyncPreviewView.items(
          reviewSamples,
          snapshotId: 'old',
        ),
      ),
    );

    expect(selection(), containsAll(['light', 'back']));
    expect(selection(), isNot(contains('gone')));
    expect(selection(), isNot(contains('mine')));
  });

  test('the choice survives everything but another review', () {
    show(
      CloudSyncUiState(
        pendingPreview: CloudSyncPreviewView.items(reviewSamples),
      ),
    );
    choice().setSelected(['folder'], selected: false);
    choice().setSelected(['gone'], selected: true);
    const chosen = {'light', 'link', 'order', 'watermark', 'gone'};
    expect(selection(), chosen);
    expect(choice().isDefault, isFalse);

    show(
      container
          .read(_state)
          .copyWith(activityStatus: CloudSyncActivityStatus.syncing),
    );
    expect(selection(), chosen);

    choice().restoreDefaults();
    expect(selection(), hasLength(6));

    choice().setSelected(['gone'], selected: true);
    show(
      CloudSyncUiState(
        pendingPreview: CloudSyncPreviewView.items([...reviewSamples]),
      ),
    );
    expect(selection(), isNot(contains('gone')));

    show(const CloudSyncUiState());
    expect(selection(), isEmpty);
  });
}
