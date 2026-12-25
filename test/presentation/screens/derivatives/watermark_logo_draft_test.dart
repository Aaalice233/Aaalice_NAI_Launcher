import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/watermark/watermark_logo_service.dart';
import 'package:nai_launcher/presentation/screens/derivatives/watermark_logo_draft.dart';

import '../../../helpers/derivative_editor_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _LogoFiles files;

  Future<WatermarkLogoDraft> open({String? savedPath}) async {
    final draft = WatermarkLogoDraft(
      service: files,
      decode: (bytes, {requireStatic = false}) async =>
          derivativePreviewImage(),
      savedPath: savedPath,
    );
    await draft.load();
    return draft;
  }

  setUp(() => files = _LogoFiles({'saved.png', 'first.png', 'second.png'}));

  test('a picked logo is deleted again unless it was kept', () async {
    final draft = await open(savedPath: 'saved.png');
    expect(draft.hasUnsavedPick, isFalse);
    files.next = 'first.png';
    expect(await draft.pick('Choose'), isTrue);
    expect(draft.path, 'first.png');
    expect(draft.hasUnsavedPick, isTrue);

    files.next = 'second.png';
    await draft.pick('Choose');
    expect(files.names, {'saved.png', 'second.png'}, reason: '被换下的草稿不留');

    draft.dispose();
    await pumpEventQueue();
    expect(files.names, {'saved.png'});
  });

  test('keeping a logo hands back the file it replaced', () async {
    final draft = await open(savedPath: 'saved.png');
    expect(draft.markSaved(), isNull);
    files.next = 'first.png';
    await draft.pick('Choose');
    var changes = 0;
    draft.addListener(() => changes++);
    expect(draft.markSaved(), 'saved.png');
    expect(draft.hasUnsavedPick, isFalse);
    expect(changes, 1, reason: '关闭前是否要确认取决于它');
    draft.dispose();
    await pumpEventQueue();
    expect(files.names, contains('first.png'));
  });

  test('resetting returns to the saved logo', () async {
    final draft = await open(savedPath: 'saved.png');
    final savedBytes = draft.bytes;
    files.next = 'first.png';
    await draft.pick('Choose');
    expect(draft.bytes, isNot(same(savedBytes)));

    await draft.restoreSaved();
    expect(draft.path, 'saved.png');
    expect(draft.bytes, same(savedBytes));
    expect(draft.image, isNotNull);
    expect(files.names, isNot(contains('first.png')));
    draft.dispose();
  });

  test('cancelling or failing to pick leaves the logo as it was', () async {
    final draft = await open(savedPath: 'saved.png');
    expect(await draft.pick('Choose'), isFalse);

    files.next = 'broken.png';
    await expectLater(
      draft.pick('Choose'),
      throwsA(isA<WatermarkLogoException>()),
    );
    expect(draft.path, 'saved.png');
    expect(files.names, isNot(contains('broken.png')));
    draft.dispose();
  });

  test('a saved logo that disappeared leaves the layer empty', () async {
    final draft = await open(savedPath: 'gone.png');
    expect(draft.path, 'gone.png');
    expect(draft.bytes, isNull);
    expect(draft.image, isNull);
    draft.dispose();
  });

  test('closing the editor while importing drops the import', () async {
    final draft = await open();
    files.next = 'first.png';
    final gate = files.gate = Completer<void>();
    final picking = draft.pick('Choose');
    await pumpEventQueue();
    draft.dispose();
    gate.complete();
    expect(await picking, isFalse);
    expect(files.names, isNot(contains('first.png')));
  });
}

/// 只记文件名的 Logo 目录；不在 [names] 里的文件读不出来。
class _LogoFiles extends WatermarkLogoService {
  _LogoFiles(this.names);

  final Set<String> names;

  /// 下一次选择会导入的文件；为空表示用户取消。
  String? next;
  Completer<void>? gate;

  @override
  Future<String?> pickAndImport({String? dialogTitle}) async {
    final path = next;
    next = null;
    return path;
  }

  @override
  Future<Uint8List> readValidated(String path) async {
    await gate?.future;
    if (!names.contains(path)) {
      throw const WatermarkLogoException('missing');
    }
    return derivativeSourcePng();
  }

  @override
  Future<void> deleteManaged(String path) async => names.remove(path);
}
