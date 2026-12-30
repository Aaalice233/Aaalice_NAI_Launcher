import 'package:synchronized/synchronized.dart';

/// 历史命令抽象类，[T] 是执行或撤销一步的结果
///
/// 没有做完、还能重试时抛出异常，这一步会留在历史里。
abstract class HistoryCommand<T> {
  final String description;
  HistoryCommand(this.description);

  /// 执行命令
  Future<T> execute();

  /// 撤销命令
  Future<T> undo();
}

/// 撤销/重做历史管理器
class UndoRedoHistory<T> {
  final List<HistoryCommand<T>> _history = [];
  final List<HistoryCommand<T>> _redoStack = [];
  final int _maxSize;

  // 连按两次时，后一次要等前一次确定这一步是移走还是保留
  final Lock _replayLock = Lock();

  UndoRedoHistory({int maxSize = 50}) : _maxSize = maxSize;

  /// 获取历史记录列表（只读）
  List<HistoryCommand<T>> get history => List.unmodifiable(_history);

  /// 获取重做栈（只读）
  List<HistoryCommand<T>> get redoStack => List.unmodifiable(_redoStack);

  /// 是否可以撤销
  bool get canUndo => _history.isNotEmpty;

  /// 是否可以重做
  bool get canRedo => _redoStack.isNotEmpty;

  /// 添加命令
  void push(HistoryCommand<T> command) {
    _history.add(command);
    _redoStack.clear();
    if (_history.length > _maxSize) {
      _history.removeAt(0);
    }
  }

  /// 撤销；没有可撤销的命令时返回 null
  Future<T?> undo() => _replay(_history, _redoStack, (step) => step.undo());

  /// 重做；没有可重做的命令时返回 null
  Future<T?> redo() => _replay(_redoStack, _history, (step) => step.execute());

  Future<T?> _replay(
    List<HistoryCommand<T>> from,
    List<HistoryCommand<T>> to,
    Future<T> Function(HistoryCommand<T> step) run,
  ) => _replayLock.synchronized(() async {
    if (from.isEmpty) return null;
    final step = from.last;
    final result = await run(step);
    from.remove(step);
    to.add(step);
    return result;
  });

  /// 清空历史
  void clear() {
    _history.clear();
    _redoStack.clear();
  }
}
