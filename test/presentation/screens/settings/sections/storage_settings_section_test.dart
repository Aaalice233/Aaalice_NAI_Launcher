import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:nai_launcher/core/autocomplete/autocomplete_cache_database.dart';
import 'package:nai_launcher/core/autocomplete/autocomplete_providers.dart';
import 'package:nai_launcher/core/autocomplete/cooccurrence_data_pack_provider.dart';
import 'package:nai_launcher/core/autocomplete/cooccurrence_data_pack_service.dart';
import 'package:nai_launcher/core/autocomplete/danbooru_completion_source.dart';
import 'package:nai_launcher/core/cache/gallery_cache_manager.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/services/local_onnx_model_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/local_tagger_models_provider.dart';
import 'package:nai_launcher/core/database/providers/data_source_cache_provider.dart';
import 'package:nai_launcher/presentation/screens/settings/sections/storage_settings_section.dart';
import 'package:nai_launcher/presentation/screens/settings/widgets/cache_statistics_tile.dart';
import 'package:nai_launcher/presentation/screens/settings/widgets/data_source_cache_settings.dart';
import 'package:nai_launcher/presentation/screens/settings/widgets/settings_card.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../../../helpers/adaptive_panel_expectations.dart';
import '../../../../helpers/fake_save_file_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late _MemoryLocalStorageService storage;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp(
      'storage_settings_section_test_',
    );
    final documentsDir = await Directory(
      '${tempDir.path}${Platform.pathSeparator}documents',
    ).create();
    final appSupportDir = await Directory(
      '${tempDir.path}${Platform.pathSeparator}app_support',
    ).create();
    PathProviderPlatform.instance = _TestPathProviderPlatform(
      documentsPath: documentsDir.path,
      appSupportPath: appSupportDir.path,
    );
    Hive.init('${tempDir.path}${Platform.pathSeparator}hive');
    // 内存后端：落盘写一旦从 widget test 的 FakeAsync 时钟发起就不会完成，会锁死 box
    await Hive.openBox(StorageKeys.settingsBox, bytes: Uint8List(0));
  });

  setUp(() async {
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.windows,
    );
    await Hive.box(StorageKeys.settingsBox).clear();
    storage = _MemoryLocalStorageService({
      StorageKeys.onnxTaggerModelDirectory: r'C:\models\onnx_tagger',
    });
  });

  tearDown(() {
    PlatformCapabilities.debugOverride = null;
  });

  tearDownAll(() async {
    // 有界等待：box 被锁死时快速失败，不把整个测试分片拖到看门狗超时
    await Hive.close().timeout(const Duration(seconds: 10));
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('local ONNX tagger path tile exposes an open-folder button', (
    tester,
  ) async {
    await tester.pumpWidget(_buildSubject(storage));
    await tester.pump();

    final onnxTile = find.ancestor(
      of: find.text('本地 ONNX tagger 模型'),
      matching: find.byType(ListTile),
    );

    expect(onnxTile, findsOneWidget);
    expect(
      find.descendant(of: onnxTile, matching: find.byTooltip('打开文件夹')),
      findsOneWidget,
    );
  });

  testWidgets(
    'Android ONNX import does not hide extensions behind MIME filters',
    (tester) async {
      final filePicker = _RecordingFilePicker();
      useFakeFilePicker(filePicker);
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        TargetPlatform.android,
      );

      await tester.pumpWidget(_buildSubject(storage));
      await tester.pump();

      final importButton = find.byTooltip('导入 ONNX 模型、标签文件或 ZIP 压缩包');
      expect(importButton, findsOneWidget);
      await tester.tap(importButton);
      await tester.pump();

      expect(filePicker.type, FileType.any);
      expect(filePicker.allowedExtensions, isNull);
      expect(filePicker.allowMultiple, isTrue);
    },
  );

  testWidgets('ONNX 导入进行中按钮显示忙碌且不能重复导入', (tester) async {
    useFakeFilePicker(
      _RecordingFilePicker(
        result: FilePickerResult([
          PlatformFile(
            name: 'tagger.zip',
            size: 1,
            path: r'C:\picked\tagger.zip',
          ),
        ]),
      ),
    );
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.android,
    );
    final onnx = _PendingOnnxModelService(storage);

    await tester.pumpWidget(_buildSubject(storage, onnxService: onnx));
    await tester.pump();

    final importButton = find.byTooltip('导入 ONNX 模型、标签文件或 ZIP 压缩包');
    IconButton button() => tester.widget<IconButton>(
      find.ancestor(of: importButton, matching: find.byType(IconButton)).first,
    );
    await tester.tap(importButton);
    await tester.pump();

    expect(onnx.imports, 1);
    expect(button().onPressed, isNull);
    expect(
      find.descendant(
        of: importButton,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    await tester.tap(importButton, warnIfMissed: false);
    await tester.pump();
    expect(onnx.imports, 1);

    onnx.finish(2);
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));

    expect(button().onPressed, isNotNull);
    expect(
      find.descendant(
        of: importButton,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
  });

  group('本地 tagger 模型缓存', () {
    setUp(() {
      useFakeFilePicker(
        _RecordingFilePicker(
          result: FilePickerResult([
            PlatformFile(
              name: 'tagger.onnx',
              size: 1,
              path: r'C:\picked\tagger.onnx',
            ),
          ]),
          directory: r'C:\models\comfyui_wd14',
        ),
      );
    });

    Future<_CountingOnnxModelService> pumpWithCachedModels(
      WidgetTester tester,
    ) async {
      final onnx = _CountingOnnxModelService(storage);
      await tester.pumpWidget(_buildSubject(storage, onnxService: onnx));
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(StorageSettingsSection)),
      );
      final subscription = container.listen(
        localTaggerModelsProvider,
        (_, _) {},
      );
      addTearDown(subscription.close);
      await tester.pump();
      expect(onnx.scans, 1);
      return onnx;
    }

    testWidgets('桌面端换目录后重新扫描', (tester) async {
      final onnx = await pumpWithCachedModels(tester);

      await tester.tap(find.text('本地 ONNX tagger 模型'));
      await tester.pump();
      await tester.pump();

      expect(onnx.taggerDirectory, r'C:\models\comfyui_wd14');
      expect(onnx.scans, 2);
    });

    testWidgets('移动端导入与清除后重新扫描，重建不重复统计', (tester) async {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        TargetPlatform.android,
      );
      final onnx = await pumpWithCachedModels(tester);
      expect(onnx.managedCounts, 1);

      await tester.tap(find.byTooltip('导入 ONNX 模型、标签文件或 ZIP 压缩包'));
      await tester.pump();
      await tester.pump();
      expect(onnx.imports, 1);
      expect(onnx.scans, 2);
      expect(onnx.managedCounts, 2);
      await tester.pump(const Duration(seconds: 5));

      await tester.tap(find.byTooltip('删除'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(onnx.clears, 1);
      expect(onnx.scans, 3);
      expect(onnx.managedCounts, 3);
    });

    testWidgets('清除中途失败仍按磁盘现状重扫并提示错误', (tester) async {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        TargetPlatform.android,
      );
      final onnx = await pumpWithCachedModels(tester);
      onnx.clearError = const FileSystemException('locked', 'tagger.onnx');

      await tester.tap(find.byTooltip('删除'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(onnx.clears, 1);
      expect(onnx.scans, 2);
      expect(onnx.managedCounts, 2);
      expect(find.textContaining('清除本地 ONNX 模型失败'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  testWidgets('Android 同步到系统相册开关默认开启，关闭后写入设置', (tester) async {
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.android,
    );

    await tester.pumpWidget(_buildSubject(storage));
    await tester.pump();

    final syncSwitch = find.widgetWithText(SwitchListTile, '同步到系统相册');
    expect(syncSwitch, findsOneWidget);
    expect(tester.widget<SwitchListTile>(syncSwitch).value, isTrue);

    await tester.ensureVisible(syncSwitch);
    await tester.tap(syncSwitch);
    await tester.pump();

    expect(tester.widget<SwitchListTile>(syncSwitch).value, isFalse);
    expect(storage.values[StorageKeys.syncImagesToSystemGallery], isFalse);
  });

  testWidgets('桌面端不显示同步到系统相册开关', (tester) async {
    await tester.pumpWidget(_buildSubject(storage));
    await tester.pump();

    expect(find.text('同步到系统相册'), findsNothing);
  });

  testWidgets('聚焦数据与存储：保护模式移出，数据源缓存迁入', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_buildSubject(storage));
    await tester.pump();

    expect(find.text('图片保存位置'), findsOneWidget);
    expect(find.text('自动保存'), findsOneWidget);
    expect(find.text('点击标签时显示补全'), findsOneWidget);
    expect(
      <String, int>{
        '数据与存储标题': find.text('数据与存储').evaluate().length,
        '保护模式标题': find.text('保护模式').evaluate().length,
        '移除元数据子项': find.text('复制/拖拽时移除全部元数据').evaluate().length,
        'DataSourceCacheSettings': find
            .byType(DataSourceCacheSettings)
            .evaluate()
            .length,
      },
      <String, int>{
        '数据与存储标题': 1,
        '保护模式标题': 0,
        '移除元数据子项': 0,
        'DataSourceCacheSettings': 1,
      },
    );
  });

  testWidgets('存储入口在 320–1600 宽度和 3x 文本下无布局溢出', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final width in const [320.0, 600.0, 840.0, 1180.0, 1600.0]) {
      await tester.binding.setSurfaceSize(Size(width, 1400));
      await tester.pumpWidget(_buildSubject(storage, textScale: 3));
      await tester.pump();

      expect(find.text('图片保存位置'), findsOneWidget);
      expect(find.text('本地 ONNX tagger 模型'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'width=$width');
    }
  });

  testWidgets('删除共现数据在 320、3x、IME 与 SafeArea 下使用全高 bottom sheet', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    final service = _ReadyCooccurrenceService(tempDir);

    await tester.pumpWidget(
      _buildSubject(
        storage,
        textScale: 3,
        cooccurrenceService: service,
        padding: const EdgeInsets.fromLTRB(12, 24, 12, 16),
        viewInsets: const EdgeInsets.only(bottom: 220),
      ),
    );
    await tester.pump();

    final remove = find.byTooltip('移除');
    expect(remove, findsOneWidget);
    await tester.ensureVisible(remove);
    await tester.pump();
    await tester.tap(remove);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final form = find.byKey(const ValueKey('adaptive-bottom-sheet'));
    expect(form, findsOneWidget);
    expectPanelHeaderScrollsWithContent(tester);
    expect(find.byType(Dialog), findsNothing);
    final rect = tester.getRect(form);
    expect(rect.top, greaterThanOrEqualTo(24));
    expect(rect.bottom, lessThanOrEqualTo(568 - 220));
    final formScroll = find
        .descendant(of: form, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
      find.byType(CheckboxListTile),
      100,
      scrollable: formScroll,
    );
    expect(find.byType(CheckboxListTile), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('清除 Danbooru 缓存经由补全源清空内存与磁盘两层', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final source = _RecordingDanbooruSource();
    final clearDanbooru = find.text('清除 Danbooru 缓存');

    for (final width in const [320.0, 1180.0]) {
      await tester.binding.setSurfaceSize(Size(width, 1400));
      await tester.pumpWidget(_buildSubject(storage, danbooruSource: source));
      await tester.pump();

      await tester.ensureVisible(clearDanbooru);
      await tester.pump();
      await tester.tap(clearDanbooru);
      await tester.pump();
      await tester.pump();

      expect(find.text('已清除 7 条缓存'), findsOneWidget, reason: 'width=$width');
      expect(tester.takeException(), isNull, reason: 'width=$width');
      await tester.pump(const Duration(seconds: 5));
    }

    expect(source.clears, 2);
  });

  testWidgets('清除缓存完成前离开设置页不再使用已卸载的 ref', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1180, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final danbooruCleared = Completer<int>();
    final aiCleared = Completer<int>();
    final showSection = ValueNotifier(true);
    addTearDown(showSection.dispose);

    await tester.pumpWidget(
      _buildSubject(
        storage,
        danbooruSource: _RecordingDanbooruSource(danbooruCleared.future),
        autocompleteCache: _GatedAutocompleteCache(aiCleared.future),
        showSection: showSection,
      ),
    );
    await tester.pump();
    for (final label in const ['清除 Danbooru 缓存', '清除 AI 汉化缓存']) {
      await tester.ensureVisible(find.text(label));
      await tester.pump();
      await tester.tap(find.text(label));
      await tester.pump();
    }

    showSection.value = false;
    await tester.pump();
    danbooruCleared.complete(3);
    aiCleared.complete(4);
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('已清除'), findsNothing);
  });

  testWidgets('清除缓存期间按钮显示忙碌且不能重复清除', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1180, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final danbooruCleared = Completer<int>();
    final source = _RecordingDanbooruSource(danbooruCleared.future);
    final clearDanbooru = find.text('清除 Danbooru 缓存');
    final clearAi = find.text('清除 AI 汉化缓存');
    OutlinedButton button(Finder label) => tester.widget<OutlinedButton>(
      find.ancestor(of: label, matching: find.bySubtype<OutlinedButton>()),
    );
    Finder progressIn(Finder label) => find.descendant(
      of: find.ancestor(of: label, matching: find.bySubtype<OutlinedButton>()),
      matching: find.byType(CircularProgressIndicator),
    );

    await tester.pumpWidget(_buildSubject(storage, danbooruSource: source));
    await tester.pump();
    await tester.ensureVisible(clearDanbooru);
    await tester.pump();
    await tester.tap(clearDanbooru);
    await tester.pump();

    expect(source.clears, 1);
    expect(button(clearDanbooru).onPressed, isNull);
    expect(progressIn(clearDanbooru), findsOneWidget);
    expect(button(clearAi).onPressed, isNotNull);
    expect(progressIn(clearAi), findsNothing);
    await tester.tap(clearDanbooru, warnIfMissed: false);
    await tester.pump();
    expect(source.clears, 1);

    danbooruCleared.complete(3);
    await tester.pump();
    await tester.pump();

    expect(find.text('已清除 3 条缓存'), findsOneWidget);
    expect(button(clearDanbooru).onPressed, isNotNull);
    expect(progressIn(clearDanbooru), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('清除缓存失败时提示错误、刷新统计并恢复按钮', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1180, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final danbooruCleared = Completer<int>();
    final aiCleared = Completer<int>();
    final statistics = _CacheStatisticsProbe([5, 4, 3]);

    await tester.pumpWidget(
      _buildSubject(
        storage,
        danbooruSource: _RecordingDanbooruSource(danbooruCleared.future),
        autocompleteCache: _GatedAutocompleteCache(aiCleared.future),
        cacheStatistics: statistics,
      ),
    );
    await tester.pump();
    expect(find.text('AI 翻译缓存：5 条'), findsOneWidget);

    final failures = {
      '清除 Danbooru 缓存': (cleared: danbooruCleared, refreshed: 4),
      '清除 AI 汉化缓存': (cleared: aiCleared, refreshed: 3),
    };
    for (final MapEntry(key: label, value: (:cleared, :refreshed))
        in failures.entries) {
      final clearButton = find.text(label);
      await tester.ensureVisible(clearButton);
      await tester.pump();
      await tester.tap(clearButton);
      await tester.pump();

      cleared.completeError(
        const FileSystemException('database is locked', 'autocomplete.db'),
      );
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull, reason: label);
      expect(find.text('清除缓存失败；请稍后重试。'), findsOneWidget, reason: label);
      expect(find.textContaining('已清除'), findsNothing, reason: label);
      expect(find.text('AI 翻译缓存：$refreshed 条'), findsOneWidget, reason: label);
      expect(
        tester
            .widget<OutlinedButton>(
              find.ancestor(
                of: clearButton,
                matching: find.bySubtype<OutlinedButton>(),
              ),
            )
            .onPressed,
        isNotNull,
        reason: label,
      );
      await tester.pump(const Duration(seconds: 5));
    }
  });

  testWidgets('开启共现推荐后离开设置页仍按原意图下载数据包', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1180, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final gatedStorage = _GatedLocalStorageService({
      StorageKeys.onnxTaggerModelDirectory: r'C:\models\onnx_tagger',
      StorageKeys.enableCooccurrenceRecommendation: false,
    });
    final dataPack = _RecordingInstallCooccurrenceService(tempDir);
    final showSection = ValueNotifier(true);
    addTearDown(showSection.dispose);
    final relatedTags = find.text('共现与相关标签推荐');

    await tester.pumpWidget(
      _buildSubject(
        gatedStorage,
        cooccurrenceService: dataPack,
        showSection: showSection,
      ),
    );
    await tester.pump();
    await tester.ensureVisible(relatedTags);
    await tester.pump();
    final saved = gatedStorage.holdWrites();
    await tester.tap(relatedTags);
    await tester.pump();

    showSection.value = false;
    await tester.pump();
    saved.complete();
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(dataPack.installs, 1);
  });

  testWidgets('数据源缓存卡片与主设置卡片宽度一致', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_buildSubject(storage));
    await tester.pump();
    await tester.pump();

    final settingsCards = find.byType(SettingsCard);
    expect(settingsCards, findsNWidgets(6));

    final primaryRect = tester.getRect(settingsCards.first);
    for (var index = 1; index < 6; index++) {
      final sectionRect = tester.getRect(settingsCards.at(index));
      expect(sectionRect.left, primaryRect.left);
      expect(sectionRect.right, primaryRect.right);
      expect(sectionRect.width, primaryRect.width);
    }
  });

  group('目录选择入口', () {
    testWidgets('点击图片保存位置通过共享目录选择器保存路径并更新显示', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pickedSavePath = '${tempDir.path}${Platform.pathSeparator}custom_images';
      final filePicker = _RecordingFilePicker(directory: pickedSavePath);
      useFakeFilePicker(filePicker);

      await tester.pumpWidget(_buildSubject(storage));
      await tester.pump();

      await tester.tap(find.text('图片保存位置'));
      await tester.pump();
      await tester.pump();

      expect(filePicker.directoryCalls, [
        (dialogTitle: '选择保存文件夹', lockParentWindow: true),
      ]);
      expect(storage.values[StorageKeys.imageSavePath], pickedSavePath);
      expect(find.text(pickedSavePath), findsOneWidget);
      expect(find.text('保存路径已更新'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('图片保存位置未完成前连续点击只触发一次选择，完成后可再次点击', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1000, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final pickedSavePath = '${tempDir.path}${Platform.pathSeparator}custom_images_once';
      final completers = <Completer<String?>>[];
      final filePicker = _RecordingFilePicker(
        onGetDirectoryPath: () {
          final completer = Completer<String?>();
          completers.add(completer);
          return completer.future;
        },
      );
      useFakeFilePicker(filePicker);

      await tester.pumpWidget(_buildSubject(storage));
      await tester.pump();

      try {
        await tester.tap(find.text('图片保存位置'));
        await tester.pump();
        await tester.tap(find.text('图片保存位置'));
        await tester.pump();

        expect(filePicker.directoryCalls, hasLength(1));

        completers.first.complete(pickedSavePath);
        await tester.pump();
        await tester.pump();
        expect(storage.values[StorageKeys.imageSavePath], pickedSavePath);
        await tester.pump(const Duration(seconds: 5));

        await tester.tap(find.text('图片保存位置'));
        await tester.pump();
        expect(filePicker.directoryCalls, hasLength(2));
      } finally {
        for (final completer in completers) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        }
        await tester.pump();
      }
    });

    testWidgets('其余存储目录设置项同样传递 lockParentWindow: true', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final filePicker = _RecordingFilePicker();
      useFakeFilePicker(filePicker);

      await tester.pumpWidget(_buildSubject(storage));
      await tester.pump();

      await tester.tap(find.text('本地 ONNX tagger 模型'));
      await tester.pump();
      await tester.tap(find.text('Vibe库路径'));
      await tester.pump();
      await tester.tap(find.text('数据存储路径'));
      await tester.pump();

      expect(filePicker.directoryCalls, [
        (dialogTitle: '选择 ONNX tagger 模型文件夹', lockParentWindow: true),
        (dialogTitle: '选择Vibe库文件夹', lockParentWindow: true),
        (dialogTitle: '选择数据存储文件夹', lockParentWindow: true),
      ]);
    });
  });
}

Widget _buildSubject(
  _MemoryLocalStorageService storage, {
  LocalOnnxModelService? onnxService,
  double textScale = 1,
  CooccurrenceDataPackService? cooccurrenceService,
  EdgeInsets padding = EdgeInsets.zero,
  EdgeInsets viewInsets = EdgeInsets.zero,
  DanbooruCompletionSource? danbooruSource,
  AutocompleteCacheDatabase? autocompleteCache,
  _CacheStatisticsProbe? cacheStatistics,
  ValueListenable<bool>? showSection,
}) {
  const section = SingleChildScrollView(child: StorageSettingsSection());
  return ProviderScope(
    overrides: [
      if (danbooruSource != null)
        danbooruCompletionSourceProvider.overrideWithValue(danbooruSource),
      if (danbooruSource != null || cacheStatistics != null)
        autocompleteCacheStatisticsProvider.overrideWith(
          (ref) async =>
              cacheStatistics?.load() ??
              const {'danbooruCache': 0, 'aiTranslations': 0},
        ),
      if (autocompleteCache != null)
        autocompleteCacheDatabaseProvider.overrideWithValue(autocompleteCache),
      localStorageServiceProvider.overrideWith((ref) => storage),
      localOnnxModelServiceProvider.overrideWith(
        (ref) => onnxService ?? LocalOnnxModelService(storage),
      ),
      cacheStatisticsProvider.overrideWith(
        (ref) async => CacheStatistics(
          l1MemorySize: 0,
          l1HitRate: 0,
          l1MemoryBytes: 0,
          l2HiveSize: 0,
          l2HitRate: 0,
          l2HiveBytes: 0,
          l3DatabaseImageCount: 0,
          l3DatabaseMetadataCount: 0,
          totalHitRate: 0,
          lastUpdated: DateTime(2026),
        ),
      ),
      danbooruTagsCacheNotifierProvider.overrideWith(
        _TestDanbooruTagsCacheNotifier.new,
      ),
      if (cooccurrenceService != null)
        cooccurrenceDataPackServiceProvider.overrideWith(
          () => cooccurrenceService,
        ),
    ],
    child: MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          padding: padding,
          viewPadding: padding,
          viewInsets: viewInsets,
        ),
        child: child!,
      ),
      home: Scaffold(
        body: showSection == null
            ? section
            : ValueListenableBuilder<bool>(
                valueListenable: showSection,
                builder: (context, show, _) =>
                    show ? section : const SizedBox.shrink(),
              ),
      ),
    ),
  );
}

class _RecordingDanbooruSource extends DanbooruCompletionSource {
  _RecordingDanbooruSource([this._cleared])
    : super(cache: AutocompleteCacheDatabase());

  final Future<int>? _cleared;
  var clears = 0;

  @override
  Future<int> clearCache() async {
    clears++;
    return _cleared ?? 7;
  }
}

class _GatedAutocompleteCache extends AutocompleteCacheDatabase {
  _GatedAutocompleteCache(this._cleared);

  final Future<int> _cleared;

  @override
  Future<int> clearAiTranslationCache() => _cleared;
}

class _CacheStatisticsProbe {
  _CacheStatisticsProbe(Iterable<int> aiTranslationCounts)
    : _aiTranslationCounts = aiTranslationCounts.iterator;

  final Iterator<int> _aiTranslationCounts;

  Map<String, int> load() {
    _aiTranslationCounts.moveNext();
    return {'danbooruCache': 0, 'aiTranslations': _aiTranslationCounts.current};
  }
}

class _RecordingInstallCooccurrenceService extends CooccurrenceDataPackService {
  _RecordingInstallCooccurrenceService(Directory directory)
    : super(supportDirectoryLoader: () async => directory);

  var installs = 0;

  @override
  Future<void> install({bool force = false}) async {
    installs++;
  }
}

class _ReadyCooccurrenceService extends CooccurrenceDataPackService {
  _ReadyCooccurrenceService(Directory directory)
    : super(supportDirectoryLoader: () async => directory);

  @override
  CooccurrenceDataPackState build() {
    super.build();
    return const CooccurrenceDataPackState(
      status: CooccurrenceDataPackStatus.ready,
      installedVersion: 'test',
      relationCount: 1,
      diskBytes: 1,
    );
  }

  @override
  Future<void> deleteData() async {
    state = const CooccurrenceDataPackState();
  }
}

class _PendingOnnxModelService extends LocalOnnxModelService {
  _PendingOnnxModelService(super.storage);

  final _pending = Completer<int>();
  var imports = 0;

  void finish(int count) => _pending.complete(count);

  @override
  Future<int> importTaggerSelections(List<LocalOnnxImportSource> sources) {
    imports++;
    return _pending.future;
  }

  @override
  Future<int> managedFileCount() async => 0;
}

class _RecordingFilePicker extends FilePickerPlatform {
  _RecordingFilePicker({this.result, this.directory, this.onGetDirectoryPath});

  final FilePickerResult? result;
  final String? directory;
  final Future<String?> Function()? onGetDirectoryPath;
  FileType? type;
  List<String>? allowedExtensions;
  bool? allowMultiple;
  final List<({String? dialogTitle, bool lockParentWindow})> directoryCalls =
      [];

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async {
    this.type = type;
    this.allowedExtensions = allowedExtensions;
    this.allowMultiple = allowMultiple;
    return result;
  }

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async {
    directoryCalls.add((
      dialogTitle: dialogTitle,
      lockParentWindow: lockParentWindow,
    ));
    if (onGetDirectoryPath != null) {
      return onGetDirectoryPath!();
    }
    return directory;
  }
}

class _CountingOnnxModelService extends LocalOnnxModelService {
  _CountingOnnxModelService(super.storage);

  var scans = 0;
  var imports = 0;
  var clears = 0;
  var managedCounts = 0;
  Object? clearError;

  @override
  Future<List<LocalOnnxModelDescriptor>> scanTaggerModels() async {
    scans++;
    return const [];
  }

  @override
  Future<int> importTaggerSelections(List<LocalOnnxImportSource> sources) async {
    imports++;
    return sources.length;
  }

  @override
  Future<void> clearManagedTaggerFiles() async {
    clears++;
    if (clearError case final error?) throw error;
  }

  @override
  Future<int> managedFileCount() async {
    managedCounts++;
    return 0;
  }
}

class _TestDanbooruTagsCacheNotifier extends DanbooruTagsCacheNotifier {
  @override
  Future<DanbooruTagsCacheState> build() async {
    return const DanbooruTagsCacheState();
  }
}

class _MemoryLocalStorageService extends LocalStorageService {
  _MemoryLocalStorageService(this.values);

  final Map<String, Object?> values;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    return values.containsKey(key) ? values[key] as T? : defaultValue;
  }

  @override
  Future<void> setSetting<T>(String key, T value) async {
    values[key] = value;
  }

  @override
  Future<void> deleteSetting(String key) async {
    values.remove(key);
  }

  @override
  String? getImageSavePath() {
    return getSetting<String>(StorageKeys.imageSavePath);
  }

  @override
  bool getAutoSaveImages() {
    return getSetting<bool>(StorageKeys.autoSaveImages, defaultValue: false) ??
        false;
  }
}

class _GatedLocalStorageService extends _MemoryLocalStorageService {
  _GatedLocalStorageService(super.values);

  Completer<void>? _writeGate;

  Completer<void> holdWrites() => _writeGate = Completer<void>();

  @override
  Future<void> setSetting<T>(String key, T value) async {
    await super.setSetting(key, value);
    await _writeGate?.future;
  }
}

class _TestPathProviderPlatform extends PathProviderPlatform {
  _TestPathProviderPlatform({
    required this.documentsPath,
    required this.appSupportPath,
  });

  final String documentsPath;
  final String appSupportPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;

  @override
  Future<String?> getApplicationSupportPath() async => appSupportPath;
}
