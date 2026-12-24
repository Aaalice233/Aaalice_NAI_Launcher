import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_storage_service.dart';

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
