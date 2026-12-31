import 'dart:io';

import '../../core/cloud_sync/snapshot_layout.dart';
import 'best_effort_json_file.dart';

/// Keeps the last known [SnapshotLayout]. Without it the next upload is only
/// larger.
class SnapshotLayoutFile {
  SnapshotLayoutFile(File file)
    : _file = BestEffortJsonFile(file, 'snapshot layout');

  final BestEffortJsonFile _file;

  Future<SnapshotLayout?> read() => _file.read(SnapshotLayout.fromJson);

  Future<void> write(SnapshotLayout layout) => _file.write(layout.toJson());
}
