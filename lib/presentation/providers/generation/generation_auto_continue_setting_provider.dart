import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_storage_service.dart';
import 'generation_params_notifier.dart';

final generationAutoContinueAllowedProvider =
    NotifierProvider<GenerationAutoContinueAllowedNotifier, bool>(
      GenerationAutoContinueAllowedNotifier.new,
    );

/// 用户操作一次之后能否自动接着发下一个生图请求：×N 批次、队列连跑、失败后重试。
class GenerationAutoContinueAllowedNotifier extends Notifier<bool> {
  LocalStorageService get _storage => ref.read(localStorageServiceProvider);

  @override
  bool build() => _storage.getGenerationAutoContinueAllowed();

  Future<void> set(bool value) async {
    final previous = state;
    state = value;
    try {
      await _storage.setGenerationAutoContinueAllowed(value);
    } catch (_) {
      state = previous;
      rethrow;
    }
  }
}

/// 一次点击依次发出的请求数；不允许自动连续时只发一个，设定的张数留着等重新打开。
int allowedRequestCount(int requested, {required bool autoContinueAllowed}) =>
    autoContinueAllowed ? requested : 1;

/// 在生成页点一次生成会依次发出的请求数。
final generationRequestCountProvider = Provider<int>(
  (ref) => allowedRequestCount(
    ref.watch(
      generationParamsNotifierProvider.select((params) => params.nSamples),
    ),
    autoContinueAllowed: ref.watch(generationAutoContinueAllowedProvider),
  ),
);
