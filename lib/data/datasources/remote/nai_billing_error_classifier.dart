import 'package:dio/dio.dart';

/// Returns true only when [error] proves NovelAI rejected or never received
/// the request before any billable generation/enhancement work could start.
///
/// Transport timeouts after sending (e.g. `receiveTimeout`, `sendTimeout`),
/// mid-stream cancellations, and ambiguous 500/504 errors return false so
/// billing freshness still invalidates conservatively.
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
