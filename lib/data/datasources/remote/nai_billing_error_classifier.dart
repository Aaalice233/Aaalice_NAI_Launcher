import 'package:dio/dio.dart';

/// Whether [error] proves NovelAI rejected or never received the request, so
/// nothing can have been billed. Anything ambiguous counts as billed.
bool isDefinitelyUnbilledDioError(DioException error) {
  switch (error.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.connectionError:
    case DioExceptionType.badCertificate:
      return true;
    case DioExceptionType.badResponse:
      final statusCode = error.response?.statusCode;
      if (statusCode == null) return false;
      if (statusCode >= 400 && statusCode < 500) return true;
      return const {
        502,
        503,
        520,
        521,
        522,
        523,
        525,
        526,
      }.contains(statusCode);
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.transformTimeout:
    case DioExceptionType.cancel:
    case DioExceptionType.unknown:
      return false;
  }
}
