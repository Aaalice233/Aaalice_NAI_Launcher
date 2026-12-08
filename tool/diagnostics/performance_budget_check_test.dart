/// Reproducible Local Performance & Memory Budget Gate (Wave 4).
///
/// ## Governance & Ownership
/// - **Baseline Owner**: Aaalice NAI Launcher Performance & Reliability Maintainers
/// - **Baseline Anchor**: Wave 0A (`641476733`) -> Wave 2 (`9120095e5`)
/// - **Reference Host**: Windows 11 x64, AMD Ryzen 9 9950X (16C/32T), 64 GiB RAM,
///   Flutter 3.47.5 / Dart VM JIT (`flutter test --no-pub`), SQLite 3.50.1.
/// - **Noise-Band Policy**: Each workload executes 1 cold trial + 4 warm trials.
///   Warm p50/p95, CV%, structural I/O/SQL/bytes-read invariants, and process RSS
///   deltas are emitted as stable JSON.
///
/// ## Execution Modes
/// 1. **Default Smoke Mode** (`ENFORCE_PERF_BUDGETS` unset):
///    Runs quickly and deterministically on any developer or shared CI host.
///    ALWAYS enforces hardware-independent algorithmic, bytes-read, SQL alias
///    over-hydration, cache-bound, and non-mutating fork invariants.
/// 2. **Strict Regression Gate** (`ENFORCE_PERF_BUDGETS=1`):
///    Intended for hardware-pinned CI or quiet local verification runs.
///    Enforces conservative warm p50 latency ceilings and process RSS delta
///    ceilings (calibrated with >= 3x headroom above Wave 2 reference host p50).
///
/// ## Fixture Specifications
/// - **W2 (SQLite Delimited & Tag Filter)**: 2,500 deterministic synthetic gallery
///   rows (`seed = 20261128`, 10 folders, 10% favorites, explicit tags + full
///   NovelAI metadata + FTS5) in temp-file WAL SQLite via single-WAL
///   `ConnectionPoolHolder` + `GalleryDataSource` + `GalleryFilterService`.
/// - **W3 (Bulk Selection Path Resolution)**: 10,000 tracked Windows paths × 500
///   mixed-case / slash-alias query paths (90% hits, 10% misses) via single-pass
///   `O(N + S)` `LocalGalleryQuery.resolveTrackedPaths`.
/// - **W4 (PNG Pre-/Post-IDAT & Opaque Chunk-Seeking)**: High-entropy 1024×768
///   (~2.4–3.1 MiB) synthetic PNGs testing pre-IDAT `tEXt`, post-IDAT `tEXt`,
///   and opaque RGB without `tRNS` via `ImageMetadataParserService.parseFromFile`.
/// - **W5 (Bundled Tag Catalog Autocomplete)**: Real read-only
///   `assets/databases/tag_catalog.db` (44.6 MiB, ~221k tags, ~71k aliases)
///   queried via `TagCatalogRepository.search` (`'1g'`, `'dress'`, `'a'`).
/// - **W6 (Pi Streaming JSONL Replay & Fork)**: 400-entry synthetic Pi session
///   JSONL file exercising bounded 1-line header read (`SessionJsonlLineStorage`),
///   full streaming replay (`JsonlSessionStorage`), and non-mutating branch fork.
///
/// ## Run Commands
/// ```powershell
/// # Smoke & structural invariant check (default)
/// flutter test --no-pub tool/diagnostics/performance_budget_check_test.dart
///
/// # Strict latency + RSS regression gate (quiet host / pinned hardware)
/// $env:ENFORCE_PERF_BUDGETS='1'; flutter test --no-pub --concurrency=1 tool/diagnostics/performance_budget_check_test.dart
/// ```
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/harness/session/session.dart';
import 'package:nai_launcher/core/agent/harness/session/session_jsonl.dart';
import 'package:nai_launcher/core/autocomplete/completion_models.dart';
import 'package:nai_launcher/core/autocomplete/tag_catalog_repository.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart'
    show MetadataStatus;
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_query.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_repository.dart';
import 'package:nai_launcher/data/services/metadata/image_metadata_container_codec.dart';
import 'package:nai_launcher/data/services/metadata/image_metadata_parser_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

bool get _enforceStrictBudgets {
  final raw = Platform.environment['ENFORCE_PERF_BUDGETS']?.trim().toLowerCase();
  return raw == '1' || raw == 'true' || raw == 'yes';
}

/// Conservative regression ceilings enforced when `ENFORCE_PERF_BUDGETS=1`.
abstract final class _PerfCeilings {
  // W2: 2,500-row WAL SQLite delimited & tag filters (warm p50 ms).
  static const double w2DelimitedPathsP50Ms = 40.0;
  static const double w2TagFilterPathsP50Ms = 40.0;
  static const double w2FilterServiceDelimitedP50Ms = 60.0;
  static const double w2FilterServiceTagsP50Ms = 60.0;
  static const double w2MaxRssDeltaMiB = 96.0;

  // W3: 10,000 tracked files × 500 selection paths single-pass O(N+S).
  static const double w3Resolve500P50Ms = 25.0;
  static const double w3MaxRssDeltaMiB = 48.0;

  // W4: 1024×768 high-entropy PNG chunk-seeking (no full-file IDAT read).
  static const int w4MaxChunkSeekBytesRead = 16 * 1024;
  static const double w4PreIdatP50Ms = 10.0;
  static const double w4PostIdatP50Ms = 15.0;
  static const double w4OpaqueRgbP50Ms = 15.0;
  static const double w4MaxRssDeltaMiB = 96.0;

  // W5: Real 44.6 MiB tag_catalog.db autocomplete (warm p50 ms).
  static const double w5ShortPrefixP50Ms = 20.0;
  static const double w5DressPrefixP50Ms = 30.0;
  static const double w5BroadSingleCharP50Ms = 120.0;
  static const double w5MaxRssDeltaMiB = 64.0;

  // W6: Pi 400-entry JSONL streaming replay & non-mutating fork.
  static const double w6HeaderBoundedP50Ms = 5.0;
  static const double w6StreamingReplayP50Ms = 120.0;
  static const double w6ForkBranchP50Ms = 120.0;
  static const double w6MaxRssDeltaMiB = 64.0;
}

class _TimingSummary {
  const _TimingSummary({
    required this.coldMs,
    required this.warmP50Ms,
    required this.warmP95Ms,
    required this.warmCvPct,
    required this.rssDeltaMiB,
    required this.maxRssMiB,
    this.extra = const {},
  });

  final double coldMs;
  final double warmP50Ms;
  final double warmP95Ms;
  final double warmCvPct;
  final double rssDeltaMiB;
  final double maxRssMiB;
  final Map<String, Object?> extra;

  Map<String, Object?> toJson() => {
    'coldMs': coldMs,
    'warmP50Ms': warmP50Ms,
    'warmP95Ms': warmP95Ms,
    'warmCvPct': warmCvPct,
    'rssDeltaMiB': rssDeltaMiB,
    'maxRssMiB': maxRssMiB,
    ...extra,
  };
}

_TimingSummary _summarize({
  required List<int> allUs,
  required int baselineRssBytes,
  Map<String, Object?> extra = const {},
}) {
  final coldUs = allUs.first;
  final warmUs = allUs.length > 1 ? allUs.sublist(1) : allUs;
  final sorted = [...warmUs]..sort();

  double pct(double q) {
    final idx = (sorted.length - 1) * q;
    final lo = idx.floor();
    final hi = idx.ceil();
    if (lo == hi) return sorted[lo].toDouble();
    return sorted[lo] + (sorted[hi] - sorted[lo]) * (idx - lo);
  }

  final mean = warmUs.reduce((a, b) => a + b) / warmUs.length;
  final variance =
      warmUs.map((v) => math.pow(v - mean, 2)).reduce((a, b) => a + b) /
      warmUs.length;
  final cvPct = mean > 0 ? (math.sqrt(variance) / mean) * 100.0 : 0.0;
  final rssDeltaBytes = ProcessInfo.currentRss - baselineRssBytes;

  return _TimingSummary(
    coldMs: _round3(coldUs / 1000.0),
    warmP50Ms: _round3(pct(0.50) / 1000.0),
    warmP95Ms: _round3(pct(0.95) / 1000.0),
    warmCvPct: double.parse(cvPct.toStringAsFixed(1)),
    rssDeltaMiB: double.parse((rssDeltaBytes / (1024 * 1024)).toStringAsFixed(2)),
    maxRssMiB: double.parse(
      (ProcessInfo.maxRss / (1024 * 1024)).toStringAsFixed(2),
    ),
    extra: extra,
  );
}

double _round3(double v) => double.parse(v.toStringAsFixed(3));

void _assertBudget({
  required String metric,
  required num actual,
  required num ceiling,
  required String unit,
}) {
  if (!_enforceStrictBudgets) return;
  expect(
    actual,
    lessThanOrEqualTo(ceiling),
    reason:
        'Strict performance budget exceeded for $metric: '
        '$actual $unit > ceiling $ceiling $unit (ENFORCE_PERF_BUDGETS=1)',
  );
}

Uint8List _insertPostIdatTextChunk(
  Uint8List originalPng,
  String keyword,
  String text,
) {
  final iendOffset = originalPng.length - 12;
  if (iendOffset < 8 ||
      originalPng[iendOffset + 4] != 0x49 ||
      originalPng[iendOffset + 5] != 0x45 ||
      originalPng[iendOffset + 6] != 0x4E ||
      originalPng[iendOffset + 7] != 0x44) {
    throw StateError('Expected valid PNG ending with IEND');
  }
  final keyBytes = latin1.encode(keyword);
  final valBytes = latin1.encode(text);
  final data = Uint8List(keyBytes.length + 1 + valBytes.length)
    ..setRange(0, keyBytes.length, keyBytes)
    ..[keyBytes.length] = 0
    ..setRange(keyBytes.length + 1, keyBytes.length + 1 + valBytes.length, valBytes);

  final typeBytes = ascii.encode('tEXt');
  final crcInput = Uint8List(4 + data.length)
    ..setRange(0, 4, typeBytes)
    ..setRange(4, 4 + data.length, data);
  final lenBytes = ByteData(4)..setUint32(0, data.length, Endian.big);
  final crcBytes = ByteData(4)..setUint32(0, _crc32(crcInput), Endian.big);

  return (BytesBuilder(copy: false)
        ..add(originalPng.sublist(0, iendOffset))
        ..add(lenBytes.buffer.asUint8List())
        ..add(typeBytes)
        ..add(data)
        ..add(crcBytes.buffer.asUint8List())
        ..add(originalPng.sublist(iendOffset)))
      .toBytes();
}

int _crc32(Uint8List bytes) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc ^= b;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xEDB88320 : crc >>> 1;
    }
  }
  return (~crc) & 0xFFFFFFFF;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final report = <String, Object?>{
    'schemaVersion': 1,
    'baselineOwner': 'Aaalice NAI Launcher Performance & Reliability Maintainers',
    'baselineAnchor': 'Wave 0A (641476733) -> Wave 2 (9120095e5)',
    'enforceStrictBudgets': _enforceStrictBudgets,
    'hostAssumptions': {
      'referenceHost': 'Windows 11 x64, AMD Ryzen 9 9950X 16C/32T, Dart VM JIT',
      'noiseBandPolicy': '1 cold + 4 warm trials; >=3x headroom on strict p50 ceilings',
    },
    'workloads': <String, Object?>{},
  };

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await AppLogger.initialize(isTestEnvironment: true);
    report['runtime'] = {
      'os': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'processors': Platform.numberOfProcessors,
      'dartVersion': Platform.version.split(' ').first,
      'initialRssMiB': double.parse(
        (ProcessInfo.currentRss / (1024 * 1024)).toStringAsFixed(2),
      ),
    };
  });

  tearDownAll(() {
    final encoded = const JsonEncoder.withIndent('  ').convert(report);
    final outPath = Platform.environment['PERF_BUDGET_REPORT_PATH'];
    if (outPath != null && outPath.isNotEmpty) {
      final outFile = File(outPath);
      outFile.parent.createSync(recursive: true);
      outFile.writeAsStringSync('$encoded\n');
    }
    // Machine-readable report for CI artifact & local trend inspection.
    // ignore: avoid_print
    print('=== PERF_BUDGET_REPORT_START ===\n$encoded\n=== PERF_BUDGET_REPORT_END ===');
  });

  test(
    'W2: SQLite delimited-text & tag-filter budgets (2,500 synthetic WAL rows)',
    () async {
      const rowCount = 2500;
      const trials = 5;
      final tempDir = await Directory.systemTemp.createTemp('perf_budget_w2_');
      final dbPath = p.join(tempDir.path, 'gallery_budget.db');

      if (ConnectionPoolHolder.isInitialized) {
        await ConnectionPoolHolder.dispose();
      }
      await ConnectionPoolHolder.initialize(dbPath: dbPath);
      final dataSource = GalleryDataSource();
      await dataSource.initialize();

      try {
        final rng = math.Random(20261128);
        const subjects = ['1girl', '2girls', '1boy', 'solo', 'multiple_girls'];
        const eyes = ['blue_eyes', 'red_eyes', 'green_eyes', 'amber_eyes'];
        const hair = ['long_hair', 'short_hair', 'silver_hair', 'black_hair'];
        const styles = [
          'masterpiece, best_quality',
          'cinematic_lighting, depth_of_field',
          'watercolor, soft_focus',
        ];
        final baseTime = DateTime.utc(2026, 1, 1);

        final records = <GalleryImageRecord>[];
        final allPaths = <String>[];
        for (var i = 0; i < rowCount; i++) {
          final name = 'nai_${i.toString().padLeft(5, '0')}.png';
          final filePath = p.join(
            tempDir.path,
            'folder_${(i % 10).toString().padLeft(2, '0')}',
            name,
          );
          allPaths.add(filePath);
          final ts = baseTime.add(Duration(minutes: i));
          records.add(
            GalleryImageRecord(
              filePath: filePath,
              fileName: name,
              fileSize: 1500000 + (i % 2000) * 256,
              width: 1024,
              height: 1024,
              aspectRatio: 1.0,
              modifiedAt: ts,
              createdAt: ts,
              indexedAt: ts,
              lastScannedAt: ts,
              dateYmd: 20260101 + (i % 28),
              resolutionKey: '1024x1024',
              metadataStatus: MetadataStatus.success,
              isFavorite: i % 10 == 0,
            ),
          );
        }

        final ids = await dataSource.batchUpsertImages(records, batchSize: 250);
        final metaEntries = <MapEntry<int, NaiImageMetadata>>[];
        for (var i = 0; i < ids.length; i++) {
          final prompt = [
            subjects[rng.nextInt(subjects.length)],
            eyes[rng.nextInt(eyes.length)],
            hair[rng.nextInt(hair.length)],
            styles[rng.nextInt(styles.length)],
            if (i % 11 == 0) 'sunset_sky',
          ].join(', ');
          metaEntries.add(
            MapEntry(
              ids[i],
              NaiImageMetadata(
                prompt: prompt,
                negativePrompt: 'lowres, bad_anatomy',
                seed: 100000 + i,
                steps: 28,
                scale: 5.5,
                width: 1024,
                height: 1024,
                sampler: 'k_euler_ancestral',
                model: 'nai-diffusion-4-5-full',
                software: 'NovelAI',
                version: '4.5',
              ),
            ),
          );
        }
        await dataSource.batchUpsertMetadata(metaEntries, batchSize: 250);
        // Attach explicit gallery tags to 10% of rows to exercise tag SQL pushdown.
        for (var i = 0; i < ids.length; i += 10) {
          await dataSource.setImageTags(ids[i], const ['portrait', 'fav_tag']);
        }

        final allFiles = [for (final path in allPaths) File(path)];
        final filterService = GalleryFilterService(
          dataSource,
          getRootPath: () async => tempDir.path,
        );
        final rssStart = ProcessInfo.currentRss;

        Future<_TimingSummary> benchAsync(
          Future<int> Function(int trial) body,
        ) async {
          final times = <int>[];
          var matches = 0;
          for (var t = 0; t < trials; t++) {
            dataSource.clearCache();
            filterService.clearCache();
            final sw = Stopwatch()..start();
            matches = await body(t);
            sw.stop();
            times.add(sw.elapsedMicroseconds);
          }
          return _summarize(
            allUs: times,
            baselineRssBytes: rssStart,
            extra: {'matchCount': matches},
          );
        }

        final w2DelimitedPaths = await benchAsync(
          (_) async => (await dataSource.searchFilePathsByDelimitedTextSegments(
            const ['1girl', 'blue eyes'],
            candidatePaths: allPaths,
          )).length,
        );
        final w2TagPaths = await benchAsync(
          (_) async => (await dataSource.filterFilePathsByTags(
            const ['portrait', 'fav_tag'],
            candidatePaths: allPaths,
          )).length,
        );
        final w2FilterDelimited = await benchAsync((t) async {
          final res = await filterService.applyFilters(
            allFiles,
            const FilterCriteria(searchQuery: '1girl, blue eyes'),
            operationId: 'w2_delim_$t',
            fileListGeneration: t,
          );
          return res.files.length;
        });
        final w2FilterTags = await benchAsync((t) async {
          final res = await filterService.applyFilters(
            allFiles,
            const FilterCriteria(selectedTags: ['portrait', 'fav_tag']),
            operationId: 'w2_tags_$t',
            fileListGeneration: t,
          );
          return res.files.length;
        });

        // Deterministic structural invariants (always enforced).
        expect(w2DelimitedPaths.extra['matchCount'], greaterThan(0));
        expect(
          w2FilterDelimited.extra['matchCount'],
          w2DelimitedPaths.extra['matchCount'],
          reason: 'GalleryFilterService must match SQL delimited path count',
        );
        expect(w2TagPaths.extra['matchCount'], rowCount ~/ 10);
        expect(
          w2FilterTags.extra['matchCount'],
          w2TagPaths.extra['matchCount'],
          reason: 'GalleryFilterService tag filter must match SQL tag pushdown',
        );

        // Strict latency + RSS ceilings (enforced when ENFORCE_PERF_BUDGETS=1).
        _assertBudget(
          metric: 'W2.delimitedPaths.warmP50',
          actual: w2DelimitedPaths.warmP50Ms,
          ceiling: _PerfCeilings.w2DelimitedPathsP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W2.tagFilterPaths.warmP50',
          actual: w2TagPaths.warmP50Ms,
          ceiling: _PerfCeilings.w2TagFilterPathsP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W2.filterServiceDelimited.warmP50',
          actual: w2FilterDelimited.warmP50Ms,
          ceiling: _PerfCeilings.w2FilterServiceDelimitedP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W2.filterServiceTags.warmP50',
          actual: w2FilterTags.warmP50Ms,
          ceiling: _PerfCeilings.w2FilterServiceTagsP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W2.rssDelta',
          actual: w2FilterTags.rssDeltaMiB,
          ceiling: _PerfCeilings.w2MaxRssDeltaMiB,
          unit: 'MiB',
        );

        (report['workloads'] as Map<String, Object?>)['W2_sqlite_filters'] = {
          'fixture': '$rowCount WAL rows, 10% explicit tags',
          'delimitedPaths': w2DelimitedPaths.toJson(),
          'tagFilterPaths': w2TagPaths.toJson(),
          'filterServiceDelimited': w2FilterDelimited.toJson(),
          'filterServiceTags': w2FilterTags.toJson(),
        };
      } finally {
        await dataSource.dispose();
        await ConnectionPoolHolder.dispose();
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'W3: Bulk selection path resolution 10,000 × 500 single-pass O(N+S) budget',
    () async {
      const totalFiles = 10000;
      const selectionCount = 500;
      const trials = 5;
      final tempDir = await Directory.systemTemp.createTemp('perf_budget_w3_');
      final dbPath = p.join(tempDir.path, 'dummy.db');
      if (ConnectionPoolHolder.isInitialized) {
        await ConnectionPoolHolder.dispose();
      }
      await ConnectionPoolHolder.initialize(dbPath: dbPath);
      final dataSource = GalleryDataSource();
      await dataSource.initialize();

      try {
        final query = LocalGalleryQuery(
          repository: LocalGalleryRepository(dataSource: dataSource),
          filterService: GalleryFilterService(
            dataSource,
            getRootPath: () async => tempDir.path,
          ),
        );
        final trackedFiles = List<File>.generate(
          totalFiles,
          (i) => File(
            'C:\\Gallery\\2026-11\\batch_${(i ~/ 500).toString().padLeft(2, '0')}\\img_${i.toString().padLeft(5, '0')}.png',
          ),
          growable: false,
        );
        query.replaceAll(trackedFiles);

        final rng = math.Random(20261128 + selectionCount);
        final selection = List<String>.generate(selectionCount, (k) {
          if (k % 10 == 9) {
            return 'c:/gallery/2026-11/missing/not_found_$k.png';
          }
          final raw = trackedFiles[rng.nextInt(totalFiles)].path;
          return k.isEven ? raw.replaceAll('\\', '/').toLowerCase() : raw;
        }, growable: false);

        final rssStart = ProcessInfo.currentRss;
        final times = <int>[];
        late List<String> resolved;
        for (var t = 0; t < trials; t++) {
          final sw = Stopwatch()..start();
          resolved = query.resolveTrackedPaths(selection);
          sw.stop();
          times.add(sw.elapsedMicroseconds);
        }

        // Structural invariants: exact length, canonical hit resolution & order.
        expect(resolved, hasLength(selectionCount));
        var canonicalHits = 0;
        for (var k = 0; k < selectionCount; k++) {
          if (k % 10 != 9 && resolved[k].startsWith(r'C:\Gallery\2026-11\')) {
            canonicalHits++;
          }
        }
        expect(canonicalHits, 450);

        final summary = _summarize(
          allUs: times,
          baselineRssBytes: rssStart,
          extra: {'trackedFiles': totalFiles, 'selectionSize': selectionCount},
        );
        _assertBudget(
          metric: 'W3.resolveTrackedPaths_10kx500.warmP50',
          actual: summary.warmP50Ms,
          ceiling: _PerfCeilings.w3Resolve500P50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W3.rssDelta',
          actual: summary.rssDeltaMiB,
          ceiling: _PerfCeilings.w3MaxRssDeltaMiB,
          unit: 'MiB',
        );

        (report['workloads'] as Map<String, Object?>)['W3_bulk_selection_10kx500'] =
            summary.toJson();
      } finally {
        await dataSource.dispose();
        await ConnectionPoolHolder.dispose();
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      }
    },
  );

  test(
    'W4: PNG pre-IDAT, post-IDAT & opaque RGB chunk-seeking bytes-read & latency budgets',
    () async {
      const width = 1024;
      const height = 768;
      const trials = 5;
      final tempDir = await Directory.systemTemp.createTemp('perf_budget_w4_');

      try {
        final rng = math.Random(20261128);
        final rgbaImg = img.Image(width: width, height: height, numChannels: 4);
        final rgbImg = img.Image(width: width, height: height, numChannels: 3);
        for (var y = 0; y < height; y++) {
          for (var x = 0; x < width; x++) {
            final v = rng.nextInt(1 << 24);
            final r = (v >> 16) & 0xFF;
            final g = (v >> 8) & 0xFF;
            final b = v & 0xFF;
            rgbaImg.setPixelRgba(x, y, r, g, b, 255);
            rgbImg.setPixelRgb(x, y, r, g, b);
          }
        }

        final rgbaBytes = Uint8List.fromList(img.encodePng(rgbaImg, level: 1));
        final opaqueRgbBytes = Uint8List.fromList(
          img.encodePng(rgbImg, level: 1),
        );
        final commentJson = jsonEncode({
          'prompt': '1girl, blue_eyes, silver_hair, masterpiece',
          'uc': 'lowres, bad_anatomy',
          'steps': 28,
          'sampler': 'k_euler_ancestral',
          'seed': 123456789,
          'scale': 5.5,
        });

        final preIdatBytes = ImageMetadataContainerCodec.embedTextChunkOnly(
          rgbaBytes,
          'Comment',
          commentJson,
        );
        final postIdatBytes = _insertPostIdatTextChunk(
          rgbaBytes,
          'Comment',
          commentJson,
        );

        final preFile = File(p.join(tempDir.path, 'pre_idat.png'))
          ..writeAsBytesSync(preIdatBytes, flush: true);
        final postFile = File(p.join(tempDir.path, 'post_idat.png'))
          ..writeAsBytesSync(postIdatBytes, flush: true);
        final opaqueFile = File(p.join(tempDir.path, 'opaque_rgb.png'))
          ..writeAsBytesSync(opaqueRgbBytes, flush: true);

        final parser = ImageMetadataParserService();
        final rssStart = ProcessInfo.currentRss;

        _TimingSummary benchPng(
          File file, {
          required bool expectSuccess,
          required String label,
        }) {
          final times = <int>[];
          var bytesRead = -1;
          for (var t = 0; t < trials; t++) {
            final sw = Stopwatch()..start();
            final res = parser.parseFromFile(file.path, useGradualRead: true);
            sw.stop();
            expect(res.success, expectSuccess, reason: label);
            bytesRead = res.bytesRead ?? -1;
            times.add(sw.elapsedMicroseconds);
          }
          final fileSize = file.lengthSync();
          // Hardware-independent I/O budget: chunk-seeking MUST skip IDAT payload!
          expect(
            bytesRead,
            greaterThan(0),
            reason: '$label must report positive bytesRead telemetry',
          );
          expect(
            bytesRead,
            lessThanOrEqualTo(_PerfCeilings.w4MaxChunkSeekBytesRead),
            reason: '$label read $bytesRead B (exceeded 16 KiB chunk-seek budget)',
          );
          expect(
            bytesRead,
            lessThan(fileSize ~/ 20),
            reason: '$label read $bytesRead B of $fileSize B (did not skip IDAT)',
          );
          return _summarize(
            allUs: times,
            baselineRssBytes: rssStart,
            extra: {'fileSizeBytes': fileSize, 'bytesRead': bytesRead},
          );
        }

        final preSummary = benchPng(
          preFile,
          expectSuccess: true,
          label: 'W4a.preIdat',
        );
        final postSummary = benchPng(
          postFile,
          expectSuccess: true,
          label: 'W4b.postIdat',
        );
        final opaqueSummary = benchPng(
          opaqueFile,
          expectSuccess: false,
          label: 'W4c.opaqueRgb',
        );

        _assertBudget(
          metric: 'W4a.preIdat.warmP50',
          actual: preSummary.warmP50Ms,
          ceiling: _PerfCeilings.w4PreIdatP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W4b.postIdat.warmP50',
          actual: postSummary.warmP50Ms,
          ceiling: _PerfCeilings.w4PostIdatP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W4c.opaqueRgb.warmP50',
          actual: opaqueSummary.warmP50Ms,
          ceiling: _PerfCeilings.w4OpaqueRgbP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W4.rssDelta',
          actual: opaqueSummary.rssDeltaMiB,
          ceiling: _PerfCeilings.w4MaxRssDeltaMiB,
          unit: 'MiB',
        );

        (report['workloads'] as Map<String, Object?>)['W4_png_chunk_seeking'] = {
          'fixture': '${width}x$height high-entropy synthetic PNGs',
          'preIdat': preSummary.toJson(),
          'postIdat': postSummary.toJson(),
          'opaqueRgbNoTrns': opaqueSummary.toJson(),
        };
      } finally {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'W5: Real bundled tag_catalog.db autocomplete & alias-hydration budget',
    () async {
      final dbFile = File('assets/databases/tag_catalog.db');
      if (!dbFile.existsSync() || dbFile.lengthSync() < 1024 * 1024) {
        markTestSkipped(
          'Real LFS payload assets/databases/tag_catalog.db is unavailable.',
        );
        return;
      }

      const trials = 5;
      final db = await databaseFactoryFfi.openDatabase(
        dbFile.absolute.path,
        options: OpenDatabaseOptions(readOnly: true),
      );
      final repo = TagCatalogRepository(database: db);

      try {
        final rssStart = ProcessInfo.currentRss;

        Future<_TimingSummary> benchQuery(
          String token, {
          required int limit,
          required int expectedHydrationCeiling,
        }) async {
          final times = <int>[];
          var resultCount = 0;
          var hydratedCount = 0;
          var candidateRows = 0;
          for (var t = 0; t < trials; t++) {
            final sw = Stopwatch()..start();
            final results = await repo.search(
              CompletionQuery(
                fullText: token,
                cursorPosition: token.length,
                token: token,
                replacementRange: TextReplacementRange(
                  start: 0,
                  end: token.length,
                ),
                existingTags: const {},
                limit: limit,
                locale: 'en',
              ),
            );
            sw.stop();
            times.add(sw.elapsedMicroseconds);
            resultCount = results.length;
            // ignore: invalid_use_of_visible_for_testing_member
            hydratedCount = repo.debugLastAliasHydratedCount;
            // ignore: invalid_use_of_visible_for_testing_member
            candidateRows = repo.debugLastCandidateRowCount;
          }

          // Hardware-independent SQL budget: sort/truncate BEFORE alias hydration!
          expect(resultCount, greaterThan(0), reason: 'No matches for "$token"');
          expect(
            hydratedCount,
            lessThanOrEqualTo(expectedHydrationCeiling),
            reason:
                'Over-hydration regression for "$token": hydrated $hydratedCount '
                'alias IDs > limit $expectedHydrationCeiling',
          );

          return _summarize(
            allUs: times,
            baselineRssBytes: rssStart,
            extra: {
              'resultCount': resultCount,
              'candidateRows': candidateRows,
              'aliasHydratedIds': hydratedCount,
            },
          );
        }

        final q1g = await benchQuery(
          '1g',
          limit: 50,
          expectedHydrationCeiling: 50,
        );
        final qDress = await benchQuery(
          'dress',
          limit: 50,
          expectedHydrationCeiling: 50,
        );
        final qBroadA = await benchQuery(
          'a',
          limit: CompletionResultLimits.all,
          expectedHydrationCeiling: CompletionResultLimits.oneCharacter,
        );

        _assertBudget(
          metric: 'W5.query_1g.warmP50',
          actual: q1g.warmP50Ms,
          ceiling: _PerfCeilings.w5ShortPrefixP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W5.query_dress.warmP50',
          actual: qDress.warmP50Ms,
          ceiling: _PerfCeilings.w5DressPrefixP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W5.query_a.warmP50',
          actual: qBroadA.warmP50Ms,
          ceiling: _PerfCeilings.w5BroadSingleCharP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W5.rssDelta',
          actual: qBroadA.rssDeltaMiB,
          ceiling: _PerfCeilings.w5MaxRssDeltaMiB,
          unit: 'MiB',
        );

        (report['workloads'] as Map<String, Object?>)['W5_tag_catalog_autocomplete'] = {
          'fixture': 'assets/databases/tag_catalog.db (${dbFile.lengthSync()} B)',
          'query_1g': q1g.toJson(),
          'query_dress': qDress.toJson(),
          'query_a': qBroadA.toJson(),
        };
      } finally {
        await db.close();
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'W6: Pi JSONL bounded header read, streaming replay & non-mutating fork budgets',
    () async {
      const entryCount = 400;
      const trials = 5;
      final tempDir = await Directory.systemTemp.createTemp('perf_budget_pi_');

      try {
        final sessionFile = File(p.join(tempDir.path, 'session_400.jsonl'));
        const sourceMeta = SessionMetadata(
          id: 'perf-session-src',
          createdAt: 1700000000000,
        );
        final writer = await JsonlSessionStorage.create(
          sessionFile.path,
          sourceMeta,
        );
        await writer.setName('Performance Budget Session');

        for (var i = 0; i < entryCount; i++) {
          final isUser = i.isEven;
          final message = isUser
              ? UserMessage.text(
                  'User turn #$i: refine composition and lighting prompt details.',
                  timestamp: 1700000000000 + i * 1000,
                )
              : AssistantMessage(
                  content: [
                    AssistantTextContent(
                      'Assistant turn #$i: suggested prompt update with balanced framing and clear highlights.',
                    ),
                  ],
                  stopReason: StopReason.stop,
                  timestamp: 1700000000000 + i * 1000,
                );
          await writer.appendEntry(
            MessageEntry(id: 'entry_$i', message: message),
            'main',
          );
          if (i % 50 == 0) {
            await writer.setLabel('entry_$i', 'checkpoint_$i');
          }
        }

        final sourceBytes = sessionFile.lengthSync();
        final expectedSourceSeqs = (await writer.findEntries(
          const EntryQuery(order: EntryOrder.oldestFirst),
        )).map((e) => (e.id, e.seq)).toList(growable: false);
        expect(expectedSourceSeqs, hasLength(entryCount));

        final rssStart = ProcessInfo.currentRss;

        // 1. Bounded header-only read (must return strictly 1 line).
        final headerTimes = <int>[];
        for (var t = 0; t < trials; t++) {
          final sw = Stopwatch()..start();
          final lines = SessionJsonlLineStorage(
            sessionFile,
          ).readCompleteLinesSync(maxLines: 1);
          sw.stop();
          expect(lines, hasLength(1));
          headerTimes.add(sw.elapsedMicroseconds);
        }
        final headerSummary = _summarize(
          allUs: headerTimes,
          baselineRssBytes: rssStart,
          extra: {'sessionFileBytes': sourceBytes, 'linesRead': 1},
        );

        // 2. Full streaming replay.
        final replayTimes = <int>[];
        late JsonlSessionStorage lastReplayed;
        for (var t = 0; t < trials; t++) {
          final sw = Stopwatch()..start();
          lastReplayed = JsonlSessionStorage(sessionFile, sourceMeta);
          sw.stop();
          final entries = await lastReplayed.findEntries();
          expect(entries, hasLength(entryCount));
          replayTimes.add(sw.elapsedMicroseconds);
        }
        final replaySummary = _summarize(
          allUs: replayTimes,
          baselineRssBytes: rssStart,
          extra: {'replayedEntries': entryCount},
        );

        // 3. Non-mutating branch fork (must NOT mutate source entry seqs!).
        final forkTimes = <int>[];
        for (var t = 0; t < trials; t++) {
          final forkFile = File(p.join(tempDir.path, 'fork_$t.jsonl'));
          final forkMeta = SessionMetadata(
            id: 'perf-session-fork-$t',
            createdAt: 1700001000000 + t,
            parentSessionId: sourceMeta.id,
          );
          final sw = Stopwatch()..start();
          final forked = await lastReplayed.fork(
            forkFile.path,
            forkMeta,
            const ForkOptions(scope: 'branch'),
          );
          sw.stop();
          forkTimes.add(sw.elapsedMicroseconds);

          final forkedEntries = await forked.findEntries(
            const EntryQuery(order: EntryOrder.oldestFirst),
          );
          expect(forkedEntries, hasLength(entryCount));
          // Verify forked file replays cleanly from disk.
          final replayedFork = JsonlSessionStorage(forkFile, forkMeta);
          expect(await replayedFork.findEntries(), hasLength(entryCount));
        }
        // Source seqs must remain bit-for-bit unchanged after all forks!
        final afterForkSeqs = (await lastReplayed.findEntries(
          const EntryQuery(order: EntryOrder.oldestFirst),
        )).map((e) => (e.id, e.seq)).toList(growable: false);
        expect(
          afterForkSeqs,
          expectedSourceSeqs,
          reason: 'fork() mutated source SessionState entry sequences!',
        );

        final forkSummary = _summarize(
          allUs: forkTimes,
          baselineRssBytes: rssStart,
          extra: {'forkedEntries': entryCount},
        );

        _assertBudget(
          metric: 'W6.piHeaderBounded.warmP50',
          actual: headerSummary.warmP50Ms,
          ceiling: _PerfCeilings.w6HeaderBoundedP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W6.piStreamingReplay.warmP50',
          actual: replaySummary.warmP50Ms,
          ceiling: _PerfCeilings.w6StreamingReplayP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W6.piForkBranch.warmP50',
          actual: forkSummary.warmP50Ms,
          ceiling: _PerfCeilings.w6ForkBranchP50Ms,
          unit: 'ms',
        );
        _assertBudget(
          metric: 'W6.rssDelta',
          actual: forkSummary.rssDeltaMiB,
          ceiling: _PerfCeilings.w6MaxRssDeltaMiB,
          unit: 'MiB',
        );

        (report['workloads'] as Map<String, Object?>)['W6_pi_streaming_replay_and_fork'] = {
          'fixture': '$entryCount entries JSONL ($sourceBytes B)',
          'boundedHeaderRead': headerSummary.toJson(),
          'streamingReplay': replaySummary.toJson(),
          'nonMutatingFork': forkSummary.toJson(),
        };
      } finally {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
