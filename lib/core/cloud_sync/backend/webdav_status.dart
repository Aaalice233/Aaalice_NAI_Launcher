import 'cloud_sync_backend.dart';

CloudBackendErrorKind webDavErrorKind(int status) => switch (status) {
  401 => CloudBackendErrorKind.authentication,
  403 => CloudBackendErrorKind.authorization,
  404 => CloudBackendErrorKind.notFound,
  409 || 412 => CloudBackendErrorKind.conflict,
  413 => CloudBackendErrorKind.payloadTooLarge,
  429 => CloudBackendErrorKind.rateLimited,
  507 => CloudBackendErrorKind.quota,
  _ => CloudBackendErrorKind.invalidResponse,
};
