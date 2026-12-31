import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../../../core/utils/app_logger.dart';
import '../../../core/watermark/watermark_logo_service.dart';
import '../../../core/watermark/watermark_tone.dart';
import 'derivative_preview_images.dart';

/// 编辑期间的水印 Logo：新选的图先作草稿，设为默认后才保留，否则关闭编辑器时删除。
class WatermarkLogoDraft extends ChangeNotifier {
  WatermarkLogoDraft({
    required WatermarkLogoService service,
    required DerivativePreviewDecoder decode,
    required String? savedPath,
  }) : _service = service,
       _decode = decode,
       _savedPath = savedPath,
       _path = savedPath;

  static const _logTag = 'WatermarkLogoDraft';

  final WatermarkLogoService _service;
  final DerivativePreviewDecoder _decode;
  String? _savedPath;
  String? _path;
  Uint8List? _savedBytes;
  Uint8List? _bytes;
  ui.Image? _image;
  WatermarkLogoLuminance? _luminance;
  String? _draftPath;
  bool _disposed = false;

  String? get path => _path;

  /// 新选的 Logo 还没设为默认，关掉编辑器就没了。
  bool get hasUnsavedPick => _draftPath != null;
  Uint8List? get bytes => _bytes;
  ui.Image? get image => _image;
  WatermarkLogoLuminance? get luminance => _luminance;

  /// 已保存的 Logo 读不出来时留空，由面板提示重新选择。
  Future<void> load() async {
    final path = _savedPath;
    if (path == null) return;
    try {
      final bytes = await _service.readValidated(path);
      final image = await _decode(bytes);
      if (_savedPath == path) _savedBytes = bytes;
      if (_disposed || _path != path) {
        image.dispose();
        return;
      }
      _show(bytes, image);
    } on Object catch (error) {
      AppLogger.w('Saved watermark logo is unavailable: $error', _logTag);
    }
  }

  /// 用户取消选择时返回 false；导入失败抛出，已复制的文件会清掉。
  Future<bool> pick(String dialogTitle) async {
    final path = await _service.pickAndImport(dialogTitle: dialogTitle);
    if (path == null) return false;
    try {
      if (_disposed) {
        await _discard(path);
        return false;
      }
      final bytes = await _service.readValidated(path);
      final image = await _decode(bytes);
      if (_disposed) {
        image.dispose();
        await _discard(path);
        return false;
      }
      final previousDraft = _draftPath;
      _path = path;
      _draftPath = path;
      _show(bytes, image);
      if (previousDraft != null) await _discard(previousDraft);
      return true;
    } on Object {
      if (_draftPath != path) await _discard(path);
      rethrow;
    }
  }

  Future<void> restoreSaved() async {
    final draftPath = _draftPath;
    if (draftPath == null) return;
    final bytes = _savedBytes;
    final image = bytes == null ? null : await _decode(bytes);
    if (_disposed || _draftPath != draftPath) {
      image?.dispose();
      return;
    }
    _path = _savedPath;
    _draftPath = null;
    _show(bytes, image);
    await _discard(draftPath);
  }

  /// 当前 Logo 已写入默认设置，不再是草稿；返回被替换下来的旧文件。
  String? markSaved() {
    final previous = _savedPath;
    _savedPath = _path;
    _savedBytes = _bytes;
    _draftPath = null;
    notifyListeners();
    return previous == _path ? null : previous;
  }

  void _show(Uint8List? bytes, ui.Image? image) {
    _image?.dispose();
    _bytes = bytes;
    _image = image;
    _luminance = null;
    notifyListeners();
    if (bytes != null) unawaited(_measure(bytes));
  }

  Future<void> _measure(Uint8List bytes) async {
    try {
      final luminance = await WatermarkLogoLuminance.fromEncoded(bytes);
      if (_disposed || !identical(bytes, _bytes)) return;
      _luminance = luminance;
      notifyListeners();
    } on Object catch (error, stackTrace) {
      AppLogger.e(
        'Failed to measure watermark logo luminance',
        error,
        stackTrace,
        _logTag,
      );
    }
  }

  Future<void> _discard(String path) async {
    try {
      await _service.deleteManaged(path);
    } on Object catch (error, stackTrace) {
      AppLogger.e(
        'Failed to delete draft watermark logo',
        error,
        stackTrace,
        _logTag,
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _image?.dispose();
    final draftPath = _draftPath;
    if (draftPath != null) unawaited(_discard(draftPath));
    super.dispose();
  }
}
