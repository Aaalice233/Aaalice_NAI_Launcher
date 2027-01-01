import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/change_review.dart';
import 'package:nai_launcher/data/cloud_sync/review/record_shape.dart';

void main() {
  RecordShape shape({
    String? body,
    Map<String, Object?> Function(Map<String, Object?> model)? unify,
    Map<String, Object?> Function(
      Map<String, Object?> model,
      Map<String, Object?> before,
    )?
    writtenOver,
  }) => RecordShape(
    CloudSyncItemType.other,
    title: (_) => null,
    body: body,
    unify: unify,
    writtenOver: writtenOver,
    fields: const {
      'size': RecordField(CloudSyncDetailField.other, compare: _length),
    },
    container: RecordContainer('parent', (id) => id),
    orderKey: 'order',
    usageKeys: const {'count'},
    ignoredKeys: const {'createdAt', 'extension'},
    resource: const RecordResource(
      CloudSyncDetailField.file,
      describedBy: {'extension'},
    ),
  );

  test('a field comes down to what an older format cannot lack', () {
    expect(shape().comparable('size', 'four'), 4);
    for (final blank in [0, 0.0, false, '', <Object?>[], <String>{}, null]) {
      expect(shape().comparable('name', blank), isNull, reason: '$blank');
    }
  });

  // Without that, nobody could tell that a field is gone.
  test('a field that is not there is part of a record as well', () {
    final data = {'size': 'four', 'isOn': false, 'new': 1};

    expect(shape().fieldsOf({...data, 'extension': '.png'}), {
      'size': 4,
      'count': null,
      'createdAt': null,
      'parent': null,
      'order': null,
      'isOn': null,
      'new': 1,
    });
  });

  test('what is next to a model is not mixed up with it', () {
    final fields = shape(body: 'model').fieldsOf({
      'model': {'size': 'four', 'name': 'a'},
      'name': 'b',
      'extension': '.png',
    });

    expect(fields, {
      'model.size': 4,
      'model.name': 'a',
      'model.count': null,
      'model.createdAt': null,
      'model.parent': null,
      'model.order': null,
      'name': 'b',
    });
  });

  test('a write can leave some of what was there before', () {
    final keepsCount = shape(
      body: 'model',
      unify: (model) => {...model, 'size': '${model['size']}!'},
      writtenOver: (model, before) => {...model, 'count': before['count']},
    );
    Map<String, Object?> model(String size, int count) => {
      'model': {'size': size, 'count': count},
    };

    final written = model('four', 1);
    expect(
      keepsCount.fieldsOf(written, before: model('before', 2)),
      keepsCount.fieldsOf(model('four', 2)),
    );
    expect(keepsCount.fieldsOf(written), containsPair('model.count', 1));
    expect(keepsCount.fieldsOf(written), containsPair('model.size', 5));
  });
}

Object? _length(Object? value) => (value! as String).length;
