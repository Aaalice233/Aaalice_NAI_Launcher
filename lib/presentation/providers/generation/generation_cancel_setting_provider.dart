import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_storage_service.dart';
import 'generation_cooldown_provider.dart';

/// 现在能否取消：设置允许，或者请求还在等生图间隔、没有发给 NovelAI。
final generationCancellableProvider = Provider<bool>(
  (ref) =>
      ref.watch(generationCancelAllowedProvider) ||
      ref.watch(
        generationCooldownProvider.select(
          (cooldown) => cooldown.isHoldingRequest,
        ),
      ),
);

final generationCancelAllowedProvider =
    NotifierProvider<GenerationCancelAllowedNotifier, bool>(
      GenerationCancelAllowedNotifier.new,
    );

class GenerationCancelAllowedNotifier extends Notifier<bool> {
  LocalStorageService get _storage => ref.read(localStorageServiceProvider);

  @override
  bool build() => _storage.getGenerationCancelAllowed();

  Future<void> set(bool value) async {
    final previous = state;
    state = value;
    try {
      await _storage.setGenerationCancelAllowed(value);
    } catch (_) {
      state = previous;
      rethrow;
    }
  }
}
