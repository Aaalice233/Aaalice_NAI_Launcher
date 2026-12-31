import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/presentation/agent_chat/services/execution_toolbox.dart';

void main() {
  late Directory tmp;
  late List<AgentTool> tools;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('execution_toolbox_test');
    tools = ExecutionToolbox(tmp.path).tools();
  });

  tearDown(() async {
    if (await tmp.exists()) {
      await tmp.delete(recursive: true);
    }
  });

  AgentTool tool(String name) => tools.firstWhere((t) => t.name == name);

  String textOf(AgentToolResult result) => result.content
      .whereType<ToolResultTextContent>()
      .map((c) => c.text)
      .join();

  test('exposes only the read tool (write/edit/bash disabled)', () {
    expect(tools.map((t) => t.name), ['read']);
    final properties = tool('read').parameters['properties'] as Map;
    expect(properties['offset'], containsPair('type', 'integer'));
    expect(properties['offset'], containsPair('minimum', 1));
    expect(properties['limit'], containsPair('type', 'integer'));
    expect(properties['limit'], containsPair('minimum', 1));
    expect(properties['character_offset'], containsPair('minimum', 0));
  });

  test('read round-trips via workspace-relative path', () async {
    final file = File(
      '${tmp.path}${Platform.pathSeparator}notes'
      '${Platform.pathSeparator}prompt.txt',
    );
    await file.create(recursive: true);
    await file.writeAsString('masterpiece, best quality');

    final readResult = await tool(
      'read',
    ).execute('t2', {'path': 'notes/prompt.txt'});
    expect(textOf(readResult), contains('masterpiece, best quality'));
  });

  test('read of missing file surfaces an error result', () async {
    await expectLater(
      tool('read').execute('t6', {'path': 'no_such_file.txt'}),
      throwsA(isA<Object>()),
    );
  });

  for (final name in [
    '@artist/image notes.txt',
    '会議\u3000メモ/a.txt',
    'my\u00A0notes.txt',
  ]) {
    test('read opens the path exactly as written: $name', () async {
      final file = File('${tmp.path}/$name');
      await file.create(recursive: true);
      await file.writeAsString('as written');
      // The file the path used to be rewritten to must not win.
      final rewritten = name.replaceAll(RegExp('^@|[\u00A0\u3000]'), ' ');
      final sibling = File('${tmp.path}/${rewritten.trimLeft()}');
      await sibling.create(recursive: true);
      await sibling.writeAsString('sibling');

      final result = await tool('read').execute('exact', {'path': name});

      expect(textOf(result), 'as written');
    });
  }

  test('read still finds a plain-space name from a Unicode space', () async {
    await File('${tmp.path}/会議 メモ.txt').writeAsString('memo');

    final result = await tool(
      'read',
    ).execute('fallback', {'path': '会議\u3000メモ.txt'});

    expect(textOf(result), 'memo');
  });

  test('read never guesses a typographic filename variant', () async {
    await File(
      '${tmp.path}${Platform.pathSeparator}model’s image.png',
    ).writeAsBytes(const [1, 2, 3]);

    await expectLater(
      tool('read').execute('t6-exact', {'path': "model's image.png"}),
      throwsA(isA<Object>()),
    );
  });

  test('read rejects parent traversal outside the workspace', () async {
    final outside = File(
      '${tmp.parent.path}${Platform.pathSeparator}outside-${tmp.path.hashCode}.txt',
    );
    await outside.writeAsString('private');
    addTearDown(() async {
      if (await outside.exists()) await outside.delete();
    });

    await expectLater(
      tool('read').execute('t7', {
        'path': '..${Platform.pathSeparator}${outside.uri.pathSegments.last}',
      }),
      throwsA(isA<Object>()),
    );
  });

  test('full access explicitly permits files outside the workspace', () async {
    final outside = File(
      '${tmp.parent.path}${Platform.pathSeparator}outside-full-${tmp.path.hashCode}.txt',
    );
    await outside.writeAsString('explicit access');
    addTearDown(() async {
      if (await outside.exists()) await outside.delete();
    });
    final fullAccessTool = ExecutionToolbox(
      tmp.path,
      allowOutsideWorkspace: true,
    ).tools().single;

    final result = await fullAccessTool.execute('t8', {'path': outside.path});
    expect(textOf(result), contains('explicit access'));
  });

  test('read rejects a symlink that escapes the workspace', () async {
    final outsideDir = await Directory.systemTemp.createTemp('agent-outside');
    final outsideFile = File(
      '${outsideDir.path}${Platform.pathSeparator}secret.txt',
    );
    await outsideFile.writeAsString('secret');
    addTearDown(() async {
      if (await outsideDir.exists()) await outsideDir.delete(recursive: true);
    });
    final link = Link('${tmp.path}${Platform.pathSeparator}escape');
    try {
      await link.create(outsideDir.path);
    } on FileSystemException {
      return;
    }

    await expectLater(
      tool('read').execute('t9', {'path': 'escape/secret.txt'}),
      throwsA(isA<Object>()),
    );
  });

  test('read rejects files above the in-memory safety limit', () async {
    final large = File('${tmp.path}${Platform.pathSeparator}large.txt');
    await large.open(mode: FileMode.write).then((handle) async {
      await handle.truncate(20 * 1024 * 1024 + 1);
      await handle.close();
    });

    await expectLater(
      tool('read').execute('t10', {'path': 'large.txt'}),
      throwsA(
        predicate<Object>(
          (error) => error.toString().contains('exceeds the 20.0MB read limit'),
        ),
      ),
    );
  });

  test('read reports unsupported BMP conversion as an error result', () async {
    final bmp = File('${tmp.path}${Platform.pathSeparator}image.bmp');
    final bytes = List<int>.filled(30, 0)
      ..[0] = 0x42
      ..[1] = 0x4d
      ..[2] = 30
      ..[10] = 26
      ..[14] = 12
      ..[22] = 1
      ..[24] = 24;
    await bmp.writeAsBytes(bytes);

    final result = await tool('read').execute('t11', {'path': 'image.bmp'});

    expect(textOf(result), startsWith('Read image file image.bmp [image/bmp]'));
    expect(textOf(result), contains('Image omitted'));
    expect(result.isError, isTrue);
  });

  test(
    'read chunks a very long line without suggesting unavailable bash',
    () async {
      final file = File('${tmp.path}${Platform.pathSeparator}long-line.txt');
      await file.writeAsString(List.filled(60 * 1024, 'a').join());

      final first = await tool(
        'read',
      ).execute('long-first', {'path': 'long-line.txt'});
      final second = await tool('read').execute('long-second', {
        'path': 'long-line.txt',
        'offset': 1,
        'character_offset': 50 * 1024,
      });

      expect(textOf(first), contains('character_offset=51200'));
      expect(textOf(first), isNot(contains('bash')));
      expect(textOf(second), hasLength(10 * 1024));
    },
  );

  test('read constrains high-resolution image attachments', () async {
    final file = File('${tmp.path}${Platform.pathSeparator}large-image.png');
    final source = img.Image(width: 2048, height: 128);
    await file.writeAsBytes(img.encodePng(source));

    final result = await tool(
      'read',
    ).execute('large-image', {'path': 'large-image.png'});
    final imageContent = result.content
        .whereType<ToolResultImageContent>()
        .single
        .image;
    final decoded = img.decodeImage(
      base64Decode(imageContent.source.base64Data!),
    );

    expect(result.isError, isFalse);
    expect(
      textOf(result),
      startsWith('Read image file large-image.png [image/'),
    );
    expect(textOf(result), contains('1536px'));
    expect(result.details['files'], [file.absolute.path]);
    expect(decoded, isNotNull);
    expect(decoded!.width, lessThanOrEqualTo(1536));
    expect(decoded.height, lessThanOrEqualTo(1536));
  });
}
