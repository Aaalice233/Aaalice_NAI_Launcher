import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/data/models/precise_ref/precise_ref_library_entry.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/screens/precise_ref_library/precise_ref_library_screen.dart';

import '../../../helpers/fake_open_file_picker.dart';
import '../../../helpers/fake_save_file_picker.dart';

void main() {
  testWidgets('手机上能选到精准参考库的导出文件', (tester) async {
    final picker = FakeOpenFilePicker();
    useFakeFilePicker(picker);
    await _pumpLibrary(tester, _RecordingStorage());

    await _tapImport(tester);

    // 按扩展名筛选时，系统会忽略 naipreciseref，对应的文件选不到
    expect(picker.requests.single.type, FileType.any);
    expect(picker.requests.single.allowedExtensions, isNull);
  });

  testWidgets('跳过不支持的文件并提示，没有扩展名的图片仍按内容导入', (tester) async {
    final png = Uint8List.fromList(
      img.encodePng(img.Image(width: 2, height: 2)),
    );
    useFakeFilePicker(
      FakeOpenFilePicker([
        _pickedFile('paper.pdf', Uint8List.fromList(utf8.encode('%PDF-1.7'))),
        _pickedFile('reference.png', png),
        _pickedFile('1000000033', png),
      ]),
    );
    final storage = _RecordingStorage();
    await _pumpLibrary(tester, storage);

    await _tapImport(tester);

    expect(storage.imported, ['reference', '1000000033']);
    expect(find.textContaining('已跳过 1 个不支持的文件'), findsOneWidget);
    expect(find.text('已导入 2 张图片'), findsOneWidget);
    expect(find.textContaining('未能导入'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });
}

PlatformFile _pickedFile(String name, Uint8List bytes) =>
    PlatformFile(name: name, size: bytes.length, bytes: bytes);

Future<void> _pumpLibrary(
  WidgetTester tester,
  _RecordingStorage storage,
) async {
  await tester.binding.setSurfaceSize(const Size(1180, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preciseRefLibraryStorageServiceProvider.overrideWithValue(storage),
      ],
      child: const MaterialApp(
        locale: Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: PreciseRefLibraryScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapImport(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const Key('precise-ref-library-empty-import-button')),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
}

class _RecordingStorage extends PreciseRefLibraryStorageService {
  final List<String> imported = [];

  @override
  Future<List<PreciseRefLibraryEntry>> getAllEntries() async => const [];

  @override
  Uint8List? peekDisplayThumbnail(String id) => null;

  @override
  Future<Uint8List?> getDisplayThumbnail(
    String id, {
    bool Function()? isCancelled,
  }) async => null;

  @override
  Future<PreciseRefLibraryEntry> importFromBytes(
    Uint8List bytes, {
    required String name,
    PreciseRefType type = PreciseRefType.characterAndStyle,
    bool? preferSameOutfit,
    double strength = 1.0,
    double fidelity = 1.0,
  }) async {
    imported.add(name);
    return PreciseRefLibraryEntry(
      id: name,
      name: name,
      imagePath: '$name.png',
      createdAt: DateTime(2026),
    );
  }
}
