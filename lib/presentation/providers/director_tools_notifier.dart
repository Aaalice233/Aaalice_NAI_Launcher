import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/android_foreground_task_service.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/byte_content.dart';
import '../../core/utils/encoded_image_dimensions.dart';
import '../../core/services/anlas_calculator.dart';
import '../../core/services/pixel_snap/pixel_snap_options.dart';
import '../../core/services/pixel_snap/pixel_snap_progress.dart';
import '../../core/services/pixel_snap/pixel_snap_service.dart';
import '../../data/datasources/remote/nai_image_enhancement_api_service.dart';
import '../../data/models/director/director_emotion.dart';
import '../../data/models/director/director_prompt_params.dart';
import '../../data/models/director/director_tool_output.dart';
import '../../data/models/director/director_tool_type.dart';
import '../../data/services/auth_provider.dart';
import 'image_generation_provider.dart';
import 'subscription_provider.dart';

class DirectorToolsState {
  const DirectorToolsState({
    this.selectedTool = DirectorToolType.removeBackground,
    this.selectedEmotion = DirectorEmotion.neutral,
    this.colorizeParams = const DirectorPromptParams(),
    this.emotionParams = const DirectorPromptParams(),
    this.isRunning = false,
    this.results = const [],
    this.selectedResultIndex = 0,
    this.error,
    this.sourceImage,
    this.imageWidth = 0,
    this.imageHeight = 0,
    this.pixelSnap = const PixelSnapOptions(),
    this.progress,
    this.pixelSnapResult,
    this.errorCause,
    this.registration,
  });

  final DirectorToolType selectedTool;

  /// 只决定请求里的情绪关键词，与 [emotionParams] 的附加提示词互不覆盖。
  final DirectorEmotion selectedEmotion;
  final DirectorPromptParams colorizeParams;
  final DirectorPromptParams emotionParams;
  final bool isRunning;

  /// 本次运行的全部结果，按服务端返回顺序排列；只有背景移除会多于一张。
  final List<DirectorToolImage> results;
  final int selectedResultIndex;
  final String? error;
  final Uint8List? sourceImage;
  final int imageWidth;
  final int imageHeight;

  final PixelSnapOptions pixelSnap;

  /// 本地计算的进度，仅 Pixel Snap 运行时非空。
  final PixelSnapProgress? progress;

  /// Pixel Snap 的结果元信息，用于结果区展示像素块数与色数。
  final PixelSnapOutput? pixelSnapResult;

  /// 原始异常对象。UI 靠它把已知失败翻成本地化文案，[error] 只是兜底文本。
  final Object? errorCause;

  /// 最近一次运行的登记结局。打开着的页面监听它，
  /// 用 [DirectorToolsNotifier.takeRegistration] 取到的那个负责提示。
  final DirectorResultRegistration? registration;

  /// 当前工具自己的提示词与 defry；不接受这两项的工具为 null。
  DirectorPromptParams? get activePromptParams {
    switch (selectedTool) {
      case DirectorToolType.colorize:
        return colorizeParams;
      case DirectorToolType.fixEmotion:
        return emotionParams;
      case DirectorToolType.removeBackground:
      case DirectorToolType.extractLineArt:
      case DirectorToolType.toSketch:
      case DirectorToolType.declutter:
      case DirectorToolType.pixelSnap:
        return null;
    }
  }

  /// 只改写当前工具那份参数；不接受提示词的工具原样返回。
  DirectorToolsState withActivePromptParams(DirectorPromptParams params) {
    switch (selectedTool) {
      case DirectorToolType.colorize:
        return copyWith(colorizeParams: params);
      case DirectorToolType.fixEmotion:
        return copyWith(emotionParams: params);
      case DirectorToolType.removeBackground:
      case DirectorToolType.extractLineArt:
      case DirectorToolType.toSketch:
      case DirectorToolType.declutter:
      case DirectorToolType.pixelSnap:
        return this;
    }
  }

  /// 请求格式固定为 `情绪;;附加提示词`，附加提示词为空也保留分隔符。
  String get emotionRequestPrompt =>
      '${selectedEmotion.mood};;${emotionParams.prompt.trim()}';

  DirectorToolImage? get selectedResult {
    if (results.isEmpty) return null;
    return results[selectedResultIndex.clamp(0, results.length - 1)];
  }

  /// 预览、对比、回填源图与回传调用方统一使用当前选中的那张。
  Uint8List? get result => selectedResult?.bytes;

  int estimatedAnlasCost({bool isOpus = false}) {
    if (selectedTool.runsLocally) return 0;
    if (imageWidth == 0 || imageHeight == 0) return 0;
    return AnlasCalculator.calculateAugmentCost(
      width: imageWidth,
      height: imageHeight,
      isBgRemoval: selectedTool == DirectorToolType.removeBackground,
      isOpus: isOpus,
    );
  }

  DirectorToolsState copyWith({
    DirectorToolType? selectedTool,
    DirectorEmotion? selectedEmotion,
    DirectorPromptParams? colorizeParams,
    DirectorPromptParams? emotionParams,
    bool? isRunning,
    List<DirectorToolImage>? results,
    int? selectedResultIndex,
    String? error,
    Uint8List? sourceImage,
    int? imageWidth,
    int? imageHeight,
    PixelSnapOptions? pixelSnap,
    PixelSnapProgress? progress,
    PixelSnapOutput? pixelSnapResult,
    Object? errorCause,
    DirectorResultRegistration? registration,
    bool clearResult = false,
    bool clearError = false,
    bool clearProgress = false,
  }) {
    return DirectorToolsState(
      selectedTool: selectedTool ?? this.selectedTool,
      selectedEmotion: selectedEmotion ?? this.selectedEmotion,
      colorizeParams: colorizeParams ?? this.colorizeParams,
      emotionParams: emotionParams ?? this.emotionParams,
      isRunning: isRunning ?? this.isRunning,
      results: clearResult ? const [] : (results ?? this.results),
      selectedResultIndex: clearResult
          ? 0
          : (selectedResultIndex ?? this.selectedResultIndex),
      error: clearError ? null : (error ?? this.error),
      sourceImage: sourceImage ?? this.sourceImage,
      imageWidth: imageWidth ?? this.imageWidth,
      imageHeight: imageHeight ?? this.imageHeight,
      pixelSnap: pixelSnap ?? this.pixelSnap,
      progress: clearProgress ? null : (progress ?? this.progress),
      pixelSnapResult: clearResult
          ? null
          : (pixelSnapResult ?? this.pixelSnapResult),
      errorCause: clearError ? null : (errorCause ?? this.errorCause),
      registration: clearResult ? null : (registration ?? this.registration),
    );
  }
}

/// 一次结果登记中没能存进图库的结果序号，序号与 [DirectorToolsState.results] 对应。
@immutable
class DirectorResultRegistration {
  const DirectorResultRegistration({
    required this.tool,
    required this.total,
    required this.selectedIndex,
    this.failedIndices = const {},
  });

  final DirectorToolType tool;
  final int total;
  final int selectedIndex;
  final Set<int> failedIndices;

  int get failedCount => failedIndices.length;

  bool get succeeded => failedIndices.isEmpty;

  bool get allFailed => total > 0 && failedCount == total;

  bool get selectedFailed => failedIndices.contains(selectedIndex);
}

/// 从发起到结果登记完的一次运行。
class _DirectorRun {
  _DirectorRun(this.source);

  final Uint8List source;
  bool isSettled = false;
}

final directorToolsNotifierProvider =
    NotifierProvider<DirectorToolsNotifier, DirectorToolsState>(
      DirectorToolsNotifier.new,
    );

class DirectorToolsNotifier extends Notifier<DirectorToolsState> {
  @override
  DirectorToolsState build() => const DirectorToolsState();

  /// 还没返回结果的运行；有它在就不能再运行。
  _DirectorRun? _activeRun;

  /// 页面对应的运行。换图或再次运行后，旧运行的结果和提示都不再写到页面上。
  _DirectorRun? _shownRun;

  /// 每次打开都从默认参数开始，与官网关掉再打开工具弹窗一致。
  /// 例外是上次的运行还没返回或还没登记完：同一张图接着用它；
  /// 换了图则要等它返回才能再运行。
  Future<void> init(Uint8List sourceImage) async {
    final run = _shownRun;
    final source = state.sourceImage;
    if (run != null &&
        !run.isSettled &&
        source != null &&
        ByteContent.equals(source, sourceImage)) {
      return;
    }
    _shownRun = null;
    cancelRun();
    state = DirectorToolsState(
      sourceImage: sourceImage,
      isRunning: _activeRun != null,
    );
    await _resolveImageDimensions(sourceImage);
  }

  Future<void> _resolveImageDimensions(Uint8List bytes) async {
    try {
      final (w, h) = await readEncodedImageDimensions(
        await ui.ImmutableBuffer.fromUint8List(bytes),
      );
      state = state.copyWith(imageWidth: w, imageHeight: h);
    } catch (e) {
      AppLogger.d(
        'Failed to resolve director tool image dimensions: $e',
        'DirectorTools',
      );
    }
  }

  void selectTool(DirectorToolType tool) {
    state = state.copyWith(
      selectedTool: tool,
      clearResult: true,
      clearError: true,
    );
  }

  void updateDefry(int value) {
    _updateActivePromptParams((params) => params.copyWith(defry: value));
  }

  void updatePrompt(String value) {
    _updateActivePromptParams((params) => params.copyWith(prompt: value));
  }

  void selectEmotion(DirectorEmotion emotion) {
    if (emotion == state.selectedEmotion) return;
    state = state.copyWith(selectedEmotion: emotion);
  }

  void _updateActivePromptParams(
    DirectorPromptParams Function(DirectorPromptParams params) update,
  ) {
    final params = state.activePromptParams;
    if (params == null) return;
    state = state.withActivePromptParams(update(params));
  }

  /// 改参数不清结果：旧结果只是不再对应当前参数，本身仍然是一张有效输出。
  /// 与 [updateDefry]、[updatePrompt]、[selectEmotion] 保持一致，真正该清的是切换工具和重新运行。
  void updatePixelSnapOptions(PixelSnapOptions options) {
    state = state.copyWith(pixelSnap: options);
  }

  PixelSnapCancellation? _pixelSnapCancellation;

  /// 取消正在跑的 Pixel Snap。其它工具没有取消入口。
  void cancelRun() => _pixelSnapCancellation?.cancel();

  /// [adopt] 在这次运行有结果时登记它，页面已经关掉也照常调用；付费工具要到
  /// 登记完成才释放安卓前台服务，已扣点的结果切到后台也能保存。
  Future<void> runTool(
    DirectorToolsState request, {
    Future<void> Function()? adopt,
  }) async {
    final source = request.sourceImage;
    if (source == null || _activeRun != null) return;
    // 门禁只拦要发请求、要扣 Anlas 的工具，本机工具与马赛克/水印编辑器一样直接放行。
    if (!request.selectedTool.runsLocally &&
        !requireAuthenticatedAction(ref, AuthPromptReason.directorTools)) {
      return;
    }

    final run = _activeRun = _shownRun = _DirectorRun(source);
    state = request.copyWith(
      isRunning: true,
      clearError: true,
      clearResult: true,
      clearProgress: true,
    );
    try {
      await _execute(run, request, adopt);
    } finally {
      run.isSettled = true;
    }
  }

  Future<void> _execute(
    _DirectorRun run,
    DirectorToolsState request,
    Future<void> Function()? adopt,
  ) async {
    if (request.selectedTool == DirectorToolType.pixelSnap) {
      await _runPixelSnap(run, request.pixelSnap);
      if (state.result != null) await adopt?.call();
      return;
    }

    await ref.read(androidForegroundTaskServiceProvider).run(
      AndroidForegroundTask.imageProcessing,
      () async {
        final images = await _runRemoteTool(run, request);
        if (images.isEmpty) return;
        if (identical(run, _shownRun)) {
          await adopt?.call();
        } else {
          await _register(
            request.copyWith(results: images, selectedResultIndex: 0),
          );
        }
      },
    );
  }

  /// 结束 [run]；期间换了图时只解除占用，不把 [apply] 的内容写到新图上。
  void _finishRun(
    _DirectorRun run,
    DirectorToolsState Function(DirectorToolsState state) apply,
  ) {
    _activeRun = null;
    final next = identical(run, _shownRun) ? apply(state) : state;
    state = next.copyWith(isRunning: false, clearProgress: true);
  }

  Future<List<DirectorToolImage>> _runRemoteTool(
    _DirectorRun run,
    DirectorToolsState request,
  ) async {
    final source = run.source;
    try {
      final service = ref.read(naiImageEnhancementApiServiceProvider);

      final DirectorToolOutput output;
      switch (request.selectedTool) {
        case DirectorToolType.removeBackground:
          output = await service.removeBackground(source);
        case DirectorToolType.extractLineArt:
          output = await service.extractLineArt(source);
        case DirectorToolType.toSketch:
          output = await service.toSketch(source);
        case DirectorToolType.colorize:
          final params = request.colorizeParams;
          final prompt = params.prompt.trim();
          output = await service.colorize(
            source,
            prompt: prompt.isEmpty ? null : prompt,
            defry: params.defry,
          );
        case DirectorToolType.fixEmotion:
          output = await service.fixEmotion(
            source,
            prompt: request.emotionRequestPrompt,
            defry: request.emotionParams.defry,
          );
        case DirectorToolType.declutter:
          output = await service.declutter(source);
        case DirectorToolType.pixelSnap:
          // 走本机计算，这里只是让 switch 保持穷举。
          throw StateError('Pixel Snap runs locally');
      }

      _finishRun(
        run,
        (state) =>
            state.copyWith(results: output.images, selectedResultIndex: 0),
      );
      return output.images;
    } catch (e) {
      _finishRun(run, (state) => state.copyWith(error: e.toString()));
      return const [];
    } finally {
      ref
          .read(subscriptionNotifierProvider.notifier)
          .schedulePostBillingRefresh();
    }
  }

  /// Pixel Snap 走本机计算，不碰订阅也不触发计费刷新。
  Future<void> _runPixelSnap(_DirectorRun run, PixelSnapOptions options) async {
    final cancellation = PixelSnapCancellation();
    _pixelSnapCancellation = cancellation;
    try {
      final output = await ref
          .read(pixelSnapServiceProvider)
          .run(
            run.source,
            options,
            cancellation: cancellation,
            onProgress: (progress) {
              if (!state.isRunning) return;
              state = state.copyWith(progress: progress);
            },
          );
      _finishRun(
        run,
        (state) => state.copyWith(
          results: DirectorToolOutput.single(output.pngBytes).images,
          selectedResultIndex: 0,
          pixelSnapResult: output,
        ),
      );
    } on PixelSnapCancelledException {
      _finishRun(run, (state) => state);
    } catch (e) {
      _finishRun(
        run,
        (state) => state.copyWith(error: e.toString(), errorCause: e),
      );
    } finally {
      _pixelSnapCancellation = null;
    }
  }

  void selectResult(int index) {
    if (index < 0 || index >= state.results.length) return;
    if (index == state.selectedResultIndex) return;
    state = state.copyWith(selectedResultIndex: index);
  }

  /// 登记当前结果，并把结局写进状态供页面提示；期间换图或再次运行就不提示了。
  /// 工具和提示词取自发起时的 [request]，运行期间页面上的选择可能已经改了。
  Future<DirectorResultRegistration> registerResult(
    DirectorToolsState request,
  ) async {
    final run = _shownRun;
    final registration = await _register(
      request.copyWith(
        results: state.results,
        selectedResultIndex: state.selectedResultIndex,
      ),
    );
    if (identical(run, _shownRun)) {
      state = state.copyWith(registration: registration);
    }
    return registration;
  }

  DirectorResultRegistration? _takenRegistration;

  /// 取走还没提示过的登记结局。可能同时开着几个页面，只有第一个取的拿得到。
  DirectorResultRegistration? takeRegistration() {
    final registration = state.registration;
    if (identical(registration, _takenRegistration)) return null;
    return _takenRegistration = registration;
  }

  /// 每张结果都进历史和图库，与官网开自动下载时逐张保存一致；
  /// 某张失败不连累其余几张，失败的序号留给页面提示用户。
  Future<DirectorResultRegistration> _register(
    DirectorToolsState finished,
  ) async {
    final tool = finished.selectedTool;
    final results = finished.results;
    final selectedIndex = finished.selectedResultIndex;
    if (results.isEmpty) {
      return DirectorResultRegistration(
        tool: tool,
        total: 0,
        selectedIndex: selectedIndex,
      );
    }
    var saveParams = ref.read(generationParamsNotifierProvider);
    final userPrompt = finished.activePromptParams?.prompt ?? '';
    if (userPrompt.isNotEmpty) {
      saveParams = saveParams.copyWith(prompt: userPrompt);
    }
    final generation = ref.read(imageGenerationNotifierProvider.notifier);
    // 同一次处理的几张共用一个时刻，按时间命名时文件名只差后缀。
    final createdAt = DateTime.now();
    final failedIndices = <int>{};
    // 历史按登记先后倒排，逆序登记才能让第 0 张排在最前。
    for (var index = results.length - 1; index >= 0; index--) {
      final image = results[index];
      try {
        final savedPath = await generation.registerExternalImage(
          image.bytes,
          params: saveParams,
          saveToLocal: true,
          fileNameSuffix: image.fileNameSuffix,
          createdAt: createdAt,
          // 与 DLSS 增强、NovelAI 超分一致：加工结果顶替当前展示图，
          // 否则它只进历史，会排在仍占着当前区的原图下面。
          replaceCurrentDisplay: index == selectedIndex,
        );
        // 落盘失败只在保存层记日志，返回的路径为空是唯一信号。
        if (savedPath == null) failedIndices.add(index);
      } catch (error, stackTrace) {
        failedIndices.add(index);
        AppLogger.e(
          'Failed to register director tool result ${index + 1}',
          error,
          stackTrace,
          'DirectorTools',
        );
      }
    }
    return DirectorResultRegistration(
      tool: tool,
      total: results.length,
      selectedIndex: selectedIndex,
      failedIndices: Set.unmodifiable(failedIndices),
    );
  }

  void applyResultAsSource() {
    if (state.result == null) return;
    final newSource = state.result!;
    state = state.copyWith(
      sourceImage: newSource,
      clearResult: true,
      clearError: true,
    );
    _resolveImageDimensions(newSource);
  }

  void clearResult() {
    state = state.copyWith(clearResult: true, clearError: true);
  }
}
