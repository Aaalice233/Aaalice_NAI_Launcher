import 'dart:io';

import 'package:path/path.dart' as p;

const String _mcpCliBaseName = 'nai_launcher_mcp';

/// The persistent path of a running Linux AppImage, outside its mount.
String? mcpAppImagePath(String? path) =>
    Platform.isLinux && path != null && p.posix.isAbsolute(path) ? path : null;

/// Absolute path of the bundled proxy or its AppImage entry point.
String resolveBundledMcpCliPath({
  String? executablePath,
  bool? isWindows,
  String? appImagePath,
}) {
  final windows = isWindows ?? Platform.isWindows;
  final image =
      appImagePath ??
      (executablePath == null
          ? mcpAppImagePath(Platform.environment['APPIMAGE'])
          : null);
  if (!windows && image != null && p.posix.isAbsolute(image)) return image;
  final context = windows ? p.windows : p.posix;
  final host = executablePath ?? Platform.resolvedExecutable;
  final name = windows ? '$_mcpCliBaseName.exe' : _mcpCliBaseName;
  return context.join(context.dirname(host), name);
}

/// Whether the bundled proxy is present; false during development runs.
bool bundledMcpCliExists({
  String? executablePath,
  bool? isWindows,
  String? appImagePath,
}) {
  return File(
    resolveBundledMcpCliPath(
      executablePath: executablePath,
      isWindows: isWindows,
      appImagePath: appImagePath,
    ),
  ).existsSync();
}
