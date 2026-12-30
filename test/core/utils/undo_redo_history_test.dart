import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/undo_redo_history.dart';

class _Step extends HistoryCommand<String> {
  _Step(super.description, this.log);

  final List<String> log;
  Completer<void>? gate;
  bool fails = false;

  @override
  Future<String> execute() => _run('redo');

  @override
  Future<String> undo() => _run('undo');

  Future<String> _run(String action) async {
    log.add('$action $description');
    await gate?.future;
    if (fails) throw StateError('$description not finished');
    return '$action $description';
  }
}

void main() {
  late UndoRedoHistory<String> history;
  late List<String> log;
  late _Step first;
  late _Step second;

  setUp(() {
    log = [];
    first = _Step('first', log);
    second = _Step('second', log);
    history = UndoRedoHistory<String>()
      ..push(first)
      ..push(second);
  });

  test('没有做完的一步留在原处，重试成功后才换到另一边', () async {
    second.fails = true;
    await expectLater(history.undo(), throwsStateError);
    expect(history.history, [first, second]);
    expect(history.redoStack, isEmpty);

    second.fails = false;
    expect(await history.undo(), 'undo second');
    expect(history.history, [first]);
    expect(history.redoStack, [second]);

    second.fails = true;
    await expectLater(history.redo(), throwsStateError);
    expect(history.history, [first]);
    expect(history.redoStack, [second]);

    second.fails = false;
    expect(await history.redo(), 'redo second');
    expect(history.history, [first, second]);
    expect(history.redoStack, isEmpty);
  });

  test('连按两次时，后一次等前一次做完再处理更早的一步', () async {
    final gate = second.gate = Completer<void>();
    final undoing = [history.undo(), history.undo()];
    await pumpEventQueue();
    expect(log, ['undo second']);

    gate.complete();

    expect(await Future.wait(undoing), ['undo second', 'undo first']);
    expect(history.redoStack, [second, first]);
  });

  test('连按两次而前一次没做完时，后一次重试同一步', () async {
    final gate = second.gate = Completer<void>();
    second.fails = true;
    final failing = expectLater(history.undo(), throwsStateError);
    final retried = history.undo();
    await pumpEventQueue();
    gate.complete();
    await failing;
    second.fails = false;

    expect(await retried, 'undo second');
    expect(log, ['undo second', 'undo second']);
    expect(history.history, [first]);
  });

  test('没有可撤销或可重做的一步时返回 null', () async {
    final empty = UndoRedoHistory<String>();

    expect(await empty.undo(), isNull);
    expect(await empty.redo(), isNull);
  });
}
