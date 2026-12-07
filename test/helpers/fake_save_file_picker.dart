import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

// ignore: implementation_imports
export 'package:file_picker/src/platform/file_picker_platform_interface.dart'
    show FilePickerPlatform;

typedef SaveFileRequest = ({String? fileName, List<String>? allowedExtensions});

/// Answers save and folder dialogs with fixed paths and records the requests.
class FakeSaveFilePicker extends FilePickerPlatform {
  FakeSaveFilePicker({this.savePath, this.directoryPath});

  String? savePath;
  String? directoryPath;
  final List<SaveFileRequest> saveRequests = [];

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    saveRequests.add((
      fileName: fileName,
      allowedExtensions: allowedExtensions,
    ));
    return savePath;
  }

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async => directoryPath;
}

/// Installs [picker] as [FilePickerPlatform.instance] until the current test ends.
void useFakeFilePicker(FilePickerPlatform picker) {
  FilePickerPlatform? original;
  try {
    original = FilePickerPlatform.instance;
  } catch (_) {
    original = null;
  }
  FilePickerPlatform.instance = picker;
  addTearDown(() {
    if (original != null) FilePickerPlatform.instance = original;
  });
}
