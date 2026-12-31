import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/utils/import_file_selection.dart';
import 'package:path/path.dart' as p;

void main() {
  final png = Uint8List.fromList(img.encodePng(img.Image(width: 2, height: 2)));
  final text = Uint8List.fromList(utf8.encode('plain text'));

  testWidgets('扩展名不区分大小写，全部能导入时不提示', (tester) async {
    final context = await _pumpContext(tester);

    final files = await takeSupportedImportFiles(
      context,
      [_file('A.PNG', png), _file('b.NaiV4Vibe', text)],
      extensions: const ['png', 'naiv4vibe'],
    );
    await tester.pump();

    expect(files.map((file) => file.name), ['A.PNG', 'b.NaiV4Vibe']);
    expect(find.textContaining('已跳过'), findsNothing);
  });

  testWidgets('提示跳过的数量和可导入的格式', (tester) async {
    final context = await _pumpContext(tester);

    final files = await takeSupportedImportFiles(
      context,
      [_file('photo.png', png), _file('1000000033', png), _file('png', text)],
      extensions: const ['png', 'naiv4vibe'],
    );
    await tester.pump();

    expect(files.map((file) => file.name), ['photo.png']);
    expect(find.text('已跳过 2 个不支持的文件，可导入的格式：png, naiv4vibe'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('提示换行时不会拆开扩展名', (tester) async {
    final context = await _pumpContext(tester);
    const extensions = ['naiv4vibe', 'png', 'jpg', 'jpeg', 'webp', 'gif'];

    await takeSupportedImportFiles(context, [
      _file('notes.txt', text),
    ], extensions: extensions);
    await tester.pump();

    final message = tester.renderObject<RenderParagraph>(
      find.textContaining('已跳过'),
    );
    final painter = TextPainter(
      text: message.text,
      textDirection: TextDirection.ltr,
    );
    addTearDown(painter.dispose);
    final plainText = message.text.toPlainText();
    for (var width = 200.0; width <= 400; width += 10) {
      painter.layout(maxWidth: width);
      for (final extension in extensions) {
        final start = plainText.lastIndexOf(extension);
        final boxes = painter.getBoxesForSelection(
          TextSelection(
            baseOffset: start,
            extentOffset: start + extension.length,
          ),
        );
        expect(boxes, hasLength(1), reason: '$extension @ $width');
      }
    }
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('按内容识别图片时只看文件头', (tester) async {
    final context = await _pumpContext(tester);

    final files = await takeSupportedImportFiles(
      context,
      [
        _file('1000000033', png),
        _file('scan.jfif', Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])),
        _file('notes.txt', text),
        _file('empty', Uint8List(0)),
      ],
      extensions: const ['png'],
      detectImages: true,
    );
    await tester.pump();

    expect(files.map((file) => file.name), ['1000000033', 'scan.jfif']);
    expect(find.textContaining('已跳过 2 个不支持的文件'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('没有预读内容时从路径读取文件头', (tester) async {
    final context = await _pumpContext(tester);

    await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('import-selection-');
      try {
        final path = p.join(folder.path, '1000000033');
        await File(path).writeAsBytes(png);

        final files = await takeSupportedImportFiles(
          context,
          [PlatformFile(name: '1000000033', size: png.length, path: path)],
          extensions: const ['png'],
          detectImages: true,
        );

        expect(files, hasLength(1));
      } finally {
        await folder.delete(recursive: true);
      }
    });
  });
}

PlatformFile _file(String name, Uint8List bytes) =>
    PlatformFile(name: name, size: bytes.length, bytes: bytes);

Future<BuildContext> _pumpContext(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(
      locale: Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: SizedBox(key: ValueKey('anchor'))),
    ),
  );
  return tester.element(find.byKey(const ValueKey('anchor')));
}
