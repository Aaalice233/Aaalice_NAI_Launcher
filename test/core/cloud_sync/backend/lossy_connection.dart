import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../virtual_clock.dart';

/// What becomes of the request during which the network goes away.
enum Loss {
  unsent('never reached the server'),
  unanswered('was carried out although its answer got lost', isDone: true),
  cutOff('was carried out although its answer broke off', isDone: true),
  halfStored('left half of its file behind');

  const Loss(this.description, {this.isDone = false});

  final String description;
  final bool isDone;
}

/// A network that goes away at a chosen request and comes back by [_clock].
class LossyConnection implements HttpClientAdapter {
  LossyConnection(this._api, this._clock);

  /// Android tries this long to reach a server unless the app sets a limit.
  static const _connectingWithoutLimit = Duration(minutes: 2, seconds: 7);

  final HttpClientAdapter _api;
  final VirtualClock _clock;
  final Expando<Duration> _sentAt = Expando();
  Duration _backAt = Duration.zero;
  bool Function(RequestOptions request)? _dropsAt;
  Loss _loss = Loss.unsent;
  Duration _outage = Duration.zero;

  /// Whether the network swallows everything while it is away. New connections
  /// run into their time limit, and existing ones go on once it is back.
  bool isSilent = false;

  /// Chooses files that the server refuses by closing the connection.
  bool Function(RequestOptions request)? refuses;

  /// Chooses answers that break off halfway although the network is there.
  bool Function(RequestOptions request)? cutsOff;

  /// Every request that the app has tried to send, in order.
  final List<RequestOptions> requests = [];

  /// The request during which the network went away.
  RequestOptions? lostRequest;

  bool get _isDown => _clock.now < _backAt;

  /// What the app has tried to send while the network was away, from the request
  /// on that got lost first.
  Iterable<RequestOptions> get sentOffline => requests
      .skipWhile((request) => !identical(request, lostRequest))
      .where((request) => _sentAt[request]! < _backAt);

  /// The time between each of [requests] and the next one.
  List<Duration> pausesBetween(Iterable<RequestOptions> requests) {
    final times = [for (final request in requests) _sentAt[request]!];
    return [
      for (var index = 1; index < times.length; index++)
        times[index] - times[index - 1],
    ];
  }

  void dropAt(
    bool Function(RequestOptions request) matches, {
    required Loss loss,
    Duration lasting = const Duration(seconds: 30),
  }) {
    _dropsAt = matches;
    _loss = loss;
    _outage = lasting;
    lostRequest = null;
    requests.clear();
  }

  void reconnect() {
    _backAt = Duration.zero;
    _dropsAt = null;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    _sentAt[options] = _clock.now;
    if (refuses?.call(options) ?? false) throw _brokenOff(options);
    if (_isDown) return _failToConnect(options);
    if (_dropsAt?.call(options) ?? false) {
      _dropsAt = null;
      _backAt = _clock.now + _outage;
      lostRequest = options;
      final answer = await _carryOut(options, requestStream, cancelFuture);
      if (answer == null || _loss != Loss.cutOff) throw _brokenOff(options);
      return _cutOff(options, answer);
    }
    final answer = await _api.fetch(options, requestStream, cancelFuture);
    // Answers that are still on their way are affected as well.
    await Future<void>.delayed(Duration.zero);
    if (_isDown) {
      if (!isSilent) throw _brokenOff(options);
      await _clock.sleep(_backAt - _clock.now);
    }
    return (cutsOff?.call(options) ?? false)
        ? _cutOff(options, answer)
        : answer;
  }

  /// The first half of [answer]. Without a body it gets lost as a whole.
  Future<ResponseBody> _cutOff(
    RequestOptions options,
    ResponseBody answer,
  ) async {
    final pieces = await answer.stream.toList();
    final bytes = Uint8List.fromList([for (final piece in pieces) ...piece]);
    if (bytes.isEmpty) throw _brokenOff(options);
    Stream<Uint8List> half() async* {
      yield Uint8List.sublistView(bytes, 0, bytes.length ~/ 2);
      throw const SocketException('Connection reset by peer');
    }

    return ResponseBody(half(), answer.statusCode, headers: answer.headers);
  }

  Future<ResponseBody?> _carryOut(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    switch (_loss) {
      case Loss.unsent:
        return _failToConnect(options);
      case Loss.unanswered || Loss.cutOff:
        return _api.fetch(options, requestStream, cancelFuture);
      case Loss.halfStored:
        final data = options.data;
        if (options.method != 'PUT' || data is! Uint8List) return null;
        options.data = Uint8List.sublistView(data, 0, data.length ~/ 2);
        final answer = await _api.fetch(options, requestStream, cancelFuture);
        options.data = data;
        return answer;
    }
  }

  Future<Never> _failToConnect(RequestOptions options) async {
    if (!isSilent) throw _brokenOff(options);
    final timeout = options.connectTimeout ?? _connectingWithoutLimit;
    await _clock.sleep(timeout);
    throw DioException.connectionTimeout(
      requestOptions: options,
      timeout: timeout,
    );
  }

  static DioException _brokenOff(RequestOptions options) =>
      DioException.connectionError(
        requestOptions: options,
        reason: 'connection lost',
      );

  @override
  void close({bool force = false}) => _api.close(force: force);
}
