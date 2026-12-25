import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/derivatives/derivative_copy_renderer.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';
import 'package:nai_launcher/core/derivatives/derivative_render.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/watermark/watermark_logo_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/watermark_settings_provider.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_copy_saver.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_canvas.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_screen.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_session.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_copy_task.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_source.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_state.dart';

import 'derivative_editor_fixture.dart';
import 'memory_local_storage.dart';
import 'pending_derivative_copy_saver.dart';

/// 从「打开」按钮推入水印与打码编辑器的完整宿主；设置写入内存，渲染与解码不触碰引擎解码器。
class DerivativeEditorHarness {
  DerivativeEditorHarness({
    PendingDerivativeCopySaver? saver,
    this.logoService = const WatermarkLogoService(),
  }) : saver = saver ?? PendingDerivativeCopySaver();

  final storage = MemoryLocalStorage();
  final PendingDerivativeCopySaver saver;
  final WatermarkLogoService logoService;
  final requests = <DerivativeRenderRequest>[];
  final submitted = <List<DerivativeCopyTask>>[];
  String? result;
  bool closed = false;

  static final l10n = lookupAppLocalizations(const Locale('en'));

  static DerivativeSource source(int index) => DerivativeSource.memory(
    bytes: derivativeSourcePng(),
    fileName: 'source_$index.png',
    filePath: 'originals/source_$index.png',
  );

  static DerivativeSource sourceReading(
    Future<Uint8List> Function() readBytes,
  ) => DerivativeSource(
    fileName: 'source.png',
    readBytes: readBytes,
    thumbnail: MemoryImage(derivativeSourcePng()),
  );

  static DerivativeRenderedCopy copyFor(DerivativeRenderRequest request) {
    final kinds = {
      if (request.mosaic != null) DerivativeKind.mosaic,
      if (request.watermark != null) DerivativeKind.watermark,
    };
    return DerivativeRenderedCopy(
      bytes: Uint8List.fromList([1, 2, 3]),
      fileName: DerivativeFileName.forOutput(request.sourceFileName, kinds),
      kinds: kinds,
      width: 80,
      height: 60,
      metadataPreserved: request.preserveMetadata,
    );
  }

  Future<void> open(
    WidgetTester tester, {
    DerivativeEditorState? state,
    int images = 1,
    DerivativeEditorTool tool = DerivativeEditorTool.mosaic,
    bool defaultsOnly = false,
    Size size = const Size(1180, 900),
    double textScale = 1,
    double keyboardInset = 0,
    Locale locale = const Locale('en'),
    Future<DerivativeRenderedCopy> Function(DerivativeRenderRequest request)?
    render,
    Future<DerivativeSource?> Function()? onChooseSource,
    List<DerivativeSource>? sources,
  }) async {
    addTearDown(saver.releaseAll);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboardInset);
    addTearDown(tester.view.reset);
    final preview = derivativePreviewImage();
    addTearDown(preview.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          derivativeCopySaverProvider.overrideWithValue(saver.saver),
          watermarkLogoServiceProvider.overrideWithValue(logoService),
        ],
        child: MaterialApp(
          locale: locale,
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
                onPressed: () => Navigator.of(context)
                    .push<String>(
                      MaterialPageRoute(
                        builder: (_) => DerivativeEditorScreen(
                          sources:
                              sources ??
                              [
                                for (var index = 0; index < images; index++)
                                  source(index),
                              ],
                          initialState:
                              state ?? derivativeEditorState(images: images),
                          initialTool: tool,
                          defaultsOnly: defaultsOnly,
                          onChooseSource: onChooseSource,
                          onSubmitBatch: submitted.add,
                          decodePreview:
                              (bytes, {requireStatic = false}) async =>
                                  preview.clone(),
                          renderCopy: (request, {cancellationToken}) async {
                            requests.add(request);
                            return await render?.call(request) ??
                                copyFor(request);
                          },
                        ),
                      ),
                    )
                    .then((value) {
                      result = value;
                      closed = true;
                    }),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await settle(tester);
    expect(find.byType(DerivativeEditorScreen), findsOneWidget);
  }

  static Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
    const Duration(milliseconds: 20),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 10),
  );

  static DerivativeEditorSession sessionOf(WidgetTester tester) => tester
      .widget<DerivativeEditorCanvas>(find.byType(DerivativeEditorCanvas))
      .session;

  static Finder get saveButton =>
      find.widgetWithIcon(FilledButton, Icons.save_alt);

  static Future<void> selectTool(
    WidgetTester tester,
    DerivativeEditorTool tool, {
    AppLocalizations? strings,
  }) async {
    final texts = strings ?? l10n;
    final segment = find.descendant(
      of: find.byType(SegmentedButton<DerivativeEditorTool>),
      matching: find.text(switch (tool) {
        DerivativeEditorTool.mosaic => texts.derivative_toolMosaic,
        DerivativeEditorTool.watermark => texts.derivative_toolWatermark,
      }),
    );
    // 大字号下分段按钮比面板宽，要先横向滚到可见处
    await tester.ensureVisible(segment);
    await tester.pumpAndSettle();
    await tester.tap(segment);
    await tester.pumpAndSettle();
  }

  /// 参数面板当前工具的滚动列表。
  static Finder get panelScrollable => find
      .descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is ListView &&
              widget.key is PageStorageKey<DerivativeEditorTool>,
        ),
        matching: find.byType(Scrollable),
      )
      .first;
}
