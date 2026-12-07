import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/emphasis_weight_format.dart';
import 'package:nai_launcher/core/utils/prompt_edit_document.dart';
import 'package:nai_launcher/presentation/widgets/prompt/tag_editor_commands.dart';
import 'package:nai_launcher/presentation/widgets/prompt/tag_editor_session.dart';
import 'package:nai_launcher/presentation/widgets/prompt/nai_syntax_controller.dart';

void main() {
  late TextEditingController source;
  late TagEditorSession session;
  void create(String text) {
    source = TextEditingController(text: text);
    session = TagEditorSession(source);
    final createdSession = session;
    final createdSource = source;
    addTearDown(() {
      createdSession.dispose();
      createdSource.dispose();
    });
  }

  test(
    'text selection toggles whole mixed tags without changing group shells',
    () {
      const original = '{cat, /*disabled:dog*/}, bird';
      create(original);
      source.selection = TextSelection(
        baseOffset: original.indexOf('dog') + 2,
        extentOffset: original.indexOf('cat') + 1,
      );
      final selection = source.selection;
      expect(session.textSelectionTags, hasLength(2));
      session.setTextSelectionEnabled(false);
      expect(source.text, '{/*disabled:cat*/, /*disabled:dog*/}, bird');
      expect(
        source.selection.baseOffset,
        greaterThan(source.selection.extentOffset),
      );
      session.setTextSelectionEnabled(true);
      expect(source.text, '{cat, dog}, bird');
      session.undo();
      expect(source.text, '{/*disabled:cat*/, /*disabled:dog*/}, bird');
      session.undo();
      expect(source.text, original);
      expect(source.selection, selection);
    },
  );

  test('selecting all group leaves changes only the enclosing wrapper', () {
    create('1.20::cat, 0.80::dog::::, bird');
    final ids = session.tags.first.leaves.map((tag) => tag.id).toList();
    session.setSelection(ids);
    final commands = TagEditorCommands(session);
    expect(commands.weight, 1.2);
    commands.adjustWeight(step: 0.05);
    expect(source.text, '1.25::cat, 0.80::dog::::, bird');
    expect(session.selected, ids.toSet());
    commands.adjustWeight(step: 0.05);
    expect(source.text, '1.3::cat, 0.80::dog::::, bird');
    session.undo();
    expect(source.text, '1.25::cat, 0.80::dog::::, bird');
  });

  test('repeated bracket shells adjust as one numeric group', () {
    create('{{cat, dog}}, bird');
    session.selectGroup(session.tags.first);
    TagEditorCommands(session).adjustWeight(step: 0.05);
    expect(source.text, '1.15::cat, dog::, bird');
    TagEditorCommands(session).adjustWeight(step: 0.05);
    expect(source.text, '1.2::cat, dog::, bird');
    session.setSelection(session.tags.first.leaves.map((tag) => tag.id));
    TagEditorCommands(session).adjustWeight(step: 0.05);
    expect(source.text, '1.25::cat, dog::, bird');
  });

  test('reset removes single tag weight and supports undo and redo', () {
    for (final weighted in ['1.00::cat::', '1.25::cat::', '{{cat}}', '[cat]']) {
      create('$weighted, dog');
      session.setSelection([session.leaves.first.id]);
      TagEditorCommands(session).adjustWeight(value: 1);
      expect(source.text, 'cat, dog');
      session.undo();
      expect(source.text, '$weighted, dog');
      session.redo();
      expect(source.text, 'cat, dog');
    }
  });

  test('neutral multi-selection does not gather unrelated tags', () {
    create('cat, fox, dog');
    session.setSelection([session.leaves.first.id, session.leaves.last.id]);
    TagEditorCommands(session).adjustWeight(value: 1);
    expect(source.text, 'cat, fox, dog');
    expect(session.canUndo, isFalse);
  });

  test('neutral bracket-only group unwraps and retains member weights', () {
    final controller = NaiSyntaxController(
      text: '{{cat}, dog}, bird',
      numericEmphasisEnabled: false,
    );
    final editor = TagEditorSession(controller);
    addTearDown(() {
      editor.dispose();
      controller.dispose();
    });
    editor.selectGroup(editor.tags.first);
    TagEditorCommands(editor).adjustWeight(value: 1);
    expect(controller.text, '{cat}, dog, bird');
    expect(editor.selectedGroup, isNull);
    editor.undo();
    expect(controller.text, '{{cat}, dog}, bird');
  });

  test(
    'single selections adjust leaves and multiple selections form a group',
    () {
      create('{cat, dog}, bird');
      session.setSelection([session.leaves.first.id]);
      TagEditorCommands(session).adjustWeight(step: 0.05);
      expect(source.text, '{{cat}, dog}, bird');
      session.selectAll();
      expect(session.selectedGroup, isNull);
      TagEditorCommands(session).adjustWeight(step: 0.05);
      expect(source.text, '1.05::{{cat}, dog}, bird::');
    },
  );

  test('nonadjacent selected tags become one group and keep identities', () {
    create('cat, fox, dog, bird');
    final cat = session.leaves.first.id;
    final dog = session.leaves.elementAt(2).id;
    session.setSelection([dog, cat]);
    final commands = TagEditorCommands(session);
    commands.adjustWeight(step: 0.05);
    expect(source.text, '1.05::cat, dog::, fox, bird');
    expect(session.selected, {cat, dog});
    expect(session.selectedGroup, isNotNull);
    commands.adjustWeight(step: 0.05);
    expect(source.text, '1.1::cat, dog::, fox, bird');
    session.undo();
    expect(source.text, '1.05::cat, dog::, fox, bird');
    session.undo();
    expect(source.text, 'cat, fox, dog, bird');
    session.redo();
    expect(source.text, '1.05::cat, dog::, fox, bird');
  });

  test(
    'partial nested selection groups without including unselected siblings',
    () {
      create('1.50::cat, fox, dog::, bird');
      final ids = [session.leaves.first.id, session.leaves.elementAt(2).id];
      session.setSelection(ids);
      final commands = TagEditorCommands(session);
      commands.adjustWeight(step: 0.05);
      expect(source.text, '1.50::{cat, dog}, fox::, bird');
      commands.adjustWeight(value: 1);
      expect(source.text, '1.50::cat, dog, fox::, bird');
      expect(session.selectedGroup, isNull);
      expect(commands.weight, 1);
      commands.adjustWeight(step: -0.05);
      expect(source.text, '1.50::[cat, dog], fox::, bird');
      expect(session.selected, ids.toSet());
    },
  );

  test('grouping across parents retains member wrappers and excluded tags', () {
    create('{cat, fox}, {dog, bird}, grass');
    session.setSelection([
      session.leaves.first.id,
      session.leaves.elementAt(2).id,
    ]);
    TagEditorCommands(session).adjustWeight(value: 1.2);
    expect(source.text, '1.2::{cat}, {dog}::, {fox}, {bird}, grass');
  });

  test(
    'dragging out preserves local weight but leaves inherited group weight',
    () {
      create('1.50::{cat}, dog::, bird');
      session.setSelection([session.leaves.first.id]);
      session.moveSelectedBefore(null);
      expect(source.text, '1.50::dog::, bird, {cat}');
    },
  );

  test('neutral weight ungroups while selection survives repeated steps', () {
    create('{cat, dog}, bird');
    final ids = session.tags.first.leaves.map((tag) => tag.id).toSet();
    session.setSelection(ids);
    final commands = TagEditorCommands(session);
    for (final expected in [1.0, 0.95, 0.90]) {
      commands.adjustWeight(step: -0.05);
      expect(
        source.text,
        expected == 1
            ? 'cat, dog, bird'
            : '${formatEmphasisWeight(expected)}::cat, dog::, bird',
      );
      expect(session.selected, ids);
      expect(session.selectedGroup, expected == 1 ? isNull : isNotNull);
    }
    for (final expected in [0.95, 1.0, 1.05]) {
      commands.adjustWeight(step: 0.05);
      expect(
        source.text,
        expected == 1
            ? 'cat, dog, bird'
            : '${formatEmphasisWeight(expected)}::cat, dog::, bird',
      );
    }
  });

  test('numeric root group preserves bracket subgroups and outside colors', () {
    create('{{[backlighting],rim_light}}, plain');
    session.selectGroup(session.tags.first);
    TagEditorCommands(session).adjustWeight(value: 1);
    expect(source.text, '[backlighting],rim_light, plain');
    final syntax = NaiSyntaxController(text: source.text);
    addTearDown(syntax.dispose);
    final colors = syntax.emphasisColorsAt(ThemeData.dark(), [
      source.text.indexOf('plain'),
    ]);
    expect(colors, isEmpty);
    session.undo();
    expect(source.text, '{{[backlighting],rim_light}}, plain');
  });

  test(
    'inner weight changes preserve unselected emphasis outside the selection',
    () {
      for (final text in [
        '{{cat, dog, fox}}, bird',
        '1.20::cat, dog, fox::, bird',
      ]) {
        create(text);
        final ids = session.leaves.take(2).map((tag) => tag.id).toSet();
        session.setSelection(ids);
        Map<String, Color?> colors() {
          final syntax = NaiSyntaxController(text: source.text);
          final offsets = ['fox', 'bird'].map(source.text.indexOf).toList();
          final highlights = syntax.emphasisColorsAt(ThemeData.dark(), offsets);
          syntax.dispose();
          return {
            for (var i = 0; i < offsets.length; i++)
              ['fox', 'bird'][i]: highlights[offsets[i]],
          };
        }

        final before = colors();
        for (var i = 0; i < 3; i++) {
          TagEditorCommands(session).adjustWeight(step: -0.05);
          expect(session.selected, ids);
          expect(colors(), before);
        }
      }
    },
  );

  test(
    'editing one repeated weighted tag preserves other bytes and identity',
    () {
      create(' cat , 1.20::cat::, dog\n');
      final ids = session.leaves.map((tag) => tag.id).toList();
      session.edit(ids[1]);
      session.replaceLabel(ids[1], 'kitten');
      expect(source.text, ' cat , 1.20::kitten::, dog\n');
      expect(session.leaves.map((tag) => tag.id), ids);
      session.endEdit();
      session.undo();
      expect(source.text, ' cat , 1.20::cat::, dog\n');
      session.redo();
      expect(source.text, ' cat , 1.20::kitten::, dog\n');
    },
  );
  test(
    'batch weights and disabled markers are single undoable transactions',
    () {
      create('cat, dog');
      session.selectAll();
      TagEditorCommands(session).adjustWeight(step: 0.05);
      expect(source.text, '1.05::cat, dog::');
      session.toggleEnabled(session.selected);
      expect(PromptEditDocument.effectiveText(source.text), '');
      session.undo();
      expect(source.text, '1.05::cat, dog::');
      session.undo();
      expect(source.text, 'cat, dog');
    },
  );
  test(
    'group children stay individually editable without changing group scope',
    () {
      create('1.20::{cat, dog}::, bird');
      expect(session.leaves.map((tag) => tag.span.label), [
        'cat',
        'dog',
        'bird',
      ]);
      final id = session.leaves.elementAt(1).id;
      session.replaceLabel(id, 'wolf');
      expect(source.text, '1.20::{cat, wolf}::, bird');
    },
  );
  test(
    'delete contiguous and disjoint selections without dangling separators',
    () {
      create('a, b, c, d');
      final all = session.leaves.toList();
      session.selected.addAll([all[1].id, all[3].id]);
      session.deleteSelected();
      expect(source.text, 'a, c');
      session.undo();
      session.selectAll();
      session.deleteSelected();
      expect(source.text, '');
    },
  );
  test('move adjacent tags and batches in both directions', () {
    create('a, b, c, d');
    session.select(session.leaves.elementAt(1).id);
    TagEditorCommands(session).move(TagEditorAction.previous);
    expect(source.text, 'b, a, c, d');
    session.undo();
    session.select(session.leaves.elementAt(1).id);
    TagEditorCommands(session).move(TagEditorAction.next);
    expect(source.text, 'a, c, b, d');
  });
  test('text edits and tag edits share history across mode changes', () {
    create('cat');
    source.text = 'dog';
    session.tagMode = true;
    session.selectAll();
    session.toggleEnabled(session.selected);
    session.tagMode = false;
    session.undo();
    expect(source.text, 'dog');
    session.undo();
    expect(source.text, 'cat');
  });
  test('whitespace typed in a label is replaced exactly once', () {
    create('cat, dog');
    final id = session.leaves.first.id;
    session.edit(id);
    session.replaceLabel(id, 'cat ');
    session.replaceLabel(id, 'cat sitting ');
    session.replaceLabel(id, 'cat sitting down');
    expect(source.text, 'cat sitting down, dog');
  });
  test(
    'empty inline drafts remain editable and never become stored placeholders',
    () {
      create('cat, dog');
      final id = session.leaves.first.id;
      session.edit(id);
      session.replaceLabel(id, '');
      expect(source.text, ', dog');
      expect(session.editing, id);
      session.replaceLabel(id, 'bird');
      expect(source.text, 'bird, dog');
    },
  );
  test('composition keeps comma inside one projection until commit', () {
    create('1.2::cat::, dog');
    final id = session.leaves.first.id;
    session.edit(id);
    session.replaceLabel(id, '猫,蓝', composing: true);
    expect(session.leaves, hasLength(2));
    expect(session.byId(id)!.span.label, '猫,蓝');
    session.replaceLabel(id, '猫,蓝');
    session.endEdit();
    expect(source.text, '1.2::猫,蓝::, dog');
    expect(session.leaves, hasLength(3));
  });
  test('repeated moves preserve selection identity and mixed weights', () {
    create('a, 1.2::b::, c, d');
    final id = session.leaves.elementAt(1).id;
    session.select(id);
    final commands = TagEditorCommands(session);
    commands.move(TagEditorAction.next);
    expect(session.selected, {id});
    expect(session.byId(id)!.span.raw, '1.2::b::');
    commands.move(TagEditorAction.next);
    expect(source.text, 'a, c, d, 1.2::b::');
    commands.move(TagEditorAction.first);
    expect(source.text, '1.2::b::, a, c, d');
  });
  test('copy, move and delete retain complete group boundaries', () {
    create('1.2::{cat, dog}::, bird');
    final ids = session.leaves.take(2).map((tag) => tag.id).toSet();
    session.setSelection(ids);
    expect(session.copySelection(), '1.2::{cat, dog}::');
    session.moveSelectedBefore(null);
    expect(source.text, 'bird, 1.2::{cat, dog}::');
    expect(session.selected, ids);
    session.deleteSelected();
    expect(source.text, 'bird');
    session.undo();
    expect(source.text, 'bird, 1.2::{cat, dog}::');
  });
  test('copying part of a group preserves the enclosing weight', () {
    create('1.2::{cat, dog}::, bird');
    session.select(session.leaves.first.id);
    expect(session.copySelection(), '1.2::{cat}::');
  });
  test('long press keeps an already-selected tag in touch multiselect', () {
    create('cat, dog');
    final id = session.leaves.first.id;
    session.select(id);
    session.beginTouchSelection(id);
    expect(session.selected, {id});
    expect(session.touchSelection, isTrue);
    session.select(session.leaves.last.id);
    expect(session.selected, hasLength(2));
  });

  group('numeric closings after numbers', () {
    late NaiSyntaxController controller;
    late TagEditorSession editor;
    void createSyntax(String text, {bool separate = true}) {
      controller = NaiSyntaxController(
        text: text,
        separateNumericWeightClosing: separate,
      );
      editor = TagEditorSession(controller);
      final createdEditor = editor;
      final createdController = controller;
      addTearDown(() {
        createdEditor.dispose();
        createdController.dispose();
      });
    }

    test('single tag weights close with a space and reset cleanly', () {
      createSyntax('year_2025, other_tags');
      editor.setSelection([editor.leaves.first.id]);
      TagEditorCommands(editor).adjustWeight(step: 0.05);
      expect(controller.text, '1.05::year_2025 ::, other_tags');
      TagEditorCommands(editor).adjustWeight(step: 0.05);
      expect(controller.text, '1.1::year_2025 ::, other_tags');
      TagEditorCommands(editor).adjustWeight(value: 1);
      expect(controller.text, 'year_2025, other_tags');
    });

    test('a group rewrap closes after its last tag', () {
      createSyntax('1.2::cat, year_2025::, bird');
      editor.selectGroup(editor.tags.first);
      TagEditorCommands(editor).adjustWeight(step: 0.05);
      expect(controller.text, '1.25::cat, year_2025 ::, bird');
    });

    test('a new multi-selection group closes after its last tag', () {
      createSyntax('year_2025, cat, a1');
      editor.setSelection(editor.leaves.skip(1).map((tag) => tag.id));
      TagEditorCommands(editor).adjustWeight(step: 0.05);
      expect(controller.text, 'year_2025, 1.05::cat, a1 ::');
    });

    test('splitting a numeric group re-closes the part left behind', () {
      createSyntax('1.2::cat, year_2025, dog::, bird');
      final leaves = editor.leaves.toList();
      editor.setSelection([leaves[2].id, leaves[3].id]);
      TagEditorCommands(editor).adjustWeight(step: 0.05);
      expect(controller.text, '{1.2::dog::, bird}, 1.2::cat, year_2025 ::');
    });

    test('a space the user already added survives with the option off', () {
      createSyntax('1.05::year_2025 ::, cat', separate: false);
      editor.setSelection([editor.leaves.first.id]);
      TagEditorCommands(editor).adjustWeight(step: 0.05);
      expect(controller.text, '1.1::year_2025 ::, cat');
    });

    test('the option off keeps the previous output', () {
      createSyntax('year_2025, cat', separate: false);
      editor.setSelection([editor.leaves.first.id]);
      TagEditorCommands(editor).adjustWeight(step: 0.05);
      expect(controller.text, '1.05::year_2025::, cat');
    });
  });

  group('undo history retention bound', () {
    test(
      'enforces defaultMaxUndoHistory across apply edits and preserves full undo/redo depth',
      () {
        create('seed');
        const totalEdits = TagEditorSession.defaultMaxUndoHistory + 25;
        for (var i = 1; i <= totalEdits; i++) {
          session.apply([PromptTextPatch(0, source.text.length, 'tag_$i')]);
        }

        expect(
          session.undoHistoryLength,
          TagEditorSession.defaultMaxUndoHistory,
        );
        expect(session.redoHistoryLength, 0);

        for (var i = totalEdits - 1; i >= 25; i--) {
          expect(session.canUndo, isTrue);
          session.undo();
          expect(source.text, 'tag_$i');
        }
        expect(session.canUndo, isFalse);
        expect(
          session.redoHistoryLength,
          TagEditorSession.defaultMaxUndoHistory,
        );

        for (var i = 26; i <= totalEdits; i++) {
          expect(session.canRedo, isTrue);
          session.redo();
          expect(source.text, 'tag_$i');
        }
        expect(session.canRedo, isFalse);
        expect(
          session.undoHistoryLength,
          TagEditorSession.defaultMaxUndoHistory,
        );
      },
    );

    test(
      'custom maxUndoHistory drops oldest snapshots FIFO and dispose releases retained stacks',
      () {
        final controller = TextEditingController(text: 'v0');
        final bounded = TagEditorSession(controller, maxUndoHistory: 3);
        addTearDown(controller.dispose);

        for (var i = 1; i <= 5; i++) {
          bounded.apply([PromptTextPatch(0, controller.text.length, 'v$i')]);
        }
        expect(bounded.undoHistoryLength, 3);

        bounded.undo();
        expect(controller.text, 'v4');
        bounded.undo();
        expect(controller.text, 'v3');
        bounded.undo();
        expect(controller.text, 'v2');
        expect(bounded.canUndo, isFalse);
        expect(bounded.redoHistoryLength, 3);

        bounded.dispose();
        expect(bounded.undoHistoryLength, 0);
        expect(bounded.redoHistoryLength, 0);
      },
    );
  });
}
