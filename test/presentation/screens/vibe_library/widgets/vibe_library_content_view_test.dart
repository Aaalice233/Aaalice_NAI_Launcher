import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_category.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_category_provider.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_provider.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_selection_provider.dart';
import 'package:nai_launcher/presentation/screens/vibe_library/widgets/vibe_card.dart';
import 'package:nai_launcher/presentation/screens/vibe_library/widgets/vibe_library_content_view.dart';

void main() {
  test('workspace 和网格共用同一个间距', () {
    expect(vibeLibraryGridSpacing, 16);
  });

  test('首屏网格缓存范围应收敛，避免额外预构建过多卡片', () {
    expect(computeVibeGridCacheExtent(200), 125);
    expect(computeVibeGridCacheExtent(160), 100);
  });

  test('Vibe 库与选择器共用 4:5 图像卡片比例', () {
    expect(vibeCardAspectRatio, 0.8);
    expect(computeVibeCardHeight(200), 250);
  });

  test('分类标签保留完整层级路径，未分类条目不会得到标签', () {
    final categories = [
      VibeLibraryCategory(id: 'people', name: '人物', createdAt: DateTime(2026)),
      VibeLibraryCategory(
        id: 'female',
        name: '女性角色',
        parentId: 'people',
        createdAt: DateTime(2026),
      ),
    ];

    final labels = buildVibeCategoryLabels(categories);

    expect(labels['people'], '人物');
    expect(labels['female'], '人物 / 女性角色');
    const String? uncategorizedId = null;
    expect(labels[uncategorizedId], isNull);
    expect(labels['missing'], isNull);
  });

  test('打开详情前应优先回读真实条目参数，而不是继续使用列表旧快照', () async {
    final staleEntry = _buildEntry(strength: 0.6, infoExtracted: 0.7);
    final actualEntry = _buildEntry(strength: 0.18, infoExtracted: 0.3);
    final resolved = await resolveVibeDetailDataForOpen(
      _DetailEntryStorage(actualEntry),
      staleEntry,
    );

    expect(resolved.entry.strength, 0.18);
    expect(resolved.entry.infoExtracted, 0.3);
  });

  test('真实条目不可用时，打开详情仍回退使用当前列表条目', () async {
    final staleEntry = _buildEntry(strength: 0.6, infoExtracted: 0.7);
    final resolved = await resolveVibeDetailDataForOpen(
      _DetailEntryStorage(null),
      staleEntry,
    );

    expect(resolved.entry, same(staleEntry));
    expect(resolved.bundleVibes, isEmpty);
  });

  test('打开 bundle 详情会把同一次解析得到的全部子项交给查看器', () async {
    final entry = _buildEntry(strength: 0.6, infoExtracted: 0.7);
    const bundleVibes = [
      VibeReference(displayName: 'first', vibeEncoding: 'encoding-1'),
      VibeReference(displayName: 'second', vibeEncoding: 'encoding-2'),
    ];
    final resolved = await resolveVibeDetailDataForOpen(
      _DetailEntryStorage(entry, bundleVibes: bundleVibes),
      entry,
    );

    expect(resolved.entry, same(entry));
    expect(resolved.bundleVibes, same(bundleVibes));
  });

  test('发送 bundle 到生成页时默认保留每个子 Vibe 自己的参数', () {
    const vibes = [
      VibeReference(
        displayName: 'first',
        vibeEncoding: 'encoding-1',
        strength: 0.15,
        infoExtracted: 0.25,
      ),
      VibeReference(
        displayName: 'second',
        vibeEncoding: 'encoding-2',
        strength: -0.35,
        infoExtracted: 0.85,
      ),
    ];

    final result = buildBundleVibesForGeneration(
      vibes,
      bundleSource: 'bundle-a',
    );

    expect(result.map((v) => v.strength), [0.15, -0.35]);
    expect(result.map((v) => v.infoExtracted), [0.25, 0.85]);
    expect(result.map((v) => v.bundleSource), ['bundle-a', 'bundle-a']);
  });

  test('明确整体覆盖时才把同一套参数应用到 bundle 子 Vibe', () {
    const vibes = [
      VibeReference(
        displayName: 'first',
        vibeEncoding: 'encoding-1',
        strength: 0.15,
        infoExtracted: 0.25,
      ),
      VibeReference(
        displayName: 'second',
        vibeEncoding: 'encoding-2',
        strength: -0.35,
        infoExtracted: 0.85,
      ),
    ];

    final result = buildBundleVibesForGeneration(
      vibes,
      bundleSource: 'bundle-a',
      strengthOverride: 0.6,
      infoExtractedOverride: 0.7,
    );

    expect(result.map((v) => v.strength), [0.6, 0.6]);
    expect(result.map((v) => v.infoExtracted), [0.7, 0.7]);
  });

  test('指定子项覆盖时只更新该 bundle 子 Vibe', () {
    const vibes = [
      VibeReference(
        displayName: 'first',
        vibeEncoding: 'encoding-1',
        strength: 0.15,
        infoExtracted: 0.25,
      ),
      VibeReference(
        displayName: 'second',
        vibeEncoding: 'encoding-2',
        strength: -0.35,
        infoExtracted: 0.85,
      ),
    ];

    final result = buildBundleVibesForGeneration(
      vibes,
      bundleSource: 'bundle-a',
      strengthOverride: 0.6,
      infoExtractedOverride: 0.7,
      overrideIndex: 1,
    );

    expect(result.map((v) => v.strength), [0.15, 0.6]);
    expect(result.map((v) => v.infoExtracted), [0.25, 0.7]);
  });

  testWidgets('切换单张卡片选中态时隔离网格、分类标签与无关卡片重建', (tester) async {
    VibeLibraryContentView.resetDebugCounters(trackCardBuilds: true);
    addTearDown(VibeLibraryContentView.resetDebugCounters);

    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final entries = [
      for (var i = 0; i < 6; i++)
        VibeLibraryEntry(
          id: 'vibe-$i',
          name: 'Vibe $i',
          vibeDisplayName: 'Vibe $i',
          vibeEncoding: 'encoding-$i',
          categoryId: i.isEven ? 'child' : 'root',
          createdAt: DateTime(2026, 4, 15 + i),
        ),
    ];
    final initialCategories = [
      VibeLibraryCategory(id: 'root', name: '人物', createdAt: DateTime(2026)),
      VibeLibraryCategory(
        id: 'child',
        name: '角色',
        parentId: 'root',
        createdAt: DateTime(2026),
      ),
    ];

    final container = ProviderContainer(
      overrides: [
        vibeLibraryStorageServiceProvider.overrideWithValue(
          _DetailEntryStorage(null),
        ),
        vibeLibraryNotifierProvider.overrideWith(
          () => _StaticVibeLibraryNotifier(entries),
        ),
        vibeLibraryCategoryNotifierProvider.overrideWith(
          () => _MutableVibeCategoryNotifier(initialCategories),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: VibeLibraryContentView(columns: 3, itemWidth: 260),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(VibeCard), findsNWidgets(6));
    expect(find.text('人物 / 角色'), findsNWidgets(3));
    expect(VibeLibraryContentView.debugContentBuildCount, 1);
    expect(VibeLibraryContentView.debugCategoryLabelBuildCount, 1);
    for (var i = 0; i < 6; i++) {
      expect(VibeLibraryContentView.debugCardBuildCounts['vibe-$i'], 1);
    }

    // 1. 进入选择模式并选中 vibe-0：网格主体与分类标签 0 重建，仅可见卡片更新选择模式态
    final selection = container.read(
      vibeLibrarySelectionNotifierProvider.notifier,
    );
    selection.enterAndSelect('vibe-0');
    await tester.pump();

    expect(VibeLibraryContentView.debugContentBuildCount, 1);
    expect(VibeLibraryContentView.debugCategoryLabelBuildCount, 1);
    for (var i = 0; i < 6; i++) {
      expect(VibeLibraryContentView.debugCardBuildCounts['vibe-$i'], 2);
    }

    // 2. 在选择模式下切换单张卡片：仅被切换的卡片重建，网格、标签与其余 4 张卡片 0 重建
    final beforeToggles = Map<String, int>.of(
      VibeLibraryContentView.debugCardBuildCounts,
    );
    selection.toggle('vibe-1');
    await tester.pump();
    selection.toggle('vibe-2');
    await tester.pump();
    selection.toggle('vibe-1');
    await tester.pump();

    expect(VibeLibraryContentView.debugContentBuildCount, 1);
    expect(VibeLibraryContentView.debugCategoryLabelBuildCount, 1);
    expect(
      VibeLibraryContentView.debugCardBuildCounts['vibe-0']! -
          beforeToggles['vibe-0']!,
      0,
    );
    expect(
      VibeLibraryContentView.debugCardBuildCounts['vibe-1']! -
          beforeToggles['vibe-1']!,
      2,
    );
    expect(
      VibeLibraryContentView.debugCardBuildCounts['vibe-2']! -
          beforeToggles['vibe-2']!,
      1,
    );
    for (final untouched in const ['vibe-3', 'vibe-4', 'vibe-5']) {
      expect(
        VibeLibraryContentView.debugCardBuildCounts[untouched]! -
            beforeToggles[untouched]!,
        0,
        reason: '$untouched should not rebuild on unrelated selection toggles',
      );
    }

    // 3. 通过 CardSelectionScope.handleTap 点击卡片，同样保持精确隔离并切换选中状态
    final beforeTap = Map<String, int>.of(
      VibeLibraryContentView.debugCardBuildCounts,
    );
    await tester.tap(find.text('Vibe 3'));
    await tester.pump();
    expect(
      container.read(vibeLibrarySelectionNotifierProvider).selectedIds,
      {'vibe-0', 'vibe-2', 'vibe-3'},
    );
    expect(VibeLibraryContentView.debugContentBuildCount, 1);
    expect(VibeLibraryContentView.debugCategoryLabelBuildCount, 1);
    expect(
      VibeLibraryContentView.debugCardBuildCounts['vibe-3']! -
          beforeTap['vibe-3']!,
      1,
    );
    expect(
      VibeLibraryContentView.debugCardBuildCounts['vibe-4']! -
          beforeTap['vibe-4']!,
      0,
    );

    // 4. Esc 仍可通过 CardSelectionShortcuts + 实时选择代理退出选择模式
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(container.read(vibeLibrarySelectionNotifierProvider).isActive, isFalse);
    expect(VibeLibraryContentView.debugContentBuildCount, 1);
    expect(VibeLibraryContentView.debugCategoryLabelBuildCount, 1);

    // 5. 仅切换 selectedCategoryId 不重算标签；真正变更 categories 时仅重算一次
    final categoryNotifier =
        container.read(vibeLibraryCategoryNotifierProvider.notifier)
            as _MutableVibeCategoryNotifier;
    categoryNotifier.selectCategory('root');
    await tester.pump();
    expect(VibeLibraryContentView.debugContentBuildCount, 1);
    expect(VibeLibraryContentView.debugCategoryLabelBuildCount, 1);

    categoryNotifier.replaceCategories([
      VibeLibraryCategory(id: 'root', name: '画风', createdAt: DateTime(2026)),
      VibeLibraryCategory(
        id: 'child',
        name: '厚涂',
        parentId: 'root',
        createdAt: DateTime(2026),
      ),
    ]);
    await tester.pump();
    expect(VibeLibraryContentView.debugCategoryLabelBuildCount, 2);
    expect(find.text('画风 / 厚涂'), findsNWidgets(3));
  });
}

VibeLibraryEntry _buildEntry({
  required double strength,
  required double infoExtracted,
}) {
  final imageBytes = Uint8List.fromList(const [1, 2, 3, 4]);
  return VibeLibraryEntry(
    id: 'entry-1',
    name: 'Library Vibe',
    vibeDisplayName: 'Library Vibe',
    vibeEncoding: 'encoded-before',
    vibeThumbnail: imageBytes,
    rawImageData: imageBytes,
    strength: strength,
    infoExtracted: infoExtracted,
    sourceTypeIndex: VibeSourceType.naiv4vibe.index,
    createdAt: DateTime(2026, 4, 15),
  );
}

class _DetailEntryStorage extends VibeLibraryStorageService {
  _DetailEntryStorage(this.entry, {this.bundleVibes = const []});

  final VibeLibraryEntry? entry;
  final List<VibeReference> bundleVibes;

  @override
  Future<VibeLibraryDetailData?> getDetailData(String id) async {
    final value = entry;
    return value == null
        ? null
        : VibeLibraryDetailData(entry: value, bundleVibes: bundleVibes);
  }
}

class _StaticVibeLibraryNotifier extends VibeLibraryNotifier {
  _StaticVibeLibraryNotifier(this._entries);

  final List<VibeLibraryEntry> _entries;

  @override
  VibeLibraryState build() => VibeLibraryState(entries: _entries);

  @override
  Future<void> initialize() async {}
}

class _MutableVibeCategoryNotifier extends VibeLibraryCategoryNotifier {
  _MutableVibeCategoryNotifier(this._initialCategories);

  final List<VibeLibraryCategory> _initialCategories;

  @override
  VibeLibraryCategoryState build() =>
      VibeLibraryCategoryState(categories: _initialCategories);

  void replaceCategories(List<VibeLibraryCategory> next) {
    state = state.copyWith(categories: next);
  }
}
