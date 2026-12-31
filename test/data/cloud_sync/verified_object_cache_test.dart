import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/cloud_sync/verified_object_cache.dart';

void main() {
  late Directory root;
  late File file;
  late File legacyFile;
  late VerifiedObjectCache cache;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('verified-objects-');
    file = File('${root.path}/verified-remote-objects.txt');
    legacyFile = File('${root.path}/verified-remote-objects.json');
    cache = VerifiedObjectCache(root);
  });
  tearDown(() => root.delete(recursive: true));

  Future<void> writeLegacy(Map<String, String> proofs) =>
      legacyFile.writeAsString(jsonEncode({'version': 1, 'objects': proofs}));

  test('proofs added in several steps are read together', () async {
    expect(await cache.read(), isEmpty);

    await cache.append({_id('a'): 'proof a', _id('b'): 'old proof'});
    await cache.append({_id('b'): 'new proof'});

    expect(await cache.read(), {_id('a'): 'proof a', _id('b'): 'new proof'});
  });

  test(
    'proofs of earlier releases stay valid until the next cleanup',
    () async {
      await writeLegacy({_id('a'): 'old proof', _id('b'): 'proof b'});

      await cache.append({_id('a'): 'new proof'});
      expect(await cache.read(), {_id('a'): 'new proof', _id('b'): 'proof b'});

      await cache.replace({_id('a'): 'new proof'});
      expect(await cache.read(), {_id('a'): 'new proof'});
      expect(await legacyFile.exists(), isFalse);
    },
  );

  test('an interrupted write only loses its own line', () async {
    await cache.append({_id('a'): 'proof a', _id('b'): 'proof b'});
    final written = await file.readAsBytes();
    await file.writeAsBytes(written.sublist(0, written.length - 40));

    await cache.append({_id('c'): 'proof c'});

    final proofs = await cache.read();
    expect(proofs[_id('a')], 'proof a');
    expect(proofs[_id('b')], isNull);
    expect(proofs[_id('c')], 'proof c');
  });

  test('damaged files are ignored and usable again afterwards', () async {
    await legacyFile.writeAsString('{"version":1');
    await file.writeAsBytes([0xff, 0xfe, 0x0a, 0x20]);

    expect(await cache.read(), isEmpty);
    await cache.append({_id('a'): 'proof a'});
    expect(await cache.read(), {_id('a'): 'proof a'});
  });

  test('nothing is stored that could be read back differently', () async {
    await cache.append({
      _id('a'): 'two\nlines',
      _id('b'): '',
      _id('c'): 'x' * 2000,
      'not-an-object-id': 'proof',
      _id('d'): 'proof with spaces',
    });

    expect(await cache.read(), {_id('d'): 'proof with spaces'});
  });

  test('50,000 proofs are added in small steps without rereading', () async {
    final proofs = {
      for (var index = 0; index < 50000; index++) _id('$index'): 'proof $index',
    };
    final entries = proofs.entries.toList();
    for (var start = 0; start < entries.length; start += 500) {
      await cache.append(Map.fromEntries(entries.skip(start).take(500)));
    }

    expect(await cache.read(), proofs);
  });
}

String _id(String name) => sha256.convert(utf8.encode(name)).toString();
