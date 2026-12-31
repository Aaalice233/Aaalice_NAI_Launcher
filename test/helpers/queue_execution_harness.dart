import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/generation_rate_limit_provider.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/queue_state_storage.dart';
import 'package:nai_launcher/core/storage/replication_queue_storage.dart';
import 'package:nai_launcher/data/datasources/remote/nai_generation_pacer.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/models/image/image_params.dart'
    show ImageParams;
import 'package:nai_launcher/data/models/queue/failure_handling_strategy.dart';
import 'package:nai_launcher/data/models/queue/replication_task.dart';
import 'package:nai_launcher/data/models/queue/replication_task_status.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/queue_execution_provider.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';

// 队列执行引擎测试共用：受控生成、可插闸门的队列存储与 fakeAsync 驱动

// 用例体失败时也释放容器，免得计时器残留
void driveQueueRun(
  QueueRun Function(FakeAsync async) start,
  void Function(QueueRun run) body,
) {
  fakeAsync((async) {
    final run = start(async);
    try {
      body(run);
    } finally {
      run.dispose();
    }
  });
}

ConfiguredLocalStorageService queueRetries(int count) =>
    ConfiguredLocalStorageService(retryCount: count, retryIntervalSeconds: 1);

// 在 fakeAsync 中驱动受控生成的一轮队列执行
class QueueRun {
  QueueRun(
    this.async, {
    List<String> prompts = const [],
    List<ReplicationTask>? tasks,
    double taskIntervalSeconds = 0,
    FailureHandlingStrategy strategy = FailureHandlingStrategy.skip,
    LocalStorageService? localStorage,
    bool autoStart = true,
    bool autoContinue = true,
    List<Override> extraOverrides = const [],
  }) : tasks =
           tasks ??
           [
             for (final prompt in prompts)
               ReplicationTask.create(prompt: prompt),
           ] {
    container = buildControlledQueueContainer(
      this.tasks,
      generation,
      localStorage: localStorage,
      replicationQueue: () => GatedReplicationQueueNotifier(this.tasks),
      autoContinue: autoContinue,
      extraOverrides: extraOverrides,
    );
    execution.setStrategyForTest(strategy);
    if (taskIntervalSeconds > 0) execution.setTaskInterval(taskIntervalSeconds);
    if (!autoStart) return;
    execution.startQueue();
    flush();
    expect(started, [this.tasks.first.prompt]);
  }

  final FakeAsync async;
  final List<ReplicationTask> tasks;
  final generation = ControlledImageGenerationNotifier();
  late final ProviderContainer container;

  TestQueueExecutionNotifier get execution =>
      container.read(queueExecutionNotifierProvider.notifier)
          as TestQueueExecutionNotifier;

  GatedReplicationQueueNotifier get queue =>
      container.read(replicationQueueNotifierProvider.notifier)
          as GatedReplicationQueueNotifier;

  QueueExecutionState get state =>
      container.read(queueExecutionNotifierProvider);

  List<String> get started => generation.startedPrompts;

  void flush() => async.flushMicrotasks();

  void elapse(Duration duration) {
    async.elapse(duration);
    flush();
  }

  void completeAndSettle(int index) {
    generation.complete(index);
    generation.settle(index);
    flush();
  }

  void dispose() {
    container.dispose();
    flush();
  }
}

/// 队列引擎运行所需、除执行器与生成参数之外的全部替身，挂在应用外壳上的用例自行补那两项。
List<Override> queueEngineOverrides(
  List<ReplicationTask> tasks,
  ImageGenerationNotifier generation, {
  LocalStorageService? localStorage,
  ReplicationQueueNotifier Function()? replicationQueue,
  bool autoContinue = true,
}) => [
  replicationQueueStorageProvider.overrideWithValue(
    MemoryReplicationQueueStorage(),
  ),
  queueStateStorageProvider.overrideWithValue(MemoryQueueStateStorage()),
  if (localStorage != null)
    localStorageServiceProvider.overrideWithValue(localStorage),
  notificationSettingsNotifierProvider.overrideWith(
    DisabledNotificationSettingsNotifier.new,
  ),
  authNotifierProvider.overrideWith(
    () => QueueTestAuthNotifier(AuthStatus.authenticated),
  ),
  replicationQueueNotifierProvider.overrideWith(
    replicationQueue ?? () => TestReplicationQueueNotifier(tasks),
  ),
  characterPromptNotifierProvider.overrideWith(
    () => TestCharacterPromptNotifier(const []),
  ),
  imageGenerationNotifierProvider.overrideWith(() => generation),
  kritaBridgeNotifierProvider.overrideWith(TestKritaBridgeNotifier.new),
  autoContinueOverride(autoContinue),
];

Override autoContinueOverride(bool allowed) =>
    generationAutoContinueAllowedProvider.overrideWith(
      () => TestAutoContinueNotifier(allowed),
    );

ProviderContainer buildControlledQueueContainer(
  List<ReplicationTask> tasks,
  ImageGenerationNotifier generation, {
  LocalStorageService? localStorage,
  ReplicationQueueNotifier Function()? replicationQueue,
  bool autoContinue = true,
  List<Override> extraOverrides = const [],
}) {
  return ProviderContainer(
    overrides: [
      ...queueEngineOverrides(
        tasks,
        generation,
        localStorage: localStorage,
        replicationQueue: replicationQueue,
        autoContinue: autoContinue,
      ),
      queueExecutionNotifierProvider.overrideWith(
        TestQueueExecutionNotifier.new,
      ),
      generationParamsNotifierProvider.overrideWith(
        QueueTestGenerationParamsNotifier.new,
      ),
      ...extraOverrides,
    ],
  );
}

Future<void> waitForCurrentTask(
  ProviderContainer container,
  String taskId,
) async {
  if (container.read(queueExecutionNotifierProvider).currentTaskId == taskId) {
    return;
  }
  final completer = Completer<void>();
  late final ProviderSubscription<QueueExecutionState> subscription;
  subscription = container.listen(queueExecutionNotifierProvider, (_, next) {
    if (next.currentTaskId == taskId && !completer.isCompleted) {
      completer.complete();
    }
  });
  try {
    await completer.future;
  } finally {
    subscription.close();
  }
}

Future<void> waitForExecutionStatus(
  ProviderContainer container,
  QueueExecutionStatus status,
) async {
  if (container.read(queueExecutionNotifierProvider).status == status) return;
  final completer = Completer<void>();
  late final ProviderSubscription<QueueExecutionState> subscription;
  subscription = container.listen(queueExecutionNotifierProvider, (_, next) {
    if (next.status == status && !completer.isCompleted) completer.complete();
  });
  try {
    await completer.future;
  } finally {
    subscription.close();
  }
}

Future<void> waitForQueueTaskStatus(
  ProviderContainer container,
  String taskId,
  ReplicationTaskStatus status,
) async {
  bool hasStatus(ReplicationQueueState queue) =>
      queue.tasks.any((task) => task.id == taskId && task.status == status);
  if (hasStatus(container.read(replicationQueueNotifierProvider))) return;
  final completer = Completer<void>();
  late final ProviderSubscription<ReplicationQueueState> subscription;
  subscription = container.listen(replicationQueueNotifierProvider, (_, next) {
    if (hasStatus(next) && !completer.isCompleted) completer.complete();
  });
  try {
    await completer.future;
  } finally {
    subscription.close();
  }
}

ProviderContainer buildQueueStartContainer(
  ReplicationTask task,
  AuthStatus authStatus, {
  TestImageGenerationNotifier? generationNotifier,
  GenerationParamsNotifier Function()? generationParamsNotifier,
  LocalStorageService? localStorage,
  List<Override> extraOverrides = const [],
}) {
  return ProviderContainer(
    overrides: [
      replicationQueueStorageProvider.overrideWithValue(
        MemoryReplicationQueueStorage(),
      ),
      queueStateStorageProvider.overrideWithValue(MemoryQueueStateStorage()),
      if (localStorage != null)
        localStorageServiceProvider.overrideWithValue(localStorage),
      notificationSettingsNotifierProvider.overrideWith(
        DisabledNotificationSettingsNotifier.new,
      ),
      authNotifierProvider.overrideWith(
        () => QueueTestAuthNotifier(authStatus),
      ),
      replicationQueueNotifierProvider.overrideWith(
        () => TestReplicationQueueNotifier([task]),
      ),
      queueExecutionNotifierProvider.overrideWith(
        TestQueueExecutionNotifier.new,
      ),
      generationParamsNotifierProvider.overrideWith(
        generationParamsNotifier ?? QueueTestGenerationParamsNotifier.new,
      ),
      characterPromptNotifierProvider.overrideWith(
        () => TestCharacterPromptNotifier(const []),
      ),
      imageGenerationNotifierProvider.overrideWith(
        () => generationNotifier ?? TestImageGenerationNotifier(),
      ),
      kritaBridgeNotifierProvider.overrideWith(KritaBridgeNotifier.new),
      autoContinueOverride(true),
      ...extraOverrides,
    ],
  );
}

class QueueTestAuthNotifier extends AuthNotifier {
  QueueTestAuthNotifier(this.authStatus);

  final AuthStatus authStatus;

  @override
  AuthState build() => AuthState(status: authStatus);

  void signOutForTest() =>
      state = const AuthState(status: AuthStatus.unauthenticated);
}

class TestAutoContinueNotifier extends GenerationAutoContinueAllowedNotifier {
  TestAutoContinueNotifier(this.initial);

  final bool initial;

  @override
  bool build() => initial;

  @override
  Future<void> set(bool value) async => state = value;
}

/// 限制生图频率为 5 秒且不随机加长，时钟随 fakeAsync 前进
List<Override> limitedGenerationInterval(FakeAsync async) => [
  generationRateLimitProvider.overrideWith(_FiveSecondRateLimit.new),
  naiGenerationPacerClockProvider.overrideWithValue(
    () => DateTime.utc(2026).add(async.elapsed),
  ),
  naiGenerationPacerJitterProvider.overrideWithValue(() => 0),
];

class _FiveSecondRateLimit extends GenerationRateLimitNotifier {
  @override
  GenerationRateLimit build() =>
      const GenerationRateLimit(enabled: true, intervalSeconds: 5);
}

/// 冷却由用例直接开关，等待按真实实现的节拍轮询。
class ScriptedCooldownNotifier extends GenerationCooldownNotifier {
  @override
  GenerationCooldownState build() => const GenerationCooldownState();

  void hold() => state = const GenerationCooldownState(remainingSeconds: 1);

  void release() => state = const GenerationCooldownState();

  @override
  bool canStartGeneration() => !state.isActive;

  @override
  Future<void> waitUntilAvailable() async {
    while (state.isActive) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}

/// Krita 桥的忙碌只看当前请求，用例直接开关
class TestKritaBridgeNotifier extends KritaBridgeNotifier {
  void setBridgeRequestForTest(String? requestId) => state = state.copyWith(
    activeRequestId: requestId,
    clearActiveRequest: requestId == null,
  );
}

class DisabledNotificationSettingsNotifier
    extends NotificationSettingsNotifier {
  @override
  NotificationSettings build() =>
      const NotificationSettings(soundEnabled: false);
}

class TestReplicationQueueNotifier extends ReplicationQueueNotifier {
  TestReplicationQueueNotifier(this.tasks);

  final List<ReplicationTask> tasks;

  @override
  ReplicationQueueState build() {
    super.build();
    return ReplicationQueueState(tasks: tasks);
  }

  void replaceTaskForTest(ReplicationTask task) {
    state = state.copyWith(
      tasks: [
        for (final queued in state.tasks) queued.id == task.id ? task : queued,
      ],
    );
  }
}

// 与真实实现一致先改内存，闸门与错误作用在随后的保存上：闸门打开前写入卡住，设了错误就在保存时抛出
class GatedReplicationQueueNotifier extends TestReplicationQueueNotifier {
  GatedReplicationQueueNotifier(super.tasks);

  Completer<void>? moveGate;
  Completer<void>? failGate;

  /// 确定性错误结算先把原因写到运行中的任务上，这次写入受它控制
  Completer<void>? unretryableGate;
  Object? unretryableError;

  Object? markCompletedError;
  Object? moveToFailedPoolError;

  /// 任务被标为运行中时的写入
  Object? runningStatusError;

  MemoryReplicationQueueStorage get _storage =>
      ref.read(replicationQueueStorageProvider)
          as MemoryReplicationQueueStorage;

  Future<T> _write<T>(
    Future<T> Function() write, {
    Completer<void>? gate,
    Object? error,
  }) {
    if (gate != null || error != null) {
      _storage.armNextSave(gate: gate, error: error);
    }
    return write();
  }

  @override
  Future<bool> markCompleted(String taskId) =>
      _write(() => super.markCompleted(taskId), error: markCompletedError);

  @override
  Future<void> moveToFailedPool(String taskId) => _write(
    () => super.moveToFailedPool(taskId),
    gate: moveGate,
    error: moveToFailedPoolError,
  );

  @override
  Future<bool> updateTaskStatus(
    String taskId,
    ReplicationTaskStatus status, {
    String? errorMessage,
  }) {
    final unretryable =
        status == ReplicationTaskStatus.running && errorMessage != null;
    return _write(
      () => super.updateTaskStatus(taskId, status, errorMessage: errorMessage),
      gate: status == ReplicationTaskStatus.failed
          ? failGate
          : unretryable
          ? unretryableGate
          : null,
      error: unretryable
          ? unretryableError
          : status == ReplicationTaskStatus.running
          ? runningStatusError
          : null,
    );
  }
}

class TestQueueExecutionNotifier extends QueueExecutionNotifier {
  @override
  QueueExecutionState build() {
    super.build();
    return const QueueExecutionState();
  }

  void setStrategyForTest(FailureHandlingStrategy strategy) {
    state = state.copyWith(failureStrategy: strategy);
  }
}

class QueueTestGenerationParamsNotifier extends GenerationParamsNotifier {
  @override
  ImageParams build() => const ImageParams();

  @override
  void updatePrompt(String prompt) {
    state = state.copyWith(prompt: prompt);
  }

  @override
  void updateNegativePrompt(String negativePrompt) {
    state = state.copyWith(negativePrompt: negativePrompt);
  }

  @override
  Future<void> saveGenerationState() async {}
}

// 与真实生成层同序：同步置忙 → 登录检查 → 间隔检查 → 准备（可挂起）→ 进入 generating，
// 请求结束后开始计间隔，并像真实实现一样返回这次调用自己的结局
class ControlledImageGenerationNotifier extends ImageGenerationNotifier {
  final List<String> startedPrompts = [];
  final List<_ControlledGenerationInvocation> _invocations = [];
  final List<Completer<void>> _startSignals = List.generate(
    10,
    (_) => Completer<void>(),
  );
  _ControlledGenerationInvocation? _activeInvocation;

  /// 每次 generate() 返回的结局，按返回顺序
  final List<GenerationOutcome> outcomes = [];

  /// 下一次 generate() 在准备阶段结束时调用；返回结局则不进入 generating，返回 null 照常生成
  GenerationOutcome? Function()? endNextPreparation;

  /// 设置后 generate() 停在准备阶段，闸门打开才继续
  Completer<void>? preparationGate;

  /// 下一次 generate() 置忙之后、登录检查之前调用，用来模拟两者之间状态的变化
  void Function()? beforeNextAuthCheck;

  @override
  ImageGenerationState build() => const ImageGenerationState();

  @override
  Future<void> flushGenerationHistory() async {}

  @override
  Future<GenerationRunEnded?> waitUntilGenerationInvocationSettled() =>
      _activeInvocation?.settled.future ?? Future.value();

  @override
  Future<GenerationOutcome> generate(
    ImageParams params, {
    int? batchSizeOverride,
    bool preserveCharacterSnapshot = false,
    GenerationFocusedSnapshot? focusedOverride,
    bool bypassRandomPrompt = false,
  }) async {
    final outcome = await _generate(params);
    outcomes.add(outcome);
    return outcome;
  }

  Future<GenerationOutcome> _generate(ImageParams params) async {
    if (state.isBusy || _activeInvocation != null) {
      return const GenerationBusy();
    }
    final invocation = _ControlledGenerationInvocation();
    _activeInvocation = invocation;
    _invocations.add(invocation);
    final index = _invocations.length - 1;
    state = state.copyWith(
      isSubmitting: true,
      errorMessage: state.errorMessage,
    );
    final GenerationOutcome? unentered;
    try {
      unentered = await _prepare(invocation);
    } catch (_) {
      _endPreparation(invocation);
      rethrow;
    }
    if (unentered != null) {
      _endPreparation(invocation);
      return unentered;
    }
    startedPrompts.add(params.prompt);
    // 间隔已查过，这里同步拿到发送权
    unawaited(_pacer.takeTurn(invocation, CancelToken()));
    state = state.copyWith(status: GenerationStatus.generating);
    _startSignals[index].complete();

    await invocation.settled.future;
    if (identical(_activeInvocation, invocation)) {
      _activeInvocation = null;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: state.errorMessage,
      );
    }
    await invocation.cleanup.future;
    invocation.cleanupFinished.complete();
    if (invocation.cancelled) return const GenerationRunCancelled();
    return invocation.ended ?? const GenerationRunCancelled();
  }

  Future<GenerationOutcome?> _prepare(
    _ControlledGenerationInvocation invocation,
  ) async {
    final beforeAuthCheck = beforeNextAuthCheck;
    beforeNextAuthCheck = null;
    beforeAuthCheck?.call();
    if (!requireAuthenticatedAction(ref, AuthPromptReason.imageGeneration)) {
      return const GenerationAuthRequired();
    }
    await Future<void>.value();
    if (!ref.read(generationCooldownProvider.notifier).canStartGeneration()) {
      return const GenerationCooldownActive();
    }
    await preparationGate?.future;
    if (_interruption(invocation) case final interrupted?) return interrupted;
    final end = endNextPreparation;
    endNextPreparation = null;
    final ended = end?.call();
    return _interruption(invocation) ?? ended;
  }

  GenerationOutcome? _interruption(_ControlledGenerationInvocation invocation) {
    if (identical(_activeInvocation, invocation)) return null;
    return _activeInvocation == null
        ? const GenerationCancelledBeforeStart()
        : const GenerationSuperseded();
  }

  void _endPreparation(_ControlledGenerationInvocation invocation) {
    if (identical(_activeInvocation, invocation)) {
      _activeInvocation = null;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: state.errorMessage,
      );
    }
    if (!invocation.settled.isCompleted) invocation.settled.complete();
  }

  NaiGenerationPacer get _pacer => ref.read(naiGenerationPacerProvider);

  void _endRequest(_ControlledGenerationInvocation invocation) =>
      _pacer.endTurn(invocation, restartsInterval: true);

  Future<void> waitForStart(int index) => _startSignals[index].future;

  /// 与真实生成层的本地拒绝一致：写入失败状态并返回带错误码的结局
  GenerationOutcome rejectPreparation(String errorCode) {
    state = state.copyWith(
      status: GenerationStatus.error,
      errorMessage: errorCode,
    );
    return GenerationRejected(errorCode);
  }

  // 与真实 cancel() 一致：这次运行还没结束时一律改为已取消，状态里上一次留下的终态不算数
  @override
  void cancel() {
    final invocation = _activeInvocation;
    final settled = invocation == null
        ? !state.isGenerating
        : invocation.ended != null;
    if (!settled && invocation != null) {
      invocation.cancelled = true;
      _endRequest(invocation);
    }
    _activeInvocation = null;
    state = state.copyWith(
      status: settled ? state.status : GenerationStatus.cancelled,
      isSubmitting: false,
      preparationCancelled: !settled && state.isPreparing,
      errorMessage: settled ? state.errorMessage : null,
    );
  }

  void complete(int index) {
    expect(_invocations[index], same(_activeInvocation));
    _endRequest(_invocations[index]);
    _invocations[index].ended = const GenerationRunCompleted();
    state = state.copyWith(status: GenerationStatus.completed);
  }

  void fail(int index, {String message = 'controlled failure'}) {
    expect(_invocations[index], same(_activeInvocation));
    _endRequest(_invocations[index]);
    _invocations[index].ended = GenerationRunFailed(message);
    state = state.copyWith(
      status: GenerationStatus.error,
      errorMessage: message,
    );
  }

  void emitCancelled(int index) {
    expect(_invocations[index], same(_activeInvocation));
    _endRequest(_invocations[index]);
    _invocations[index].ended = const GenerationRunCancelled();
    state = state.copyWith(
      status: GenerationStatus.cancelled,
      isSubmitting: false,
    );
  }

  void settle(int index) {
    final invocation = _invocations[index];
    if (identical(_activeInvocation, invocation)) {
      _activeInvocation = null;
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: state.errorMessage,
      );
    }
    if (!invocation.settled.isCompleted) {
      invocation.settled.complete(invocation.ended);
    }
  }

  void finishCleanup(int index, {bool fail = false}) {
    final invocation = _invocations[index];
    invocation.cleanupFailed = fail;
    if (!invocation.cleanup.isCompleted) invocation.cleanup.complete();
  }

  bool cleanupFinished(int index) =>
      _invocations[index].cleanupFinished.isCompleted;

  bool cleanupFailed(int index) => _invocations[index].cleanupFailed;

  Future<void> waitForCleanup(int index) =>
      _invocations[index].cleanupFinished.future;
}

class _ControlledGenerationInvocation {
  final settled = Completer<GenerationRunEnded?>();
  final Completer<void> cleanup = Completer<void>();
  final Completer<void> cleanupFinished = Completer<void>();
  bool cleanupFailed = false;
  bool cancelled = false;
  GenerationRunEnded? ended;
}

class NoRetryLocalStorageService extends LocalStorageService {
  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    if (key == StorageKeys.queueRetryCount) return 0 as T;
    if (key == StorageKeys.queueRetryInterval) return 0.0 as T;
    return defaultValue;
  }
}

class ConfiguredLocalStorageService extends LocalStorageService {
  ConfiguredLocalStorageService({
    required this.retryCount,
    required this.retryIntervalSeconds,
  });

  final int retryCount;
  final double retryIntervalSeconds;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    if (key == StorageKeys.queueRetryCount) return retryCount as T;
    if (key == StorageKeys.queueRetryInterval) return retryIntervalSeconds as T;
    return defaultValue;
  }
}

class RetryingLocalStorageService extends LocalStorageService {
  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    if (key == StorageKeys.queueRetryCount) return 3 as T;
    if (key == StorageKeys.queueRetryInterval) return 0.0 as T;
    return defaultValue;
  }
}

class TestImageGenerationNotifier extends ImageGenerationNotifier {
  @override
  ImageGenerationState build() => const ImageGenerationState();

  @override
  Future<GenerationOutcome> generate(
    ImageParams params, {
    int? batchSizeOverride,
    bool preserveCharacterSnapshot = false,
    GenerationFocusedSnapshot? focusedOverride,
    bool bypassRandomPrompt = false,
  }) async => const GenerationRunCompleted();
}

class CapturingImageGenerationNotifier extends TestImageGenerationNotifier {
  ImageParams? generated;
  final firstGeneration = Completer<ImageParams>();

  @override
  Future<GenerationOutcome> generate(
    ImageParams params, {
    int? batchSizeOverride,
    bool preserveCharacterSnapshot = false,
    GenerationFocusedSnapshot? focusedOverride,
    bool bypassRandomPrompt = false,
  }) async {
    generated = params;
    if (!firstGeneration.isCompleted) firstGeneration.complete(params);
    return const GenerationRunCompleted();
  }
}

class BatchGenerationParamsNotifier extends QueueTestGenerationParamsNotifier {
  @override
  ImageParams build() =>
      const ImageParams(negativePrompt: 'main negative', nSamples: 4);
}

class TestCharacterPromptNotifier extends CharacterPromptNotifier {
  TestCharacterPromptNotifier(this.initialCharacters);

  final List<CharacterPrompt> initialCharacters;

  @override
  CharacterPromptConfig build() =>
      CharacterPromptConfig(characters: initialCharacters);

  @override
  void replaceAll(List<CharacterPrompt> characters) {
    state = state.copyWith(characters: characters);
  }

  @override
  void setGlobalAiChoice(bool value) {
    state = state.copyWith(globalAiChoice: value);
  }
}

class MemoryReplicationQueueStorage extends ReplicationQueueStorage {
  Completer<void>? _nextSaveGate;
  Object? _nextSaveError;

  /// 下一次保存先等 [gate] 打开，再抛出 [error]
  void armNextSave({Completer<void>? gate, Object? error}) {
    _nextSaveGate = gate;
    _nextSaveError = error;
  }

  @override
  List<ReplicationTask> load() => const [];

  @override
  Future<void> save(List<ReplicationTask> tasks) async {
    final gate = _nextSaveGate;
    final error = _nextSaveError;
    _nextSaveGate = null;
    _nextSaveError = null;
    await gate?.future;
    if (error != null) throw error;
  }

  @override
  Future<void> clear() async {}
}

class MemoryQueueStateStorage extends QueueStateStorage {
  @override
  QueueExecutionStateData loadExecutionState() =>
      const QueueExecutionStateData();

  @override
  Future<void> saveExecutionState(QueueExecutionStateData state) async {}

  @override
  List<ReplicationTask> loadFailedTasks() => const [];

  @override
  Future<void> saveFailedTasks(List<ReplicationTask> tasks) async {}
}
