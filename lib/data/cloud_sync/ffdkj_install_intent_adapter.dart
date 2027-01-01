import '../../core/cloud_sync/change_review.dart';
import '../../core/constants/storage_keys.dart';
import '../../core/storage/local_storage_service.dart';
import 'cloud_sync_data_adapter.dart';
import 'portable_sync_record.dart';
import 'review/review_section.dart';
import 'review/silent_review_section.dart';

typedef FfdkjConfirmation = Future<bool> Function();

/// Syncs only the user's installation intent, never tag.sqlite or metadata.
class FfdkjInstallIntentAdapter extends ValidatingCloudSyncDataAdapter
    implements CloudSyncReviewableAdapter, CloudSyncUndoNotesAdapter {
  FfdkjInstallIntentAdapter(this._storage, {required this.isInstalled});

  final LocalStorageService _storage;
  final bool Function() isInstalled;

  @override
  String get id => 'ffdkj-install-intent';

  @override
  Set<String> get allowedKinds => const {'intent'};

  // Installing asks for a confirmation of its own.
  @override
  List<ReviewSection> get reviewSections => const [
    SilentReviewSection(CloudSyncItemCategory.tagLibrary),
  ];

  @override
  Stream<PortableSyncRecord> exportRecords() async* {
    if (!isInstalled()) return;
    yield PortableSyncRecord(
      adapterId: id,
      id: 'install',
      kind: 'intent',
      data: const {'installed': true, 'requiresConfirmation': true},
    );
  }

  @override
  void validateRecord(PortableSyncRecord record) {
    if (record.deleted) {
      if (record.id != 'install' ||
          record.resource != null ||
          record.data.isNotEmpty) {
        throw const CloudSyncPreflightException(
          'Invalid ffdkj install-intent tombstone',
        );
      }
      return;
    }
    if (record.id != 'install' ||
        record.resource != null ||
        record.data['installed'] != true ||
        record.data['requiresConfirmation'] != true) {
      throw const CloudSyncPreflightException('Invalid ffdkj install intent');
    }
  }

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    if (!_asksToInstall(records)) return;
    await _storage.setSetting(StorageKeys.cloudSyncPendingFfdkjInstall, true);
  }

  @override
  Future<CloudSyncUndoNotes> takeUndoNotes(
    List<PortableSyncRecord> records,
  ) async => {
    if (_asksToInstall(records) && !_isPending)
      for (final record in records) record.id: const {},
  };

  @override
  Future<void> undo(
    List<PortableSyncRecord> records,
    CloudSyncUndoNotes? notes,
  ) async {
    if (records.every((record) => notes?[record.id] == null)) return;
    await _storage.deleteSetting(StorageKeys.cloudSyncPendingFfdkjInstall);
  }

  bool _asksToInstall(List<PortableSyncRecord> records) =>
      records.any((record) => !record.deleted) && !isInstalled();

  bool get _isPending =>
      _storage.getSetting<bool>(StorageKeys.cloudSyncPendingFfdkjInstall) ??
      false;
}
