import 'dart:async';
import 'dart:io' as io;

import '../harness_types.dart';

/// harness/tools/file-mutation-queue.ts。

class _MutationQueueState {
  final Map<String, Future<void>> queues = {};
  Future<void> registration = Future.value();
}

final Map<ExecutionEnv, _MutationQueueState> _states = {};

_MutationQueueState _getState(ExecutionEnv env) {
  return _states.putIfAbsent(env, () => _MutationQueueState());
}

// 按平台大小写规则比较：尚不存在的文件没有真实路径，Windows 上 `a.txt` 与
// `A.txt` 否则会落进同一文件的两条队列（对齐 Pi 1.10.0 getPathComparisonKey，
// #8116、#13027）。只用于比较，不用于显示或访问文件。
String _pathComparisonKey(String path) =>
    io.Platform.isWindows ? path.toLowerCase() : path;

Future<String> _getMutationQueueKey(ExecutionEnv env, String path) async {
  final absolutePath = getOrThrow(await env.absolutePath(path));
  final canonicalPath = await env.canonicalPath(absolutePath);
  final canonical = canonicalPath.valueOrNull;
  if (canonical != null) {
    return _pathComparisonKey(canonical);
  }
  final error = canonicalPath.errorOrNull!;
  if (error.code == FileErrorCode.notFound ||
      error.code == FileErrorCode.notSupported) {
    return _pathComparisonKey(absolutePath);
  }
  throw error;
}

/// 首个路径是原样写法，解析失败即报错；其余只是查找可能选中的位置，解析不了
/// 就按字面位置排队，由查找报告它选中的位置有什么问题。
Future<Set<String>> _getMutationQueueKeys(
  ExecutionEnv env,
  List<String> paths,
) async => {
  await _getMutationQueueKey(env, paths.first),
  for (final path in paths.skip(1))
    await _getMutationQueueKey(
      env,
      path,
    ).catchError((Object _) => _pathComparisonKey(path)),
};

/// 串行化针对同一环境与规范路径的文件变更
/// 。
Future<T> withFileMutationQueue<T>(
  ExecutionEnv env,
  String path,
  Future<T> Function() fn,
) => withFileMutationQueues(env, [path], fn);

/// 与此前请求的、涉及 [paths] 中任一路径的变更按请求顺序串行，供在 [fn] 内
/// 才从多种写法中选定文件的工具使用（对齐 Pi 1.11.0）。互不相干的文件仍并行。
Future<T> withFileMutationQueues<T>(
  ExecutionEnv env,
  List<String> paths,
  Future<T> Function() fn,
) async {
  final state = _getState(env);
  // 登记本身也排队：解析队列键是异步的，否则先请求的变更可能后登记。
  final registration = state.registration.then((_) async {
    final keys = await _getMutationQueueKeys(env, paths);
    final currentQueue = Future.wait([
      for (final key in keys) state.queues[key] ?? Future<void>.value(),
    ]);
    final completer = Completer<void>();
    final chainedQueue = currentQueue.then((_) => completer.future);
    for (final key in keys) {
      state.queues[key] = chainedQueue;
    }
    return (
      keys: keys,
      currentQueue: currentQueue,
      chainedQueue: chainedQueue,
      releaseNext: completer.complete,
    );
  });
  state.registration = registration.then((_) {}, onError: (_) {});

  final (:keys, :currentQueue, :chainedQueue, :releaseNext) =
      await registration;
  await currentQueue;
  try {
    return await fn();
  } finally {
    releaseNext();
    for (final key in keys) {
      if (state.queues[key] == chainedQueue) {
        state.queues.remove(key);
      }
    }
  }
}
