import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// ZipDecoder 默认把损坏成员读成空内容，直接使用会把坏包当成成功
void main() {
  const allowedFile = 'lib/core/utils/verified_zip_decoder.dart';

  test('只有共享入口可以直接使用 ZipDecoder', () {
    final offenders = <String>[];

    for (final file in _sources()) {
      final path = file.path.replaceAll(r'\', '/');
      if (path == allowedFile) continue;
      for (final line in _zipDecoderLines(file.readAsStringSync())) {
        offenders.add('  $path:$line');
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          '改用 core/utils/verified_zip_decoder.dart 的 decodeVerifiedZip 或 '
          'decodeVerifiedZipStream，它们会核对结构、长度与 CRC：\n'
          '${offenders.join('\n')}',
    );
  });

  test('识别规则跳过注释，只命中代码里的 ZipDecoder(', () {
    expect(_zipDecoderLines('final a = ZipDecoder().decodeBytes(b);'), [1]);
    expect(_zipDecoderLines('final a = 1;\r\n  archive = ZipDecoder()\r\n'), [
      2,
    ]);
    expect(_zipDecoderLines('  // ZipDecoder() 默认宽松'), isEmpty);
    expect(_zipDecoderLines('decodeVerifiedZip(bytes)'), isEmpty);
    expect(_zipDecoderLines('GZipDecoder().decodeBytes(b)'), isEmpty);
  });
}

final _zipDecoderCall = RegExp(r'\bZipDecoder\s*\(');

// 行号从 1 开始；行注释里的提及不算
List<int> _zipDecoderLines(String source) {
  final lines = source.split('\n');
  final hits = <int>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final comment = line.indexOf('//');
    final code = comment < 0 ? line : line.substring(0, comment);
    if (_zipDecoderCall.hasMatch(code)) hits.add(i + 1);
  }
  return hits;
}

List<File> _sources() {
  final root = Directory('lib');
  expect(root.existsSync(), isTrue, reason: '未找到 lib，请在项目根运行测试');
  return root
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .where((file) => !file.path.endsWith('.g.dart'))
      .where((file) => !file.path.endsWith('.freezed.dart'))
      .toList();
}
