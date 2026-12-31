import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/agent_wire_helpers.dart';

typedef _Event = ({String event, String data});

List<_Event> _decode(Uint8List bytes, int chunkSize) {
  final events = <_Event>[];
  final parser = AgentSseParser(
    onEvent: (event, data) => events.add((event: event, data: data)),
  );
  for (var i = 0; i < bytes.length; i += chunkSize) {
    final end = i + chunkSize < bytes.length ? i + chunkSize : bytes.length;
    parser.push(Uint8List.sublistView(bytes, i, end));
  }
  parser.close();
  return events;
}

Uint8List _utf8(String text) => Uint8List.fromList(utf8.encode(text));

// Ported from Pi 1.10.0 packages/ai/test/sse.test.ts.
void main() {
  test('gives the same events for every chunking and line ending', () {
    for (final separator in ['\n', '\r\n', '\r']) {
      final bytes = _utf8(
        [
          ': keepalive',
          'event: delta',
          'data: {"a":',
          'data:  "é"}',
          '',
          'data: tail',
        ].join(separator),
      );
      for (var chunkSize = 1; chunkSize <= bytes.length; chunkSize++) {
        expect(
          _decode(bytes, chunkSize),
          [
            (event: 'delta', data: '{"a":\n "é"}'),
            (event: '', data: 'tail'),
          ],
          reason: 'separator ${jsonEncode(separator)}, chunk $chunkSize',
        );
      }
    }
  });

  test('does not end an event at a CRLF split across chunks', () {
    final events = <_Event>[];
    final parser = AgentSseParser(
      onEvent: (event, data) => events.add((event: event, data: data)),
    );
    parser.push(_utf8('data: a\r'));
    expect(events, isEmpty);
    parser.push(_utf8('\ndata: b\r\n\r\n'));
    expect(events, [(event: '', data: 'a\nb')]);
  });

  test('does not carry an empty event name into the next event', () {
    expect(_decode(_utf8('event:\n\ndata: x\n\n'), 64), [
      (event: '', data: 'x'),
    ]);
  });

  test('drops comment lines of events without data', () {
    expect(_decode(_utf8(': ping\n\ndata: x\n\n'), 64), [
      (event: '', data: 'x'),
    ]);
  });
}
