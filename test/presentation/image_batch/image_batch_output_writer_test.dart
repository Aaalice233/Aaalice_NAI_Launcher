import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';
import 'package:nai_launcher/core/derivatives/derivative_render.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_output_writer.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_copy_saver.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_source.dart';

import '../../helpers/pending_derivative_copy_saver.dart';

void main() {
  final sourceBytes = Uint8List.fromList([1]);
  final copy = DerivativeRenderedCopy(
    bytes: Uint8List.fromList([2]),
    fileName: 'photo_upscaled_redacted.png',
    kinds: const {DerivativeKind.mosaic},
    processing: '_upscaled',
    width: 20,
    height: 10,
    metadataPreserved: true,
  );
  late PendingDerivativeCopySaver saver;
  late _RecordingGeneration generation;
  late bool leftOutOfHistory;

  Future<String> save({
    bool addsToHistory = true,
    List<GeneratedImage> history = const [],
    Object? registerError,
  }) async {
    saver = PendingDerivativeCopySaver();
    addTearDown(saver.releaseAll);
    generation = _RecordingGeneration(history, registerError);
    final container = ProviderContainer(
      overrides: [
        derivativeCopySaverProvider.overrideWithValue(saver.saver),
        imageGenerationNotifierProvider.overrideWith(() => generation),
      ],
    );
    addTearDown(container.dispose);
    final (:output, followUp: _) = await container
        .read(imageBatchOutputWriterProvider)
        .save(
          copy: copy,
          source: DerivativeSource.memory(
            bytes: sourceBytes,
            fileName: 'photo.png',
            filePath: 'gallery/original.png',
          ),
          sourceBytes: sourceBytes,
          addsToHistory: addsToHistory,
        );
    expect((output.width, output.height), (20, 10));
    leftOutOfHistory = output.leftOutOfHistory;
    return output.path;
  }

  GeneratedImage image(
    String id, {
    String? filePath,
    GeneratedImageKind kind = GeneratedImageKind.completed,
  }) => GeneratedImage(
    id: id,
    bytes: sourceBytes,
    width: 1,
    height: 1,
    filePath: filePath,
    kind: kind,
  );
  List<GeneratedImage> fullHistory({required GeneratedImage oldest}) => [
    for (
      var index = 1;
      index < GenerationResultLifecycleService.historyLimit;
      index++
    )
      image('image$index', filePath: 'image$index.png'),
    oldest,
  ];

  test(
    'the written file joins the history without taking over the preview',
    () async {
      final path = await save();
      expect(path, saver.outputPathFor('photo_upscaled_redacted.png'));
      final (linkedPath, originalPath, kinds) = saver.registrations.single;
      expect((linkedPath, originalPath), (path, 'gallery/original.png'));
      expect(kinds, {DerivativeKind.mosaic});

      final entry = generation.registrations.single;
      expect(entry.bytes, same(copy.bytes));
      expect(entry.comparison, same(sourceBytes));
      expect(entry.fileNameSuffix, '_upscaled_redacted');
      expect(entry.touchesPreview, isFalse);
      expect(entry.savesAgain, isFalse);
      expect(entry.embedNaiMetadata, isFalse);
      expect(generation.restoredBeforeRegistering, isTrue);
      expect(entry.filePath, path, reason: '一次登记带上路径，历史只写一遍');
      expect(leftOutOfHistory, isFalse);
    },
  );

  test('gallery batches leave the history alone', () async {
    await save(addsToHistory: false);
    expect(generation.registrations, isEmpty);
    expect(generation.restoreCalls, 0);
    expect(leftOutOfHistory, isFalse);
  });

  test('a full history never drops an image that can still be saved', () async {
    for (final replaceable in [
      image('saved', filePath: 'saved.png'),
      image('failed', kind: GeneratedImageKind.failedStreamSnapshot),
    ]) {
      await save(history: fullHistory(oldest: replaceable));
      expect(generation.registrations, hasLength(1), reason: replaceable.id);
      expect(leftOutOfHistory, isFalse, reason: replaceable.id);
    }

    final path = await save(history: fullHistory(oldest: image('unsaved')));
    expect(generation.registrations, isEmpty);
    expect(saver.writes, [path]);
    expect(leftOutOfHistory, isTrue);
  });

  test('a history failure does not undo the saved file', () async {
    final path = await save(registerError: StateError('history'));
    expect(saver.writes, [path]);
    expect(leftOutOfHistory, isTrue);
  });
}

typedef _Registration = ({
  Uint8List bytes,
  Uint8List? comparison,
  String fileNameSuffix,
  bool touchesPreview,
  bool savesAgain,
  bool embedNaiMetadata,
  String? filePath,
});

class _RecordingGeneration extends ImageGenerationNotifier {
  _RecordingGeneration(this._history, this._registerError);

  final List<GeneratedImage> _history;
  final Object? _registerError;
  final registrations = <_Registration>[];
  int restoreCalls = 0;
  bool restoredBeforeRegistering = false;

  @override
  ImageGenerationState build() => ImageGenerationState(history: _history);

  @override
  Future<void> ensureGenerationHistoryRestored() async => restoreCalls++;

  @override
  Future<GeneratedImage?> registerExternalImageEntry(
    Uint8List imageBytes, {
    required ImageParams params,
    int? width,
    int? height,
    Uint8List? comparisonSourceImage,
    bool saveToLocal = false,
    String? saveDirectoryPath,
    bool syncToGalleryIndex = true,
    bool addToDisplay = false,
    bool replaceCurrentDisplay = false,
    bool embedNaiMetadata = true,
    String fileNameSuffix = '',
    DateTime? createdAt,
    String? filePath,
  }) async {
    if (_registerError case final error?) throw error;
    restoredBeforeRegistering = restoreCalls > 0;
    registrations.add((
      bytes: imageBytes,
      comparison: comparisonSourceImage,
      fileNameSuffix: fileNameSuffix,
      touchesPreview: addToDisplay || replaceCurrentDisplay,
      savesAgain: saveToLocal,
      embedNaiMetadata: embedNaiMetadata,
      filePath: filePath,
    ));
    return GeneratedImage(
      id: 'registered',
      bytes: imageBytes,
      width: 20,
      height: 10,
    );
  }
}
