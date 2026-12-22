import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/validate_tool_arguments.dart';

void main() {
  const tool = _BoundedTool();

  test('validates JSON Schema minimum and maximum', () {
    expect(
      () => validateToolArguments(
        tool,
        const ToolCallContent(
          id: 'below',
          name: 'bounded',
          arguments: {'value': 0},
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => validateToolArguments(
        tool,
        const ToolCallContent(
          id: 'above',
          name: 'bounded',
          arguments: {'value': 11},
        ),
      ),
      throwsFormatException,
    );
    expect(
      validateToolArguments(
        tool,
        const ToolCallContent(
          id: 'valid',
          name: 'bounded',
          arguments: {'value': 5},
        ),
      ),
      {'value': 5},
    );
  });

  test('rejects unknown properties for strict objects recursively', () {
    expect(
      () => validateToolArguments(
        tool,
        const ToolCallContent(
          id: 'top-level-extra',
          name: 'bounded',
          arguments: {'value': 5, 'unexpected': true},
        ),
      ),
      throwsFormatException,
    );
    expect(
      () => validateToolArguments(
        tool,
        const ToolCallContent(
          id: 'nested-extra',
          name: 'bounded',
          arguments: {
            'value': 5,
            'options': {'enabled': true, 'unexpected': true},
          },
        ),
      ),
      throwsFormatException,
    );
    expect(
      validateToolArguments(
        tool,
        const ToolCallContent(
          id: 'strict-valid',
          name: 'bounded',
          arguments: {
            'value': 5,
            'options': {'enabled': true},
          },
        ),
      ),
      {
        'value': 5,
        'options': {'enabled': true},
      },
    );
  });

  group('optional nulls', () {
    const nullable = _NullableTool();
    Map<String, dynamic> validate(Map<String, dynamic> arguments) =>
        validateToolArguments(
          nullable,
          ToolCallContent(id: 'call', name: 'nullable', arguments: arguments),
        );

    test('drops a null optional property whose schema rejects null', () {
      expect(validate({'name': 'n', 'count': null}), {'name': 'n'});
    });

    test('still rejects a null required property', () {
      expect(
        () => validate({'name': null}),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('nullable.name: expected string, got null'),
          ),
        ),
      );
      expect(
        () => validate({
          'name': 'n',
          'nested': {'label': null},
        }),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('nullable.nested.label: expected string, got null'),
          ),
        ),
      );
    });

    test('keeps null where the schema accepts it', () {
      final result = validate({
        'name': 'n',
        'category_id': null,
        'mode': null,
        'anything': null,
      });
      expect(result, {
        'name': 'n',
        'category_id': null,
        'mode': null,
        'anything': null,
      });
    });

    test('leaves a null on a \$ref property for validation', () {
      expect(
        () => validate({'name': 'n', 'linked': null}),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('nullable.linked: expected string, got null'),
          ),
        ),
      );
    });

    test('drops nulls inside nested objects and array items', () {
      expect(
        validate({
          'name': 'n',
          'nested': {'x': null, 'label': 'a'},
          'rows': [
            {'x': null},
            {'x': 1},
          ],
        }),
        {
          'name': 'n',
          'nested': {'label': 'a'},
          'rows': [
            <String, dynamic>{},
            {'x': 1},
          ],
        },
      );
    });

    test('recurses into additionalProperties schemas', () {
      expect(
        validate({
          'name': 'n',
          'extra': {
            'first': {'y': null},
            'second': {'y': 2},
          },
        }),
        {
          'name': 'n',
          'extra': {
            'first': <String, dynamic>{},
            'second': {'y': 2},
          },
        },
      );
    });

    test('copies on write and returns the input when nothing changes', () {
      final rows = <dynamic>[
        <String, dynamic>{'x': 1},
      ];
      final nested = <String, dynamic>{'x': 1, 'label': 'a'};
      final input = <String, dynamic>{
        'name': 'n',
        'count': null,
        'nested': nested,
        'rows': rows,
      };

      final result = validate(input);

      expect(result, isNot(same(input)));
      expect(input, containsPair('count', null));
      expect(result.containsKey('count'), isFalse);
      expect(result['nested'], same(nested));
      expect(result['rows'], same(rows));

      final unchanged = <String, dynamic>{'name': 'n', 'nested': nested};
      expect(validate(unchanged), same(unchanged));
    });
  });
}

class _NullableTool extends AgentTool {
  const _NullableTool()
    : super(
        name: 'nullable',
        label: 'Nullable',
        description: 'Test tool',
        parameters: const {
          'type': 'object',
          'properties': {
            'name': {'type': 'string'},
            'count': {'type': 'number'},
            'category_id': {
              'type': ['string', 'null'],
            },
            'mode': {
              'enum': ['a', null],
            },
            'anything': <String, dynamic>{},
            'linked': {r'$ref': '#/definitions/name', 'type': 'string'},
            'nested': {
              'type': 'object',
              'properties': {
                'x': {'type': 'number'},
                'label': {'type': 'string'},
              },
              'required': ['label'],
            },
            'rows': {
              'type': 'array',
              'items': {
                'type': 'object',
                'properties': {
                  'x': {'type': 'number'},
                },
              },
            },
            'extra': {
              'type': 'object',
              'additionalProperties': {
                'type': 'object',
                'properties': {
                  'y': {'type': 'number'},
                },
              },
            },
          },
          'required': ['name'],
          'additionalProperties': false,
        },
      );

  @override
  Future<AgentToolResult> execute(
    String toolCallId,
    Map<String, dynamic> params, [
    AbortSignal? signal,
    AgentToolUpdateCallback? onUpdate,
  ]) async {
    return AgentToolResult(content: const [], details: const {});
  }
}

class _BoundedTool extends AgentTool {
  const _BoundedTool()
    : super(
        name: 'bounded',
        label: 'Bounded',
        description: 'Test tool',
        parameters: const {
          'type': 'object',
          'properties': {
            'value': {'type': 'number', 'minimum': 1, 'maximum': 10},
            'options': {
              'type': 'object',
              'properties': {
                'enabled': {'type': 'boolean'},
              },
              'additionalProperties': false,
            },
          },
          'required': ['value'],
          'additionalProperties': false,
        },
      );

  @override
  Future<AgentToolResult> execute(
    String toolCallId,
    Map<String, dynamic> params, [
    AbortSignal? signal,
    AgentToolUpdateCallback? onUpdate,
  ]) async {
    return AgentToolResult(content: const [], details: const {});
  }
}
