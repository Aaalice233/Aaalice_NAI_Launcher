import 'dart:async';
import 'dart:typed_data';

import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';

/// 记录登记进历史和图库的结果，不碰真实文件；[canSave] 为假时模拟落盘失败。
class RecordingImageRegistrar extends ImageGenerationNotifier {
  RecordingImageRegistrar({this.canSave = true});

  final bool canSave;
  final saved = <Uint8List>[];

  /// 非空时，写盘要等它完成。
  Completer<void>? writing;
  final prompts = <String>[];

  @override
  ImageGenerationState build() => const ImageGenerationState();

  @override
  Future<String?> registerExternalImage(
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
  }) async {
    saved.add(imageBytes);
    prompts.add(params.prompt);
    await writing?.future;
    return canSave ? 'gallery/${saved.length}.png' : null;
  }
}
