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

/// 串行化针对同一环境与规范路径的文件变更
/// 。
Future<T> withFileMutationQueue<T>(
  ExecutionEnv env,
  String path,
  Future<T> Function() fn,
) async {
  final state = _getState(env);

  Future<({String key, Future<void> currentQueue, Future<void> chainedQueue,
      void Function() releaseNext})>
  register() async {
    final key = await _getMutationQueueKey(env, path);
    final currentQueue = state.queues[key] ?? Future.value();

    final completer = Completer<void>();
    final releaseNext = completer.complete;
    final chainedQueue = currentQueue.then((_) => completer.future);
    state.queues[key] = chainedQueue;
    return (
      key: key,
      currentQueue: currentQueue,
      chainedQueue: chainedQueue,
      releaseNext: releaseNext,
    );
  }

  final registration = register();
  state.registration = registration.then(
    (_) {},
    onError: (_) {},
  );

  final (:key, :currentQueue, :chainedQueue, :releaseNext) =
      await registration;
  await currentQueue;
  try {
    return await fn();
  } finally {
    releaseNext();
    if (state.queues[key] == chainedQueue) {
      state.queues.remove(key);
    }
  }
}
