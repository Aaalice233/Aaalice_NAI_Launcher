import 'dart:convert';

import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/review/review_section.dart';

/// Holds the records of one adapter in memory, reviewed the way it declares.
class StoredRecords extends ValidatingCloudSyncDataAdapter
    implements CloudSyncReviewableAdapter {
  StoredRecords(this.id, this.reviewSections);

  @override
  final String id;
  @override
  final List<ReviewSection> reviewSections;
  final Map<String, PortableSyncRecord> records = {};
  void Function()? beforeExport;

  @override
  Set<String> get allowedKinds => {
    for (final record in records.values) record.kind,
  };

  void put(
    String recordId,
    String kind,
    Map<String, Object?> data, {
    String? content,
    String? path,
  }) => records[recordId] = PortableSyncRecord(
    adapterId: id,
    id: recordId,
    kind: kind,
    data: data,
    resource: content == null
        ? null
        : PortableSyncResource(
            relativePath: path ?? 'content/$recordId'.replaceAll(':', '_'),
            length: utf8.encode(content).length,
            openRead: () => Stream.value(utf8.encode(content)),
          ),
  );

  void remove(String recordId) => records.remove(recordId);

  @override
  Stream<PortableSyncRecord> exportRecords() {
    beforeExport?.call();
    return Stream.fromIterable(records.values.toList());
  }

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {}

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    for (final record in records) {
      if (record.deleted) {
        this.records.remove(record.id);
      } else {
        this.records[record.id] = record;
      }
    }
  }
}
