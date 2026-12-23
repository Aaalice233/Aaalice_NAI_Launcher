import '../../abort_signal.dart';
import '../harness_types.dart';

/// 文件工具如何把模型给出的路径变成要处理的文件（对齐 Pi 1.11.0）：写入
/// 严格按原样写法；读取先按原样写法，找不到才换写法。

/// 命中文件的写法（原样写法或由它变化而来）与所在位置。
typedef ToolPath = ({String spelling, String absolutePath});

final RegExp _unicodeSpaces = RegExp(
  r'[\u00A0\u2000-\u200A\u202F\u205F\u3000]',
);

/// `write` 新建或覆盖的位置，与 [path] 的写法完全一致。
Future<String> resolveWriteToolPath(
  ExecutionEnv env,
  String path, [
  AbortSignal? signal,
]) async {
  return getOrThrow(await env.absolutePath(path, signal));
}

/// [path] 指向已有文件时依次尝试的写法：原样写法在前，然后把 Unicode 空格
/// 换成普通空格。文件名真的带全角空格时按原样命中，模型误打空格时仍能找到。
///
/// Pi 还会尝试 macOS 截图名的窄空格、NFD 重音与弯引号；启动器约定“返回什么
/// 就精确读取什么”（#173），不做这类排版猜测。
List<String> readToolPathSpellings(String path) =>
    <String>{path, path.replaceAll(_unicodeSpaces, ' ')}.toList();

/// `read`、`edit` 处理的已有文件：[readToolPathSpellings] 中第一个存在的写法。
///
/// 都不存在，或只有一种写法（不查询）时返回原样写法，由打开操作报告原因。
Future<ToolPath> resolveReadToolPath(
  ExecutionEnv env,
  String path, [
  AbortSignal? signal,
]) async {
  final spellings = readToolPathSpellings(path);
  final missing = <ToolPath>[];
  for (final spelling in spellings) {
    final candidate = (
      spelling: spelling,
      absolutePath: await resolveWriteToolPath(env, spelling, signal),
    );
    if (spellings.length == 1 ||
        getOrThrow(await env.exists(candidate.absolutePath, signal))) {
      return candidate;
    }
    missing.add(candidate);
  }
  return missing.first;
}

/// 内置执行工具所需的文件系统与 shell 上下文
/// 。
class ExecutionToolContext {
  const ExecutionToolContext({required this.env});

  final ExecutionEnv env;
}
