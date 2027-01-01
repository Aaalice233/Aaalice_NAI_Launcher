import 'dart:io';

import 'package:dio/dio.dart';

/// Whether the network failed rather than the request, which may succeed as
/// soon as the network is back.
bool isConnectionLost(Object error) =>
    !isRefusedCertificate(error) &&
    switch (error) {
      DioException(
        type: DioExceptionType.connectionTimeout ||
            DioExceptionType.sendTimeout ||
            DioExceptionType.receiveTimeout ||
            DioExceptionType.connectionError,
      ) ||
      DioException(error: IOException()) ||
      IOException() => true,
      _ => false,
    };

/// Whether the certificate of the server does not hold. Dart reports this like
/// a handshake that broke off, but trying again does not change it.
bool isRefusedCertificate(Object? error) => switch (error) {
  DioException(type: DioExceptionType.badCertificate) => true,
  DioException(error: final cause) => isRefusedCertificate(cause),
  _ => '$error'.contains('CERTIFICATE_VERIFY_FAILED'),
};
