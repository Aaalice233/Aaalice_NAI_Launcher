import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pub_semver/pub_semver.dart';

void main() {
  group('permission_handler_windows upstream migration', () {
    test('removes the obsolete in-repo override directory', () {
      expect(
        Directory('packages/permission_handler_windows').existsSync(),
        isFalse,
      );
    });

    test('pubspec.yaml no longer overrides permission_handler_windows', () {
      final pubspec = _readText('pubspec.yaml');

      expect(pubspec, isNot(contains('permission_handler_windows')));
    });

    test(
      'pubspec.lock resolves hosted permission_handler_windows >= 0.2.4',
      () {
        final lock = _readText('pubspec.lock');
        final entry = _lockEntry(lock, 'permission_handler_windows');

        expect(entry, contains('source: hosted'));
        expect(entry, contains('url: "https://pub.dev"'));

        final versionMatch = RegExp(
          r'version:\s*"([^"]+)"',
        ).firstMatch(entry);
        expect(versionMatch, isNotNull);

        final version = Version.parse(versionMatch!.group(1)!);
        expect(
          version >= Version(0, 2, 4),
          isTrue,
          reason:
              'Baseflow/flutter-permission-handler#1394 fix requires >= 0.2.4, got $version',
        );
      },
    );
  });
}

// Windows 检出启用 autocrlf 时工作区是 CRLF，CI 上是 LF
String _readText(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

String _lockEntry(String lock, String package) {
  final start = lock.indexOf('\n  $package:\n');
  expect(start, isNonNegative, reason: '$package missing from pubspec.lock');
  final next = lock.indexOf(RegExp(r'\n  [a-z0-9_]+:\n'), start + 1);
  return lock.substring(start, next < 0 ? lock.length : next);
}
