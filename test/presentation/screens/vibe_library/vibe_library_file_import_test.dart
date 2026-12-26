import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_params_notifier.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_category_provider.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_provider.dart';
import 'package:nai_launcher/presentation/screens/vibe_library/vibe_import_controller.dart';
import 'package:nai_launcher/presentation/screens/vibe_library/vibe_library_screen.dart';
import 'package:nai_launcher/presentation/screens/vibe_library/vibe_library_screen_controller.dart';
import 'package:nai_launcher/presentation/screens/vibe_library/widgets/vibe_image_encode_dialog.dart';
import 'package:path/path.dart' as p;
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../../helpers/card_drop_test_utils.dart';
import '../../../helpers/fake_open_file_picker.dart';
import '../../../helpers/fake_save_file_picker.dart';

void main() {
  testWidgets('手机上从文件导入能选到 Vibe 文件', (tester) async {
    final picker = FakeOpenFilePicker();
    useFakeFilePicker(picker);
    await _pumpLibrary(tester);

    await _tapImport(tester);

    // 按扩展名筛选时，系统会忽略 naiv4vibe，对应的文件选不到
    expect(picker.requests.single.type, FileType.any);
    expect(picker.requests.single.allowedExtensions, isNull);
  });

  testWidgets('选的文件都不支持时给出提示', (tester) async {
    useFakeFilePicker(FakeOpenFilePicker([_textFile('notes.txt')]));
    await _pumpLibrary(tester);

    await _tapImport(tester);

    expect(find.textContaining('已跳过 1 个不支持的文件'), findsOneWidget);
    expect(find.text('正在导入...'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('混选时跳过不支持的文件，其余照常导入', (tester) async {
    final image = Uint8List.fromList(
      img.encodePng(img.Image(width: 2, height: 2)),
    );
    useFakeFilePicker(
      FakeOpenFilePicker([
        _textFile('notes.txt'),
        PlatformFile(name: 'raw.webp', size: image.length, bytes: image),
      ]),
    );
    await _pumpLibrary(tester);

    await _tapImport(tester);
    await tester.pump();

    expect(find.textContaining('已跳过 1 个不支持的文件'), findsOneWidget);
    expect(find.byType(VibeImageEncodeDialog), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  group('拖入', () {
    late Directory folder;
    late File notes;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('vibe-library-drop-');
      notes = File(p.join(folder.path, 'notes.txt'))
        ..writeAsStringSync('plain text');
    });
    tearDown(() => folder.deleteSync(recursive: true));

    testWidgets('不支持的文件时给出提示', (tester) async {
      await _dropPath(tester, notes.path);

      expect(find.textContaining('已跳过 1 个不支持的文件'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('文件夹时不提示里面混有的其他文件', (tester) async {
      await _dropPath(tester, folder.path);

      expect(find.textContaining('已跳过'), findsNothing);
    });
  });
}

PlatformFile _textFile(String name) {
  final bytes = Uint8List.fromList(utf8.encode('plain text'));
  return PlatformFile(name: name, size: bytes.length, bytes: bytes);
}

Future<void> _pumpLibrary(WidgetTester tester) =>
    _pumpHome(tester, const VibeLibraryScreen());

Future<void> _pumpHome(WidgetTester tester, Widget home) async {
  await tester.binding.setSurfaceSize(const Size(1400, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        shortcutConfigNotifierProvider.overrideWith(
          _DefaultShortcutConfigNotifier.new,
        ),
        generationParamsNotifierProvider.overrideWith(_IdleParamsNotifier.new),
        vibeLibraryNotifierProvider.overrideWith(_EmptyLibraryNotifier.new),
        vibeLibraryCategoryNotifierProvider.overrideWith(
          _EmptyCategoryNotifier.new,
        ),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: home,
      ),
    ),
  );
  await tester.pump();
}

Future<void> _dropPath(WidgetTester tester, String path) async {
  final screenController = VibeLibraryScreenController(onSearch: (_) async {});
  addTearDown(screenController.dispose);
  late VibeImportController imports;
  await _pumpHome(
    tester,
    Consumer(
      builder: (context, ref, _) {
        imports = VibeImportController(
          ref: ref,
          screenController: screenController,
          context: () => context,
          mounted: () => context.mounted,
        );
        return const SizedBox();
      },
    ),
  );
  final session = TestCardDropSession([
    TestCardDropItem(
      localData: {'source': 'gallery_internal', 'path': path},
      formats: const [Formats.fileUri],
    ),
  ]);
  addTearDown(session.dispose);

  // 读取路径类型是真实文件操作
  await tester.runAsync(
    () => imports.importDrop(
      PerformDropEvent(
        session: session,
        position: testCardDropPosition,
        acceptedOperation: DropOperation.copy,
      ),
    ),
  );
  await tester.pump();
}

Future<void> _tapImport(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('vibe-library-empty-import')));
  await tester.pump();
  await tester.pump();
}

class _IdleParamsNotifier extends GenerationParamsNotifier {
  @override
  ImageParams build() => const ImageParams();
}

class _EmptyLibraryNotifier extends VibeLibraryNotifier {
  @override
  VibeLibraryState build() => const VibeLibraryState();

  @override
  Future<void> initialize() async {}
}

class _EmptyCategoryNotifier extends VibeLibraryCategoryNotifier {
  @override
  VibeLibraryCategoryState build() => const VibeLibraryCategoryState();
}

class _DefaultShortcutConfigNotifier extends ShortcutConfigNotifier {
  @override
  Future<ShortcutConfig> build() async => ShortcutConfig.createDefault();
}
