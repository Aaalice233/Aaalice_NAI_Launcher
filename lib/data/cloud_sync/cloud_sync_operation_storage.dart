import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../core/cloud_sync/data_source.dart';
import '../../core/cloud_sync/models.dart';
import '../../core/cloud_sync/operation.dart';
import 'verified_blob_store.dart';

typedef CloudSyncStoredSnapshot = ({String? id, CloudSyncSnapshotData data});

final class CloudSyncBlobDescriptor {
  const CloudSyncBlobDescriptor({required this.sha256, required this.length});

  final String sha256;
  final int length;
}

class CloudSyncOperationStorage {
  CloudSyncOperationStorage(this.root, this.blobs, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Directory root;
  final VerifiedBlobStore blobs;
  final DateTime Function() _now;
  final Random _random = Random.secure();
  final Object _mutationZoneKey = Object();
  Future<void> _mutationTail = Future<void>.value();

  /// Generations by path, as each operation has read them. They never change,
  /// and an operation needs the base several times.
  final Expando<Map<String, CloudSyncStoredSnapshot>> _readByOperation =
      Expando();

  static const _undoFolder = 'undo';

  Directory get base => Directory('${root.path}/base');
  Directory stage(String id) => Directory('${root.path}/staging/$id');
  Directory nextBase(String id) => Directory('${root.path}/next-base/$id');
  Directory recovery(String id) => Directory('${root.path}/recovery/$id');
  Directory baseRecovery(String id) =>
      Directory('${root.path}/base-recovery/$id');
  Directory undo(String id) => Directory('${root.path}/$_undoFolder/$id');
  Directory upload(String id) => Directory('${root.path}/upload/$id');

  Future<void> writeSnapshot(
    Directory directory,
    CloudSyncSnapshotData snapshot, {
    String? snapshotId,
  }) => writeSnapshots([(directory, (id: snapshotId, data: snapshot))]);

  /// Publishes [snapshots] in this order. They have most of their content in
  /// common, which is checked once before the first of them.
  Future<void> writeSnapshots(
    List<(Directory, CloudSyncStoredSnapshot)> snapshots,
  ) => _exclusiveMutation(() async {
    await _requireContent([
      for (final (_, snapshot) in snapshots) snapshot.data,
    ]);
    for (final (directory, snapshot) in snapshots) {
      await _writeSnapshot(directory, snapshot);
    }
  });

  Future<void> _requireContent(List<CloudSyncSnapshotData> snapshots) async {
    final payloads = <String, VerifiedBlobPayload>{};
    for (final snapshot in snapshots) {
      for (final record in snapshot.records.values) {
        final payload = record.payload;
        if (record.deleted == (payload != null)) {
          throw const CloudFormatException(
            'invalid persisted record object reference',
          );
        }
        if (payload == null) continue;
        if (payload is! VerifiedBlobPayload) {
          throw const CloudFormatException(
            'snapshot payload is not a verified blob handle',
          );
        }
        payloads[payload.sha256] = payload;
      }
    }
    await blobs.assertVerifiedHandles(payloads.values);
  }

  Future<void> _writeSnapshot(
    Directory directory,
    CloudSyncStoredSnapshot snapshot,
  ) async {
    final generation = _generationName();
    final generationDirectory = Directory(
      '${directory.path}/generations/$generation',
    );
    await generationDirectory.create(recursive: true);
    final records = snapshot.data.records.values.toList()
      ..sort((left, right) => left.id.compareTo(right.id));
    final indexBytes = utf8.encode(
      jsonEncode({
        'version': 2,
        'snapshotId': snapshot.id,
        'records': [
          for (final record in records)
            {
              'id': record.id,
              'kind': record.kind,
              'binary': record.binary,
              'deleted': record.deleted,
              'length': record.payload?.length,
              'sha256': record.payload?.sha256,
              'tombstoneIdentity': record.tombstoneIdentity,
            },
        ],
      }),
    );
    final indexDigest = sha256.convert(indexBytes).toString();
    await File(
      '${generationDirectory.path}/index.json',
    ).writeAsBytes(indexBytes, flush: true);
    // READY is the last write inside an immutable generation.
    await File(
      '${generationDirectory.path}/READY',
    ).writeAsString(indexDigest, flush: true);

    final refs = Directory('${directory.path}/refs');
    await refs.create(recursive: true);
    final reservation = await _reserveRef(refs);
    try {
      final handle = await reservation.file.open(
        mode: FileMode.writeOnlyAppend,
      );
      try {
        await handle.writeString(
          jsonEncode({
            'version': 1,
            'generation': generation,
            'indexSha256': indexDigest,
          }),
        );
        await handle.flush();
      } finally {
        await handle.close();
      }
      // The exclusive reservation gives every publisher a monotonic name.
      // Renaming the complete ref keeps publication atomic for readers.
      await reservation.file.rename('${refs.path}/${reservation.name}.ref');
    } catch (_) {
      if (await reservation.file.exists()) await reservation.file.delete();
      rethrow;
    }
  }

  Future<CloudSyncSnapshotData?> readSnapshot(Directory directory) async =>
      (await readStoredSnapshot(directory))?.data;

  Future<CloudSyncStoredSnapshot?> readStoredSnapshot(
    Directory directory,
  ) async {
    final selected = await _selectedGeneration(directory);
    if (selected == null) return null;
    final operation = OperationToken.current;
    if (operation == null) return _readGeneration(directory, selected);
    final known = _readByOperation[operation] ??= {};
    return known['${directory.path}/${selected.generation}'] ??=
        await _readGeneration(directory, selected);
  }

  /// The id that the snapshot in [directory] was saved with, even if some of
  /// its content is damaged. Null if the id itself cannot be read.
  Future<String?> readSnapshotId(Directory directory) async {
    try {
      final selected = await _selectedGeneration(directory);
      if (selected == null) return null;
      return (await _readIndex(directory, selected)).id;
    } on CloudFormatException {
      return null;
    }
  }

  /// Checks the description of a snapshot, but not the content it refers to.
  Future<({String? id, List<Map<String, dynamic>> records})> _readIndex(
    Directory directory,
    _SnapshotRef selected,
  ) async {
    final generation = '${directory.path}/generations/${selected.generation}';
    final index = await _readPublished(File('$generation/index.json'));
    final ready = await _readPublished(File('$generation/READY'));
    final digest = sha256.convert(index).toString();
    if (digest != selected.indexSha256 ||
        digest != utf8.decode(ready, allowMalformed: true).trim()) {
      throw const CloudDamagedLocalStateException(
        'snapshot index fingerprint mismatch',
      );
    }
    final raw = _decodeJsonBytes(index, 'invalid snapshot index');
    if (raw is! Map<String, dynamic> ||
        raw.keys.toSet().difference({
          'version',
          'snapshotId',
          'records',
        }).isNotEmpty ||
        raw.keys.length != 3 ||
        raw['version'] != 2 ||
        (raw['snapshotId'] != null && raw['snapshotId'] is! String) ||
        raw['records'] is! List) {
      throw const CloudFormatException('invalid snapshot index');
    }
    final records = <Map<String, dynamic>>[];
    for (final value in raw['records']! as List) {
      if (value is! Map<String, dynamic> || !_validRecordIndex(value)) {
        throw const CloudFormatException('invalid snapshot record index');
      }
      records.add(value);
    }
    return (id: raw['snapshotId'] as String?, records: records);
  }

  static Future<Uint8List> _readPublished(File file) async {
    if (!await file.exists()) {
      throw const CloudDamagedLocalStateException(
        'snapshot generation is not READY',
      );
    }
    return file.readAsBytes();
  }

  Future<CloudSyncStoredSnapshot> _readGeneration(
    Directory directory,
    _SnapshotRef selected,
  ) async {
    final (:id, records: index) = await _readIndex(directory, selected);
    final payloads = await blobs.openAll([
      for (final value in index)
        if (value case {
          'length': final int length,
          'sha256': final String sha256,
        })
          (length: length, sha256: sha256),
    ]);
    return (
      id: id,
      data: CloudSyncSnapshotData([
        for (final value in index)
          CloudSyncRecord(
            id: value['id']! as String,
            kind: value['kind']! as String,
            binary: value['binary']! as bool,
            deleted: value['deleted']! as bool,
            tombstoneIdentity: value['tombstoneIdentity'] as String?,
            payload: payloads[value['sha256']],
          ),
      ]),
    );
  }

  Future<void> deleteSnapshot(Directory directory) async {
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  Future<String> fingerprint(String operationId) async {
    final selected = await _selectedGeneration(stage(operationId));
    if (selected == null) {
      throw const CloudFormatException('staged target is not READY');
    }
    return selected.indexSha256;
  }

  /// Enumerates blob references reachable from each owner's latest published
  /// descriptor. Superseded generations are unreachable by readers.
  Stream<CloudSyncBlobDescriptor> descriptorRefs() async* {
    for (final owner in await _snapshotOwners()) {
      final selected = await _selectedGeneration(owner);
      if (selected == null) continue;
      yield* _descriptorRefs(owner, selected);
    }
  }

  /// Deletes only unreferenced immutable blobs older than [gracePeriod], then
  /// removes descriptor generations that readers can no longer select.
  /// Marking is fail-closed: malformed published state aborts before deletion.
  /// Only what an operation or preview left behind is deleted once it is
  /// damaged, because nothing can use it anymore.
  Future<int> collectUnreferencedBlobs({
    Duration gracePeriod = const Duration(days: 7),
  }) => _exclusiveMutation(
    () => _collectUnreferencedBlobs(gracePeriod: gracePeriod),
  );

  Future<int> _collectUnreferencedBlobs({required Duration gracePeriod}) async {
    final owners = await _snapshotOwners();
    final selected = <String, _SnapshotRef>{};
    final live = <String>{};
    for (final owner in [...owners]) {
      try {
        final ref = await _selectedGeneration(owner);
        if (ref == null) continue;
        await for (final descriptor in _descriptorRefs(owner, ref)) {
          live.add(descriptor.sha256);
        }
        selected[owner.path] = ref;
      } on CloudFormatException {
        if (owner.path == base.path) rethrow;
        // A preview is of no use without one of its snapshots.
        final useless = _previewOf(owner) ?? owner;
        if (await useless.exists()) await useless.delete(recursive: true);
        owners.removeWhere(
          (other) =>
              other.path == owner.path || p.isWithin(useless.path, other.path),
        );
      }
    }
    final deleted = await blobs.sweep(live, gracePeriod: gracePeriod);
    for (final owner in owners) {
      final ref = selected[owner.path];
      if (ref != null) await _pruneSupersededGenerations(owner, ref);
      await _pruneOrphanedState(owner, ref, gracePeriod);
    }
    return deleted;
  }

  Future<void> writeArtifact(
    String operationId,
    String name,
    List<int> bytes,
  ) async {
    _validateArtifactName(name);
    if (bytes.length > maxCloudObjectBytes) {
      throw const CloudFormatException('upload artifact is too large');
    }
    final directory = upload(operationId);
    await directory.create(recursive: true);
    final target = File('${directory.path}/$name');
    if (await target.exists()) {
      if (!_sameBytes(await target.readAsBytes(), bytes)) {
        throw const CloudFormatException('upload artifact is immutable');
      }
      return;
    }
    final temporary = File('${directory.path}/$name-${_nonce()}');
    await temporary.writeAsBytes(bytes, flush: true);
    try {
      await temporary.rename(target.path);
    } on FileSystemException {
      if (!await target.exists() ||
          !_sameBytes(await target.readAsBytes(), bytes)) {
        rethrow;
      }
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<List<int>?> readArtifact(String operationId, String name) async {
    _validateArtifactName(name);
    final file = File('${upload(operationId).path}/$name');
    if (!await file.exists()) return null;
    if (await file.length() > maxCloudObjectBytes) {
      throw const CloudFormatException('upload artifact is too large');
    }
    return file.readAsBytes();
  }

  Future<void> deleteOperation(String operationId) async {
    for (final directory in [
      stage(operationId),
      nextBase(operationId),
      recovery(operationId),
      baseRecovery(operationId),
      upload(operationId),
    ]) {
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  }

  /// The operations that have an [undo] folder. It outlives its operation for
  /// as long as something is left to clear up.
  Future<List<String>> undoIds() async {
    final folder = Directory('${root.path}/$_undoFolder');
    if (!await folder.exists()) return const [];
    return [
      await for (final entity in folder.list())
        if (entity is Directory) _fileName(entity.path),
    ];
  }

  /// Deletes what every operation left behind, apart from [undo].
  Future<void> deleteOperations() async {
    for (final directory in [
      ..._operationSnapshotRoots,
      Directory('${root.path}/upload'),
    ]) {
      if (await directory.exists()) await directory.delete(recursive: true);
    }
  }

  List<Directory> get _operationSnapshotRoots => [
    for (final name in const [
      'staging',
      'next-base',
      'recovery',
      'base-recovery',
    ])
      Directory('${root.path}/$name'),
  ];

  Directory get _previews => Directory('${root.path}/previews');

  Directory? _previewOf(Directory owner) =>
      p.isWithin(_previews.path, owner.path) ? owner.parent : null;

  Future<List<Directory>> _snapshotOwners() async {
    final owners = <Directory>[];
    if (await base.exists()) owners.add(base);
    for (final parent in _operationSnapshotRoots) {
      if (!await parent.exists()) continue;
      await for (final entity in parent.list()) {
        if (entity is Directory) owners.add(entity);
      }
    }
    final previewRoot = _previews;
    if (await previewRoot.exists()) {
      await for (final entity in previewRoot.list(recursive: true)) {
        if (entity is Directory &&
            _fileName(entity.path) == 'refs' &&
            entity.parent.path != previewRoot.path) {
          owners.add(entity.parent);
        }
      }
    }
    return owners;
  }

  Stream<CloudSyncBlobDescriptor> _descriptorRefs(
    Directory owner,
    _SnapshotRef selected,
  ) async* {
    for (final value in (await _readIndex(owner, selected)).records) {
      if (value case {
        'length': final int length,
        'sha256': final String sha256,
      }) {
        yield CloudSyncBlobDescriptor(sha256: sha256, length: length);
      }
    }
  }

  Future<void> _pruneSupersededGenerations(
    Directory owner,
    _SnapshotRef selected,
  ) async {
    final latest = await _selectedGeneration(owner);
    if (latest == null || latest.generation != selected.generation) return;
    final refs = Directory('${owner.path}/refs');
    await for (final entity in refs.list()) {
      if (entity is File &&
          entity.path.endsWith('.ref') &&
          !entity.path.endsWith('${selected.refName}.ref')) {
        await entity.delete();
      }
    }
    final generations = Directory('${owner.path}/generations');
    if (!await generations.exists()) return;
    await for (final entity in generations.list()) {
      if (entity is Directory &&
          _fileName(entity.path) != selected.generation) {
        await entity.delete(recursive: true);
      }
    }
  }

  Future<void> _pruneOrphanedState(
    Directory owner,
    _SnapshotRef? selected,
    Duration gracePeriod,
  ) async {
    final cutoff = _now().subtract(gracePeriod);
    final refs = Directory('${owner.path}/refs');
    if (await refs.exists()) {
      await for (final entity in refs.list()) {
        if (entity is! File || !entity.path.endsWith('.pending')) continue;
        if ((await entity.stat()).modified.toUtc().isBefore(cutoff)) {
          await entity.delete();
        }
      }
    }
    final generations = Directory('${owner.path}/generations');
    if (!await generations.exists()) return;
    await for (final entity in generations.list()) {
      if (entity is! Directory ||
          _fileName(entity.path) == selected?.generation) {
        continue;
      }
      if ((await entity.stat()).modified.toUtc().isBefore(cutoff)) {
        await entity.delete(recursive: true);
      }
    }
  }

  Future<_SnapshotRef?> _selectedGeneration(Directory directory) async {
    final refs = Directory('${directory.path}/refs');
    if (!await refs.exists()) return null;
    final files = await refs
        .list()
        .where((entity) => entity is File && entity.path.endsWith('.ref'))
        .cast<File>()
        .toList();
    if (files.isEmpty) return null;
    files.sort((left, right) => right.path.compareTo(left.path));
    final selected = await _decodeRef(files.first);
    return _SnapshotRef(
      generation: selected.generation,
      indexSha256: selected.indexSha256,
      refName: _fileName(
        files.first.path,
      ).substring(0, _fileName(files.first.path).length - '.ref'.length),
    );
  }

  Future<_SnapshotRef> _decodeRef(File file) async {
    final Object? raw;
    try {
      raw = jsonDecode(utf8.decode(await file.readAsBytes()));
    } on FormatException {
      throw const CloudDamagedLocalStateException('invalid snapshot ref');
    }
    if (raw is! Map<String, dynamic> ||
        raw.keys.toSet().difference({
          'version',
          'generation',
          'indexSha256',
        }).isNotEmpty ||
        raw.length != 3 ||
        raw['version'] != 1 ||
        raw['generation'] is! String ||
        !RegExp(
          r'^\d{20}-[0-9a-f]{8}$',
        ).hasMatch(raw['generation']! as String) ||
        raw['indexSha256'] is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(raw['indexSha256']! as String)) {
      throw const CloudFormatException('invalid snapshot ref');
    }
    return _SnapshotRef(
      generation: raw['generation']! as String,
      indexSha256: raw['indexSha256']! as String,
    );
  }

  bool _validRecordIndex(Map<String, dynamic> value) =>
      value.keys.toSet().difference({
        'id',
        'kind',
        'binary',
        'deleted',
        'length',
        'sha256',
        'tombstoneIdentity',
      }).isEmpty &&
      value.keys.length == 7 &&
      value['id'] is String &&
      value['kind'] is String &&
      value['binary'] is bool &&
      value['deleted'] is bool &&
      (value['length'] == null || value['length'] is int) &&
      (value['sha256'] == null || value['sha256'] is String) &&
      (value['tombstoneIdentity'] == null ||
          value['tombstoneIdentity'] is String) &&
      ((value['length'] == null) == (value['sha256'] == null)) &&
      ((value['deleted']! as bool) == (value['length'] == null)) &&
      (value['length'] == null ||
          ((value['length']! as int) >= 0 &&
              (value['length']! as int) <= maxCloudRecordPayloadBytes)) &&
      (value['sha256'] == null ||
          RegExp(r'^[0-9a-f]{64}$').hasMatch(value['sha256']! as String)) &&
      ((value['deleted']! as bool) || value['tombstoneIdentity'] == null);

  Future<_RefReservation> _reserveRef(Directory refs) async {
    while (true) {
      var latestSequence = -1;
      await for (final entity in refs.list()) {
        if (entity is! File) continue;
        final match = RegExp(
          r'^(\d{20})(?:-[0-9a-f]{8})?\.(?:ref|pending)$',
        ).firstMatch(_fileName(entity.path));
        if (match == null) continue;
        final sequence = int.parse(match.group(1)!);
        if (sequence > latestSequence) latestSequence = sequence;
      }
      final wallSequence = _now().microsecondsSinceEpoch;
      final sequence = wallSequence > latestSequence
          ? wallSequence
          : latestSequence + 1;
      final sequenceName = sequence.toString().padLeft(20, '0');
      final file = File('${refs.path}/$sequenceName.pending');
      try {
        await file.create(exclusive: true);
        return _RefReservation(sequenceName, file);
      } on FileSystemException {
        // Another publisher reserved this sequence after our directory scan.
      }
    }
  }

  Future<T> runExclusiveMutation<T>(Future<T> Function() action) {
    if (identical(Zone.current[_mutationZoneKey], this)) {
      return action();
    }
    final previous = _mutationTail;
    final released = Completer<void>();
    _mutationTail = released.future;
    return () async {
      await previous;
      try {
        return await runZoned(action, zoneValues: {_mutationZoneKey: this});
      } finally {
        released.complete();
      }
    }();
  }

  Future<T> _exclusiveMutation<T>(Future<T> Function() action) =>
      runExclusiveMutation(action);

  String _generationName() =>
      '${_now().microsecondsSinceEpoch.toString().padLeft(20, '0')}-'
      '${_nonce()}';

  String _nonce() => _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0');

  bool _sameBytes(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  Object? _decodeJsonBytes(List<int> bytes, String message) {
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw CloudFormatException(message);
    }
  }

  String _fileName(String path) => path.replaceAll('\\', '/').split('/').last;

  void _validateArtifactName(String name) {
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$').hasMatch(name)) {
      throw const CloudFormatException('invalid upload artifact name');
    }
  }
}

final class _RefReservation {
  const _RefReservation(this.name, this.file);

  final String name;
  final File file;
}

final class _SnapshotRef {
  const _SnapshotRef({
    required this.generation,
    required this.indexSha256,
    this.refName = '',
  });

  final String generation;
  final String indexSha256;
  final String refName;
}
