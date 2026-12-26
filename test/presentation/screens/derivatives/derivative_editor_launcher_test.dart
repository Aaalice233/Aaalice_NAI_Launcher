import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';
import 'package:nai_launcher/core/derivatives/derivative_registry.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_launcher.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_sample.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_screen.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_state.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/derivative_editor_fixture.dart';
import '../../../helpers/derivative_editor_ready.dart';
import '../../../helpers/fake_save_file_picker.dart';
import '../../../helpers/memory_local_storage.dart';
import '../../../helpers/real_async_pump.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  late Directory directory;
  late MemoryLocalStorage storage;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('derivative-launcher-');
    storage = MemoryLocalStorage();
  });
  tearDown(() => directory.deleteSync(recursive: true));

  void configure({
    bool watermark = false,
    bool mosaic = true,
    bool preserveMetadata = false,
  }) {
    storage.values[StorageKeys.watermarkConfigV1] = WatermarkSettings(
      enabled: watermark,
      preserveMetadata: preserveMetadata,
    ).encode();
    storage.values[StorageKeys.mosaicConfigV1] = MosaicSettings(
      enabled: mosaic,
      preserveMetadata: preserveMetadata,
    ).encode();
  }

  String writeImage(String name) {
    final path = p.join(directory.path, name);
    File(path).writeAsBytesSync(derivativeSourcePng());
    return path;
  }

  /// 对话框要先查文件是否存在才会弹出，那是真实 IO。
  Future<void> pumpUntilDialog(WidgetTester tester) async {
    await pumpUntilRealAsync(
      tester,
      () => find.byType(AlertDialog).evaluate().isNotEmpty,
      reason: 'a dialog should open',
    );
    await tester.pumpAndSettle();
  }

  Future<void> launch(
    WidgetTester tester,
    Future<void> Function(BuildContext context) onPressed, {
    Size size = const Size(1200, 900),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _host(storage: storage, textScale: textScale, onPressed: onPressed),
    );
    await tester.tap(find.text('Open'));
  }

  Future<void> launchEditor(
    WidgetTester tester,
    Future<void> Function(BuildContext context) onPressed, {
    Size size = const Size(1200, 900),
    double textScale = 1,
  }) async {
    await launch(tester, onPressed, size: size, textScale: textScale);
    await pumpUntilDerivativeEditorReady(tester);
  }

  DerivativeEditorScreen editor(WidgetTester tester) =>
      tester.widget(find.byType(DerivativeEditorScreen));

  group('surface', () {
    for (final (width, surfaceKey) in [
      (320.0, 'adaptive-bottom-sheet'),
      (700.0, 'adaptive-centered-form'),
      (1600.0, 'adaptive-centered-form'),
    ]) {
      testWidgets('$width uses $surfaceKey and system back closes it', (
        tester,
      ) async {
        await launchEditor(
          tester,
          (context) => DerivativeEditorLauncher.open(
            context: context,
            sourceBytes: derivativeSourcePng(),
            sourceFileName: 'source.png',
          ),
          size: Size(width, 900),
        );
        final surface = find.byKey(ValueKey(surfaceKey));
        expect(surface, findsOneWidget);
        expect(find.byType(DerivativeEditorScreen), findsOneWidget);
        expect(find.byType(Dialog), findsNothing);
        if (surfaceKey == 'adaptive-centered-form') {
          expect(tester.getSize(surface).width, lessThanOrEqualTo(1320));
          expect(tester.getSize(surface).width, lessThan(width));
        }
        expect(tester.takeException(), isNull);

        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(surface, findsNothing);
      });
    }

    testWidgets('stays inside a compact safe area above the keyboard', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(
        top: 24,
        bottom: 16,
        left: 8,
        right: 8,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await launchEditor(
        tester,
        (context) => DerivativeEditorLauncher.open(
          context: context,
          sourceBytes: derivativeSourcePng(),
          sourceFileName: 'source.png',
        ),
        size: const Size(360, 640),
        textScale: 2,
      );

      final rect = tester.getRect(
        find.byKey(const ValueKey('adaptive-bottom-sheet')),
      );
      expect(rect.left, greaterThanOrEqualTo(8));
      expect(rect.top, greaterThanOrEqualTo(24));
      expect(rect.right, lessThanOrEqualTo(352));
      expect(rect.bottom, lessThanOrEqualTo(420));
      expect(tester.takeException(), isNull);
    });
  });

  group('initial state', () {
    testWidgets('an ordinary file opens directly with the saved defaults', (
      tester,
    ) async {
      configure(watermark: true, preserveMetadata: true);
      final path = writeImage('photo.png');
      await launchEditor(
        tester,
        (context) => DerivativeEditorLauncher.openForLocalPath(
          context: context,
          path: path,
        ),
      );

      final screen = editor(tester);
      expect(screen.sources.single.originalPath, path);
      expect(screen.initialTool, DerivativeEditorTool.mosaic);
      expect(screen.initialState.addsWatermark, isTrue);
      expect(screen.initialState.preservesMetadata, isTrue);
      expect(screen.initialState.regions, isEmpty);
    });

    testWidgets('an inverted default mask applies to every image', (
      tester,
    ) async {
      configure();
      storage.values[StorageKeys.mosaicConfigV1] = const MosaicSettings(
        enabled: true,
        invertMask: true,
      ).encode();
      final paths = [writeImage('a.png'), writeImage('b.png')];
      await launchEditor(
        tester,
        (context) => DerivativeEditorLauncher.openSources(
          context: context,
          sources: DerivativeEditorLauncher.sourcesOf(context, paths),
          onSubmitBatch: (_) {},
        ),
      );
      final state = editor(tester).initialState;
      expect(state.mosaic.invertMask, isTrue);
      expect(state.mosaicFor(1).invertMask, isTrue);
    });

    testWidgets('watermark-only users start on the watermark', (tester) async {
      configure(watermark: true, mosaic: false);
      await launchEditor(
        tester,
        (context) => DerivativeEditorLauncher.open(
          context: context,
          sourceBytes: derivativeSourcePng(),
          sourceFileName: 'source.png',
        ),
      );
      expect(editor(tester).initialTool, DerivativeEditorTool.watermark);
    });

    testWidgets('a batch keeps every file and skips existing watermarks', (
      tester,
    ) async {
      configure(watermark: true);
      final links = DerivativeLinks(storage);
      final plain = writeImage('photo.png');
      final marked = writeImage('photo_watermarked.png');
      await links.register(
        outputPath: marked,
        sourcePath: plain,
        kinds: {DerivativeKind.watermark},
      );
      await launchEditor(
        tester,
        (context) => DerivativeEditorLauncher.openSources(
          context: context,
          sources: DerivativeEditorLauncher.sourcesOf(context, [plain, marked]),
          onSubmitBatch: (_) {},
        ),
      );

      final screen = editor(tester);
      expect(
        [for (final source in screen.sources) source.fileName],
        ['photo.png', 'photo_watermarked.png'],
      );
      expect(screen.sources.last.originalPath, plain);
      expect(screen.initialState.addsWatermark, isTrue);
      expect(
        [for (final image in screen.initialState.images) image.skipsWatermark],
        [false, true],
      );
    });
  });

  group('processed copies', () {
    Future<void> openCopy(WidgetTester tester, String path) async {
      await launch(
        tester,
        (context) => DerivativeEditorLauncher.openForLocalPath(
          context: context,
          path: path,
        ),
      );
      await pumpUntilDialog(tester);
    }

    testWidgets('never fall back to the original without asking', (
      tester,
    ) async {
      configure(watermark: true);
      final original = writeImage('photo.png');
      final copy = writeImage('photo_redacted.png');
      await DerivativeLinks(storage).register(
        outputPath: copy,
        sourcePath: original,
        kinds: {DerivativeKind.mosaic},
      );
      await openCopy(tester, copy);

      expect(find.byType(DerivativeEditorScreen), findsNothing);
      expect(find.text(l10n.derivative_copyTitle), findsOneWidget);
      expect(
        find.text(l10n.derivative_copyContent(l10n.derivative_toolMosaic)),
        findsOneWidget,
      );
      await tester.tap(find.text(l10n.derivative_continueOnCopy));
      await pumpUntilDerivativeEditorReady(tester);

      final screen = editor(tester);
      expect(screen.sources.single.fileName, 'photo_redacted.png');
      expect(screen.sources.single.originalPath, original);
      expect(screen.sources.single.kinds, {DerivativeKind.mosaic});
      expect(screen.initialTool, DerivativeEditorTool.watermark);
      expect(screen.initialState.addsWatermark, isTrue);
    });

    testWidgets('can start over from the linked original', (tester) async {
      configure();
      final original = writeImage('photo.png');
      final copy = writeImage('photo_redacted.png');
      await DerivativeLinks(storage).register(
        outputPath: copy,
        sourcePath: original,
        kinds: {DerivativeKind.mosaic},
      );
      await openCopy(tester, copy);
      await tester.tap(find.text(l10n.derivative_redoFromOriginal));
      await pumpUntilDerivativeEditorReady(tester);

      final screen = editor(tester);
      expect(screen.sources.single.fileName, 'photo.png');
      expect(screen.sources.single.kinds, isEmpty);
    });

    testWidgets('that are gone never turn into their original', (tester) async {
      configure();
      final original = writeImage('photo.png');
      final copy = p.join(directory.path, 'photo_redacted.png');
      await DerivativeLinks(storage).register(
        outputPath: copy,
        sourcePath: original,
        kinds: {DerivativeKind.mosaic},
      );
      useFakeFilePicker(_PickedImage(writeImage('another.png')));
      await openCopy(tester, copy);
      expect(find.text(l10n.derivative_sourceMissing), findsOneWidget);
      await tester.tap(find.text(l10n.derivative_chooseOriginal));
      await pumpUntilDerivativeEditorReady(tester);

      expect(editor(tester).sources.single.fileName, 'another.png');
    });

    testWidgets('open on the redaction when no watermark would be added', (
      tester,
    ) async {
      configure();
      await openCopy(tester, writeImage('photo_redacted.png'));
      await tester.tap(find.text(l10n.derivative_continueOnCopy));
      await pumpUntilDerivativeEditorReady(tester);
      expect(editor(tester).initialTool, DerivativeEditorTool.mosaic);
    });

    testWidgets('an existing watermark is not stacked by default', (
      tester,
    ) async {
      configure(watermark: true);
      await openCopy(tester, writeImage('photo_watermarked.png'));
      expect(
        find.textContaining(l10n.derivative_originalMissing),
        findsOneWidget,
      );
      expect(find.text(l10n.derivative_chooseOriginal), findsOneWidget);
      await tester.tap(find.text(l10n.derivative_continueOnCopy));
      await pumpUntilDerivativeEditorReady(tester);

      expect(editor(tester).initialState.addsWatermark, isFalse);
    });

    testWidgets('cancelling opens nothing', (tester) async {
      await openCopy(tester, writeImage('photo_redacted.png'));
      await tester.tap(find.text(l10n.common_cancel));
      await tester.pumpAndSettle();
      expect(find.byType(DerivativeEditorScreen), findsNothing);
    });
  });

  testWidgets('a missing file asks for another image', (tester) async {
    await launch(
      tester,
      (context) => DerivativeEditorLauncher.openForLocalPath(
        context: context,
        path: p.join(directory.path, 'gone.png'),
      ),
    );
    await pumpUntilDialog(tester);
    expect(find.text(l10n.derivative_sourceMissing), findsOneWidget);
    expect(find.text(l10n.derivative_chooseOriginal), findsOneWidget);
    await tester.tap(find.text(l10n.common_cancel));
    await tester.pumpAndSettle();
    expect(find.byType(DerivativeEditorScreen), findsNothing);
  });

  testWidgets('a missing file still opens from the bytes at hand', (
    tester,
  ) async {
    await launchEditor(
      tester,
      (context) => DerivativeEditorLauncher.openForLocalPath(
        context: context,
        path: p.join(directory.path, 'gone.png'),
        fallbackBytes: derivativeSourcePng(),
      ),
    );
    expect(editor(tester).sources.single.fileName, 'gone.png');
    expect(editor(tester).sources.single.originalPath, isNull);
  });

  group('sample image', () {
    test('releases its picture and raster image', () async {
      final counters = _RasterCounters()..install();
      addTearDown(counters.restore);

      final bytes = await buildDerivativeSampleImage(
        size: const ui.Size(16, 12),
      );

      expect(bytes, isNotEmpty);
      expect(counters.picturesCreated, greaterThan(0));
      expect(counters.picturesAlive, 0);
      expect(counters.imagesCreated, greaterThan(0));
      expect(counters.imagesAlive, 0);
    });

    test('releases its picture when rasterization fails', () async {
      final counters = _RasterCounters()..install();
      addTearDown(counters.restore);

      await expectLater(
        buildDerivativeSampleImage(size: ui.Size.zero),
        throwsA(isA<Exception>()),
      );

      expect(counters.picturesCreated, greaterThan(0));
      expect(counters.picturesAlive, 0);
      expect(counters.imagesAlive, 0);
    });
  });
}

class _PickedImage extends FilePicker {
  _PickedImage(this.path);

  final String path;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async => FilePickerResult([
    PlatformFile(name: p.basename(path), size: 0, path: path),
  ]);
}

class _RasterCounters {
  int picturesCreated = 0;
  int picturesAlive = 0;
  int imagesCreated = 0;
  int imagesAlive = 0;

  ui.PictureEventCallback? _previousPictureCreate;
  ui.PictureEventCallback? _previousPictureDispose;
  ui.ImageEventCallback? _previousImageCreate;
  ui.ImageEventCallback? _previousImageDispose;

  void install() {
    _previousPictureCreate = ui.Picture.onCreate;
    _previousPictureDispose = ui.Picture.onDispose;
    _previousImageCreate = ui.Image.onCreate;
    _previousImageDispose = ui.Image.onDispose;
    ui.Picture.onCreate = (_) {
      picturesCreated++;
      picturesAlive++;
    };
    ui.Picture.onDispose = (_) => picturesAlive--;
    ui.Image.onCreate = (_) {
      imagesCreated++;
      imagesAlive++;
    };
    ui.Image.onDispose = (_) => imagesAlive--;
  }

  void restore() {
    ui.Picture.onCreate = _previousPictureCreate;
    ui.Picture.onDispose = _previousPictureDispose;
    ui.Image.onCreate = _previousImageCreate;
    ui.Image.onDispose = _previousImageDispose;
  }
}

Widget _host({
  required LocalStorageService storage,
  required Future<void> Function(BuildContext context) onPressed,
  required double textScale,
}) => ProviderScope(
  overrides: [localStorageServiceProvider.overrideWithValue(storage)],
  child: MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Builder(
      builder: (context) => Scaffold(
        body: FilledButton(
          onPressed: () => onPressed(context),
          child: const Text('Open'),
        ),
      ),
    ),
  ),
);
