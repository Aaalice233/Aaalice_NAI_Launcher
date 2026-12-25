import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/webdav_multistatus_parser.dart';

void main() {
  const documents = {
    'Nextcloud':
        '<?xml version="1.0"?>\n'
        '<d:multistatus xmlns:d="DAV:" xmlns:s="http://sabredav.org/ns">'
        '<d:response><d:href>/dav/objects/</d:href><d:propstat><d:prop>'
        '<d:resourcetype><d:collection/></d:resourcetype>'
        '<d:getetag>&quot;dir&quot;</d:getetag></d:prop>'
        '<d:status>HTTP/1.1 200 OK</d:status></d:propstat>'
        '<d:propstat><d:prop><d:getcontentlength/></d:prop>'
        '<d:status>HTTP/1.1 404 Not Found</d:status></d:propstat></d:response>'
        '<d:response><d:href>/dav/objects/file</d:href><d:propstat><d:prop>'
        '<d:resourcetype/><d:getetag>&quot;tag&amp;1&quot;</d:getetag>'
        '<d:getcontentlength>42</d:getcontentlength></d:prop>'
        '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>'
        '</d:multistatus>',
    'Apache':
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<D:multistatus xmlns:D="DAV:" xmlns:ns0="DAV:">\n'
        '<D:response xmlns:lp1="DAV:">\n<D:href>/dav/objects/</D:href>\n'
        '<D:propstat>\n<D:prop>\n'
        '<lp1:resourcetype><D:collection/></lp1:resourcetype>\n'
        '<lp1:getetag>"dir"</lp1:getetag>\n</D:prop>\n'
        '<D:status>HTTP/1.1 200 OK</D:status>\n</D:propstat>\n</D:response>\n'
        '<D:response xmlns:lp1="DAV:">\n<D:href>/dav/objects/file</D:href>\n'
        '<D:propstat>\n<D:prop>\n<lp1:resourcetype/>\n'
        '<lp1:getetag>"tag&#38;1"</lp1:getetag>\n'
        '<lp1:getcontentlength>42</lp1:getcontentlength>\n</D:prop>\n'
        '<D:status>HTTP/1.1 200 OK</D:status>\n</D:propstat>\n</D:response>\n'
        '</D:multistatus>\n',
    'a default namespace':
        '<multistatus xmlns="DAV:">'
        '<response><href>/dav/objects/</href><propstat>'
        '<status>HTTP/2 200</status><prop><resourcetype><collection/>'
        '</resourcetype><getetag>"dir"</getetag></prop></propstat></response>'
        '<response><href> /dav/objects/file </href><propstat>'
        '<status>HTTP/2 200</status><prop><resourcetype></resourcetype>'
        '<getcontentlength> 42 </getcontentlength>'
        '<getetag><![CDATA["tag&1"]]></getetag></prop></propstat></response>'
        '</multistatus>',
  };

  for (final MapEntry(key: server, value: document) in documents.entries) {
    test('$server answers survive every chunk boundary', () {
      final bytes = utf8.encode(document);
      for (var chunk = 1; chunk <= bytes.length; chunk++) {
        expect(_parse(bytes, chunk: chunk), [
          '/dav/objects/ collection=true length=null etag="dir"',
          '/dav/objects/file collection=false length=42 etag="tag&1"',
        ], reason: 'chunks of $chunk bytes');
      }
    });
  }

  test('only the successful property set counts', () {
    expect(
      _parseText(
        _multistatus(
          '<d:href>/a</d:href>'
          '<d:propstat><d:prop><d:getetag>"denied"</d:getetag></d:prop>'
          '<d:status>HTTP/1.1 403 Forbidden</d:status></d:propstat>'
          '<d:propstat><d:prop><d:getetag>"granted"</d:getetag></d:prop>'
          '<d:status>HTTP/1.1 200 OK</d:status></d:propstat>',
        ),
      ),
      ['/a collection=null length=null etag="granted"'],
    );
    expect(
      _parseText(
        _multistatus(
          '<d:href>/b</d:href><d:status>HTTP/1.1 404 Not Found</d:status>',
        ),
      ),
      ['/b no properties'],
    );
  });

  test('foreign elements are not mistaken for WebDAV properties', () {
    expect(
      _parseText(
        _multistatus(
          '<d:propstat><d:prop>'
          '<d:owner><d:href>/principal</d:href></d:owner>'
          '<x:getetag xmlns:x="urn:other">"other"</x:getetag>'
          '<d:resourcetype><x:collection xmlns:x="urn:other"/></d:resourcetype>'
          '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>'
          '<d:href>/file</d:href>',
        ),
      ),
      ['/file collection=false length=null etag=null'],
    );
  });

  test('unusable documents are rejected as unreadable', () {
    final document = documents['Nextcloud']!;
    final cut = document.lastIndexOf('</d:multistatus>');
    for (final broken in [
      '',
      'busy',
      '<html><body>Sign in',
      document.substring(0, cut),
      document.substring(0, cut - 30),
      '$document<d:multistatus xmlns:d="DAV:"/>',
      document.replaceFirst('</d:propstat>', '</d:prop>'),
    ]) {
      expect(
        () => _parseText(broken),
        throwsA(isA<CloudUnreadableResponseException>()),
        reason: broken,
      );
    }
  });

  test('a resource that never ends is cut off', () {
    var received = 0;
    final parser = WebDavMultistatusParser((_) => true);
    parser.add(utf8.encode('<d:multistatus xmlns:d="DAV:"><d:response>'));

    expect(() {
      for (; received < 64; received++) {
        parser.add(utf8.encode('<d:href>${'a' * 8 * 1024}</d:href>'));
      }
    }, throwsA(isA<CloudUnreadableResponseException>()));
    expect(received, lessThan(16));
  });

  test('parsing ends when the listener needs nothing else', () {
    final seen = <String>[];
    final parser = WebDavMultistatusParser((resource) {
      seen.add(resource.href);
      return seen.length < 2;
    });
    final document = _multistatus(
      '<d:href>/1</d:href></d:response><d:response><d:href>/2</d:href>'
      '</d:response><d:response><d:href>/3</d:href>',
    );

    expect(parser.add(utf8.encode(document)), isFalse);
    expect(seen, ['/1', '/2']);
  });
}

String _multistatus(String response) =>
    '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
    '<d:response>$response</d:response></d:multistatus>';

List<String> _parseText(String document) => _parse(utf8.encode(document));

List<String> _parse(List<int> bytes, {int? chunk}) {
  final resources = <String>[];
  final parser = WebDavMultistatusParser((resource) {
    final properties = resource.properties;
    resources.add(
      properties == null
          ? '${resource.href} no properties'
          : '${resource.href} collection=${properties.isCollection} '
                'length=${properties.contentLength} etag=${properties.etag}',
    );
    return true;
  });
  final size = chunk ?? bytes.length;
  for (var start = 0; start < bytes.length; start += size) {
    final end = start + size;
    parser.add(bytes.sublist(start, end > bytes.length ? bytes.length : end));
  }
  parser.close();
  return resources;
}
