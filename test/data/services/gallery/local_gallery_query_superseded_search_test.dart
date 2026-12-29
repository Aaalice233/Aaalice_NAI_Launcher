import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_query.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_repository.dart';

typedef _PendingSearch = ({
  String text,
  bool Function() isCancelled,
  Completer<List<int>> ids,
});

void main() {
  setUpAll(() => AppLogger.initialize(isTestEnvironment: true));

  late _PendingSearchDataSource dataSource;
  late LocalGalleryQuery query;

  setUp(() {
    dataSource = _PendingSearchDataSource();
    query = LocalGalleryQuery(
      repository: LocalGalleryRepository(dataSource: dataSource),
      filterService: GalleryFilterService(dataSource),
    )..replaceAll([File('/gallery/1.png'), File('/gallery/2.png')]);
  });

  for (final (superseded, latest) in [
    ('kim', 'kimono'),
    ('silver hair, s', 'silver hair, sitting'),
  ]) {
    test('typing on cancels the search for "$superseded"', () async {
      final first = query.applyFilter(FilterCriteria(searchQuery: superseded));
      await pumpEventQueue();
      final second = query.applyFilter(FilterCriteria(searchQuery: latest));
      await pumpEventQueue();

      final [old, current] = dataSource.searches;
      expect(old.isCancelled(), isTrue);
      expect(current.isCancelled(), isFalse);

      old.ids.complete([1]);
      current.ids.complete([2]);
      await Future.wait([first, second]);

      expect(dataSource.lookedUpIds, [
        [2],
      ]);
      expect(query.effectiveFiles.map((file) => file.path), ['/gallery/2.png']);
    });
  }

  test('clearing the search cancels it', () async {
    final pending = query.applyFilter(
      const FilterCriteria(searchQuery: 'kimono'),
    );
    await pumpEventQueue();
    await query.applyFilter(const FilterCriteria());

    final search = dataSource.searches.single;
    expect(search.isCancelled(), isTrue);

    search.ids.complete([1]);
    await pending;
    expect(query.effectiveFiles, hasLength(2));
  });
}

/// 搜索停在原地，由用例决定何时返回哪些图片 id。
class _PendingSearchDataSource extends Fake implements GalleryDataSource {
  final searches = <_PendingSearch>[];
  final lookedUpIds = <List<int>>[];

  @override
  int get dataRevision => 0;

  Future<List<int>> _search(String text, bool Function()? isCancelled) {
    final ids = Completer<List<int>>();
    searches.add((text: text, isCancelled: isCancelled!, ids: ids));
    return ids.future;
  }

  @override
  Future<List<int>> advancedSearch({
    String? textQuery,
    DateTime? dateStart,
    DateTime? dateEnd,
    bool favoritesOnly = false,
    int? minWidth,
    int? minHeight,
    int? maxWidth,
    int? maxHeight,
    int? minFileSize,
    int? maxFileSize,
    List<String>? metadataStatuses,
    String? model,
    String? sampler,
    int? minSteps,
    int? maxSteps,
    double? minCfgScale,
    double? maxCfgScale,
    String? resolution,
    int limit = 100,
    bool Function()? isCancelled,
  }) => _search(textQuery!, isCancelled);

  @override
  Future<List<int>> searchByDelimitedTextSegments(
    List<String> segments, {
    int limit = 100,
    List<String>? candidatePaths,
    bool Function()? isCancelled,
  }) => _search(segments.join(','), isCancelled);

  @override
  Future<List<String>> getFilePathsByIds(Iterable<int> ids) async {
    lookedUpIds.add([...ids]);
    return [for (final id in ids) '/gallery/$id.png'];
  }
}
