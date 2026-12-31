import 'dart:convert';

import 'package:xml/xml_events.dart';

import 'cloud_sync_backend.dart';

/// One `response` element of a WebDAV multistatus document.
class WebDavResource {
  const WebDavResource({required this.href, required this.properties});

  /// Empty when the server omitted it.
  final String href;

  /// Null unless the server reported a property set with status 200.
  final WebDavProperties? properties;
}

class WebDavProperties {
  const WebDavProperties({
    required this.isCollection,
    required this.contentLength,
    required this.etag,
  });

  /// Null when the server left out `resourcetype`.
  final bool? isCollection;

  /// Null when missing or not a number.
  final int? contentLength;

  /// Null when missing or empty.
  final String? etag;
}

class WebDavMalformedMultistatusException
    extends CloudUnreadableResponseException {
  const WebDavMalformedMultistatusException({super.cause})
    : super(
        CloudBackendErrorKind.invalidResponse,
        'WebDAV 返回了无法解析的 PROPFIND XML。',
      );
}

/// Parses a multistatus document while it arrives. Only the resource being
/// read is kept, so memory does not grow with the size of the collection.
class WebDavMultistatusParser {
  WebDavMultistatusParser(this._onResource) {
    final events = XmlEventDecoder(
      validateNesting: true,
      validateDocument: true,
      withParent: true,
      withNamespace: true,
    ).startChunkedConversion(_EventSink(_handle));
    _input = const Utf8Decoder(
      allowMalformed: true,
    ).startChunkedConversion(_WholeTokenSink(events));
  }

  static const maxResourceBytes = 64 * 1024;
  static final _succeeded = RegExp(r'HTTP/\S+\s+200(?:\s|$)');

  /// Returns false once no further resources are needed.
  final bool Function(WebDavResource resource) _onResource;
  late final ByteConversionSink _input;

  final List<_Node> _open = [];
  final StringBuffer _text = StringBuffer();
  var _bytesSinceResource = 0;
  var _stopped = false;

  String? _href;
  WebDavProperties? _properties;
  String? _status;
  _PropertyDraft? _draft;

  /// Returns false once the listener needs no further resources.
  bool add(List<int> bytes) {
    _bytesSinceResource += bytes.length;
    _parse(() => _input.add(bytes));
    if (_stopped) return false;
    if (_bytesSinceResource > maxResourceBytes) {
      throw const WebDavMalformedMultistatusException();
    }
    return true;
  }

  void close() => _parse(_input.close);

  static void _parse(void Function() step) {
    try {
      step();
    } on FormatException catch (error) {
      throw WebDavMalformedMultistatusException(cause: error);
    }
  }

  void _handle(List<XmlEvent> events) {
    for (final event in events) {
      if (_stopped) return;
      switch (event) {
        case XmlStartElementEvent():
          final node = _classify(event);
          _enter(node);
          if (event.isSelfClosing) {
            _leave(node);
          } else {
            _open.add(node);
          }
        case XmlEndElementEvent():
          _leave(_open.removeLast());
        case XmlTextEvent(:final value) || XmlCDATAEvent(:final value):
          if (_open.lastOrNull?.isText ?? false) _text.write(value);
      }
    }
  }

  _Node _classify(XmlStartElementEvent event) {
    final parent = _open.lastOrNull ?? _Node.outside;
    final unknown = parent == _Node.outside ? _Node.outside : _Node.ignored;
    final node = switch ((parent, event.localName)) {
      (_Node.outside, 'response') => _Node.response,
      (_Node.response, 'href') => _Node.href,
      (_Node.response, 'propstat') => _Node.propstat,
      (_Node.propstat, 'status') => _Node.status,
      (_Node.propstat, 'prop') => _Node.properties,
      (_Node.properties, 'resourcetype') => _Node.resourceType,
      (_Node.properties, 'getcontentlength') => _Node.contentLength,
      (_Node.properties, 'getetag') => _Node.etag,
      (_Node.resourceType, 'collection') => _Node.collection,
      _ => unknown,
    };
    if (node == unknown || event.namespaceUri == 'DAV:') return node;
    return unknown;
  }

  void _enter(_Node node) {
    if (node.isText) _text.clear();
    switch (node) {
      case _Node.response:
        _href = null;
        _properties = null;
      case _Node.propstat:
        _status = null;
        _draft = null;
      case _Node.properties:
        _draft ??= _PropertyDraft();
      case _Node.resourceType:
        _draft!.isCollection ??= false;
      case _Node.collection:
        _draft!.isCollection = true;
      default:
        break;
    }
  }

  void _leave(_Node node) {
    switch (node) {
      case _Node.href:
        _href ??= _text.toString().trim();
      case _Node.status:
        _status ??= _text.toString();
      case _Node.contentLength:
        _draft!.contentLength ??= int.tryParse(_text.toString().trim());
      case _Node.etag:
        final etag = _text.toString().trim();
        if (etag.isNotEmpty) _draft!.etag ??= etag;
      case _Node.propstat:
        if (_status case final status? when _succeeded.hasMatch(status)) {
          _properties ??= _draft?.build();
        }
      case _Node.response:
        _bytesSinceResource = 0;
        _stopped = !_onResource(
          WebDavResource(href: _href ?? '', properties: _properties),
        );
      default:
        break;
    }
  }
}

enum _Node {
  outside,
  response,
  href(isText: true),
  propstat,
  status(isText: true),
  properties,
  resourceType,
  collection,
  contentLength(isText: true),
  etag(isText: true),
  ignored;

  const _Node({this.isText = false});

  final bool isText;
}

class _PropertyDraft {
  bool? isCollection;
  int? contentLength;
  String? etag;

  WebDavProperties build() => WebDavProperties(
    isCollection: isCollection,
    contentLength: contentLength,
    etag: etag,
  );
}

class _EventSink implements Sink<List<XmlEvent>> {
  const _EventSink(this._onEvents);

  final void Function(List<XmlEvent> events) _onEvents;

  @override
  void add(List<XmlEvent> events) => _onEvents(events);

  @override
  void close() {}
}

/// Holds text back until the next `>`. The event decoder resolves entities per
/// chunk, so a `&quot;` cut in two would otherwise corrupt an ETag.
class _WholeTokenSink extends StringConversionSinkBase {
  _WholeTokenSink(this._target);

  final StringConversionSink _target;
  var _pending = '';

  @override
  void addSlice(String text, int start, int end, bool isLast) {
    final received = _pending + text.substring(start, end);
    final boundary = received.lastIndexOf('>') + 1;
    _pending = received.substring(boundary);
    if (boundary > 0) _target.add(received.substring(0, boundary));
    if (isLast) close();
  }

  @override
  void close() {
    if (_pending.isNotEmpty) _target.add(_pending);
    _pending = '';
    _target.close();
  }
}
