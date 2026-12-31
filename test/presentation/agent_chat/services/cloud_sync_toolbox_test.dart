import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/content_selection.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/presentation/agent_chat/services/cloud_sync_toolbox.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_flight_gate.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_ui_provider.dart';

final _refProvider = Provider<Ref>((ref) => ref);

final _stateHolderProvider =
    NotifierProvider<_TestCloudSyncStateNotifier, CloudSyncUiState>(
      _TestCloudSyncStateNotifier.new,
    );

void main() {
  test(
    'uploads local backup and returns post-push state without account metadata',
    () async {
      late _Harness harness;
      final port = _FakeCloudSyncPort(
        onPush: () async {
          harness.setState(
            harness.state.copyWith(
              remoteRevision: 'snap-after',
              lastSync: DateTime.utc(2026, 12, 23, 21, 0),
              contentSelection: const CloudSyncContentSelection(
                includePromptsAndTags: false,
                includeTagThumbnails: true,
                includeVibes: true,
              ),
            ),
          );
        },
      );
      harness = _Harness(
        port: port,
        initialState: CloudSyncUiState(
          connectionStatus: CloudSyncConnectionStatus.connected,
          backend: CloudSyncBackendKind.oneDrive,
          accountId: 'acc-secret-id',
          accountLabel: 'alice@example.com',
          deviceName: 'DESKTOP-SECRET',
          remoteRevision: 'snap-before',
          lastSync: DateTime.utc(2026, 1, 1),
          contentSelection: const CloudSyncContentSelection(
            includePromptsAndTags: true,
            includeTagThumbnails: true,
          ),
        ),
      );
      addTearDown(harness.dispose);

      final controller = AbortController();
      final result = await harness.tool.execute(
        'push-ok',
        const {},
        controller.signal,
      );
      controller.abort('after completion');

      expect(port.pushCalls, 1);
      expect(port.cancelCalls, 0);
      expect(result.isError, isFalse);
      expect(result.details, {
        'ok': true,
        'backend': 'oneDrive',
        'snapshot_id': 'snap-after',
        'last_sync': '2026-12-23T21:00:00.000Z',
        'content': {
          'settings': true,
          'prompts_and_tags': false,
          'tag_thumbnails': false,
          'online_gallery_settings': true,
          'online_gallery_favorites': true,
          'gallery_albums': true,
          'fixed_tag_usage': true,
          'agent_system_prompt': true,
          'skills': true,
          'vibes': true,
          'precise_references': false,
        },
      });
      final serialized = (result.content.single as ToolResultTextContent).text;
      expect(serialized, isNot(contains('acc-secret-id')));
      expect(serialized, isNot(contains('alice@example.com')));
      expect(serialized, isNot(contains('DESKTOP-SECRET')));
    },
  );

  test(
    'rejects invalid pre-flight states in order without calling pushNow',
    () async {
      const preview = CloudSyncPreviewView(changes: []);
      final cases = <({CloudSyncUiState state, String code, String? reason})>[
        (
          state: const CloudSyncUiState(
            connectionStatus: CloudSyncConnectionStatus.restoring,
            pendingPreview: preview,
            activityStatus: CloudSyncActivityStatus.syncing,
          ),
          code: 'cloud_sync_restoring',
          reason: null,
        ),
        (
          state: const CloudSyncUiState(
            connectionStatus: CloudSyncConnectionStatus.disconnected,
            pendingPreview: preview,
            error: 'backend.authentication',
          ),
          code: 'cloud_sync_not_connected',
          reason: 'backend.authentication',
        ),
        (
          state: const CloudSyncUiState(
            connectionStatus: CloudSyncConnectionStatus.disconnected,
          ),
          code: 'cloud_sync_not_connected',
          reason: null,
        ),
        (
          state: const CloudSyncUiState(
            connectionStatus: CloudSyncConnectionStatus.connected,
            pendingPreview: preview,
            activityStatus: CloudSyncActivityStatus.syncing,
          ),
          code: 'cloud_sync_preview_pending',
          reason: null,
        ),
        (
          state: const CloudSyncUiState(
            connectionStatus: CloudSyncConnectionStatus.connected,
            activityStatus: CloudSyncActivityStatus.syncing,
          ),
          code: 'cloud_sync_busy',
          reason: null,
        ),
      ];

      final port = _FakeCloudSyncPort();
      final harness = _Harness(port: port, initialState: cases.first.state);
      addTearDown(harness.dispose);

      for (final testCase in cases) {
        harness.setState(testCase.state);
        final result = await harness.tool.execute('preflight', const {});
        expect(result.isError, isTrue, reason: testCase.code);
        expect(result.details['code'], testCase.code);
        expect(result.details['reason'], testCase.reason);
      }
      expect(port.pushCalls, 0);
    },
  );

  test('maps push failures without leaking raw exception messages', () async {
    Object? failure;
    final port = _FakeCloudSyncPort(onPush: () async => throw failure!);
    final harness = _Harness(
      port: port,
      initialState: const CloudSyncUiState(
        connectionStatus: CloudSyncConnectionStatus.connected,
        backend: CloudSyncBackendKind.webDav,
      ),
    );
    addTearDown(harness.dispose);

    failure = const CloudSyncOperationInProgressException();
    final busy = await harness.tool.execute('busy', const {});
    expect(busy.isError, isTrue);
    expect(busy.details['code'], 'cloud_sync_busy');

    failure = const OperationCancelledException();
    final cancelled = await harness.tool.execute('cancelled', const {});
    expect(cancelled.isError, isTrue);
    expect(cancelled.details['code'], 'cloud_sync_cancelled');

    failure = const CloudBackendException(
      CloudBackendErrorKind.network,
      'PUT https://alice:secret@dav.private.invalid/backup failed',
    );
    final network = await harness.tool.execute('network', const {});
    expect(network.isError, isTrue);
    expect(network.details['code'], 'cloud_sync_failed');
    expect(network.details['reason'], 'backend.network');
    final serialized = (network.content.single as ToolResultTextContent).text;
    expect(serialized, isNot(contains('dav.private.invalid')));
    expect(serialized, isNot(contains('alice:secret')));
  });

  test(
    'abort signal cancels in-flight upload and returns cloud_sync_cancelled',
    () async {
      final started = Completer<void>();
      final upload = Completer<void>();
      final port = _FakeCloudSyncPort(
        onPush: () {
          started.complete();
          return upload.future;
        },
        onCancel: () async {
          if (!upload.isCompleted) {
            upload.completeError(const OperationCancelledException());
          }
        },
      );
      final harness = _Harness(
        port: port,
        initialState: const CloudSyncUiState(
          connectionStatus: CloudSyncConnectionStatus.connected,
          backend: CloudSyncBackendKind.github,
        ),
      );
      addTearDown(harness.dispose);

      final controller = AbortController();
      final pending = harness.tool.execute(
        'abort',
        const {},
        controller.signal,
      );
      await started.future;
      controller.abort('cancelled by caller');
      final result = await pending;

      expect(port.pushCalls, 1);
      expect(port.cancelCalls, 1);
      expect(result.isError, isTrue);
      expect(result.details['code'], 'cloud_sync_cancelled');
    },
  );
}

class _Harness {
  _Harness({
    required _FakeCloudSyncPort port,
    required CloudSyncUiState initialState,
  }) : container = ProviderContainer(
         overrides: [
           cloudSyncUiPortProvider.overrideWithValue(port),
           cloudSyncUiStateProvider.overrideWith(
             (ref) => ref.watch(_stateHolderProvider),
           ),
         ],
       ) {
    tool = CloudSyncToolbox(container.read(_refProvider)).tools().single;
    setState(initialState);
  }

  final ProviderContainer container;
  late final AgentTool tool;

  CloudSyncUiState get state => container.read(_stateHolderProvider);

  void setState(CloudSyncUiState next) {
    container.read(_stateHolderProvider.notifier).set(next);
  }

  void dispose() => container.dispose();
}

class _TestCloudSyncStateNotifier extends Notifier<CloudSyncUiState> {
  @override
  CloudSyncUiState build() => const CloudSyncUiState();

  void set(CloudSyncUiState next) => state = next;
}

class _FakeCloudSyncPort extends CloudSyncUiPortAdapter {
  _FakeCloudSyncPort({this.onPush, this.onCancel});

  final Future<void> Function()? onPush;
  final Future<void> Function()? onCancel;
  int pushCalls = 0;
  int cancelCalls = 0;

  @override
  Future<void> pushNow() {
    pushCalls += 1;
    return onPush == null ? Future<void>.value() : onPush!();
  }

  @override
  Future<void> cancel() {
    cancelCalls += 1;
    return onCancel == null ? Future<void>.value() : onCancel!();
  }
}
