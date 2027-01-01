import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/change_review.dart';

void main() {
  CloudSyncItemChange change(
    String id, {
    CloudSyncItemChangeKind kind = CloudSyncItemChangeKind.modified,
    CloudSyncChangeOrigin origin = CloudSyncChangeOrigin.cloud,
    Set<String> requires = const {},
  }) => CloudSyncItemChange(
    id: id,
    category: CloudSyncItemCategory.tagLibrary,
    type: CloudSyncItemType.tagEntry,
    kind: kind,
    origin: origin,
    requires: requires,
  );

  test('only what this device cannot lose is ticked from the start', () {
    final ticked = {
      for (final kind in CloudSyncItemChangeKind.values)
        for (final origin in CloudSyncChangeOrigin.values)
          if (change('', kind: kind, origin: origin).selectedByDefault)
            (kind, origin),
    };

    expect(ticked, {
      (CloudSyncItemChangeKind.modified, CloudSyncChangeOrigin.cloud),
      (CloudSyncItemChangeKind.added, CloudSyncChangeOrigin.cloud),
      (CloudSyncItemChangeKind.added, CloudSyncChangeOrigin.unknown),
    });
  });

  test('everything but plain additions has to be confirmed', () {
    final unasked = {
      for (final kind in CloudSyncItemChangeKind.values)
        for (final origin in CloudSyncChangeOrigin.values)
          if (!change('', kind: kind, origin: origin).needsConfirmation)
            (kind, origin),
    };

    expect(unasked, {
      (CloudSyncItemChangeKind.added, CloudSyncChangeOrigin.cloud),
      (CloudSyncItemChangeKind.added, CloudSyncChangeOrigin.unknown),
    });
  });

  group('selection rules', () {
    const added = CloudSyncItemChangeKind.added;
    final rules = CloudSyncSelectionRules([
      change('parent', kind: added),
      change('child', kind: added, requires: {'parent'}),
      change('entry', kind: added, requires: {'child'}),
      change('mine', origin: CloudSyncChangeOrigin.local, requires: {'child'}),
      change('other', kind: added),
    ]);

    test('ticking an item ticks what it needs', () {
      expect(rules.select(const {}, ['mine']), {'mine', 'child', 'parent'});
      expect(rules.select({'other'}, ['parent']), {'other', 'parent'});
    });

    test('unticking an item unticks what needs it', () {
      const all = {'parent', 'child', 'entry', 'mine', 'other'};
      expect(rules.deselect(all, ['parent']), {'other'});
      expect(rules.deselect(all, ['entry']), {
        'parent',
        'child',
        'mine',
        'other',
      });
    });

    test('unknown ids are left out', () {
      expect(rules.select(const {}, ['gone']), isEmpty);
      expect(rules.deselect({'other'}, ['gone']), {'other'});
    });

    test('defaults include what the ticked items need', () {
      expect(rules.defaults, {'parent', 'child', 'entry', 'other'});
      expect(
        CloudSyncSelectionRules([
          change('folder', kind: added, origin: CloudSyncChangeOrigin.local),
          change('entry', requires: {'folder'}),
        ]).defaults,
        {'entry', 'folder'},
      );
    });
  });
}
