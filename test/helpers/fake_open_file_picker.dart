import 'package:file_picker/file_picker.dart';

typedef OpenFileRequest = ({
  FileType type,
  List<String>? allowedExtensions,
  bool allowMultiple,
  bool withData,
  bool allowCompression,
  int compressionQuality,
});

/// Answers open dialogs with fixed files and records the requests.
class FakeOpenFilePicker extends FilePicker {
  FakeOpenFilePicker([List<PlatformFile>? files])
    : result = files == null ? null : FilePickerResult(files);

  final FilePickerResult? result;
  final List<OpenFileRequest> requests = [];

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
  }) async {
    requests.add((
      type: type,
      allowedExtensions: allowedExtensions,
      allowMultiple: allowMultiple,
      withData: withData,
      allowCompression: allowCompression,
      compressionQuality: compressionQuality,
    ));
    return result;
  }
}
