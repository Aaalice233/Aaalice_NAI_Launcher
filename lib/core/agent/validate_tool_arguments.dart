import 'agent_types.dart';

/// 工具参数校验
/// 子集实现：type/properties/required/additionalProperties/enum/items/
/// minimum/maximum。校验前先删掉可选属性上的 null（见 [_dropOptionalNulls]），
/// 返回处理后的参数。校验失败抛出
/// [FormatException]，由 loop 捕获并转为错误工具结果让模型重试。
Map<String, dynamic> validateToolArguments(
  AgentTool tool,
  ToolCallContent toolCall,
) {
  final prepared = tool.prepareArguments(toolCall.arguments);
  final args =
      _dropOptionalNulls(prepared, tool.parameters) as Map<String, dynamic>;
  _validateAgainstSchema(args, tool.parameters, path: tool.name);
  return args;
}

/// 移植自 Pi `pi-schema` coerce 第 1 遍 `dropOptionalNulls`：模型常给省略的
/// 可选属性传 null。属性不在 `required` 中、schema 不是 `$ref` 且不接受 null
/// 时，删掉该键如同省略；其余值按属性、`items`、`additionalProperties`
/// 递归。写时复制，未变化时返回原对象。Pi 的类型转换两遍与本校验器不支持的
/// `patternProperties`、元组 `items` 不移植。
Object? _dropOptionalNulls(Object? value, Map<String, dynamic> schema) {
  if (value is List) {
    final items = schema['items'];
    if (items is! Map<String, dynamic>) return value;
    List<dynamic>? out;
    for (var i = 0; i < value.length; i++) {
      final next = _dropOptionalNulls(value[i], items);
      if (identical(next, value[i])) continue;
      (out ??= List<dynamic>.of(value))[i] = next;
    }
    return out ?? value;
  }
  if (value is! Map<String, dynamic>) return value;
  return _dropOptionalNullsInObject(value, schema);
}

Map<String, dynamic> _dropOptionalNullsInObject(
  Map<String, dynamic> value,
  Map<String, dynamic> schema,
) {
  final rawProperties = schema['properties'];
  final rawAdditional = schema['additionalProperties'];
  final additional = rawAdditional is Map<String, dynamic>
      ? rawAdditional
      : null;
  if (rawProperties is! Map<String, dynamic> && additional == null) {
    return value;
  }
  final properties = rawProperties is Map<String, dynamic>
      ? rawProperties
      : const <String, dynamic>{};
  final rawRequired = schema['required'];
  final required = rawRequired is List
      ? rawRequired.toSet()
      : const <Object?>{};
  Map<String, dynamic>? out;
  void set(String key, Object? next) {
    if (identical(next, (out ?? value)[key])) return;
    (out ??= Map<String, dynamic>.of(value))[key] = next;
  }

  for (final entry in properties.entries) {
    final key = entry.key;
    final property = entry.value;
    // 本校验器不检查非对象形式的属性 schema，它们接受 null，原样保留。
    if (!value.containsKey(key) || property is! Map<String, dynamic>) {
      continue;
    }
    final isRef = property[r'$ref'] is String;
    if (value[key] == null &&
        !required.contains(key) &&
        !isRef &&
        !_acceptsNull(property)) {
      (out ??= Map<String, dynamic>.of(value)).remove(key);
      continue;
    }
    set(key, _dropOptionalNulls(value[key], property));
  }
  if (additional != null) {
    for (final key in value.keys) {
      if (properties.containsKey(key)) continue;
      set(key, _dropOptionalNulls(value[key], additional));
    }
  }
  return out ?? value;
}

/// 对应 Pi 的 `passes(property, base, null)`：用同一套校验判断 schema 是否
/// 接受 null，类型列表、含 null 的 enum 等写法因此与校验结果保持一致。
bool _acceptsNull(Map<String, dynamic> schema) {
  try {
    _validateAgainstSchema(null, schema, path: '');
    return true;
  } on FormatException {
    return false;
  }
}

void _validateAgainstSchema(
  Object? value,
  Map<String, dynamic> schema, {
  required String path,
}) {
  final type = schema['type'];
  if (type is String && !_matchesType(value, type)) {
    throw FormatException('$path: expected $type, got ${_typeName(value)}');
  }
  final enumValues = schema['enum'];
  if (enumValues is List && !enumValues.contains(value)) {
    throw FormatException(
      '$path: value must be one of ${enumValues.join(', ')}',
    );
  }
  if (value is num) {
    final minimum = schema['minimum'];
    if (minimum is num && value < minimum) {
      throw FormatException('$path: value must be at least $minimum');
    }
    final maximum = schema['maximum'];
    if (maximum is num && value > maximum) {
      throw FormatException('$path: value must be at most $maximum');
    }
  }
  if (value is Map<String, dynamic>) {
    final required = schema['required'];
    if (required is List) {
      for (final key in required) {
        if (key is String && !value.containsKey(key)) {
          throw FormatException('$path: missing required property "$key"');
        }
      }
    }
    final properties = schema['properties'];
    if (schema['additionalProperties'] == false) {
      final allowed = properties is Map<String, dynamic>
          ? properties.keys.toSet()
          : const <String>{};
      for (final key in value.keys) {
        if (!allowed.contains(key)) {
          throw FormatException('$path: unknown property "$key"');
        }
      }
    }
    if (properties is Map<String, dynamic>) {
      for (final entry in properties.entries) {
        if (value.containsKey(entry.key) &&
            entry.value is Map<String, dynamic>) {
          _validateAgainstSchema(
            value[entry.key],
            entry.value as Map<String, dynamic>,
            path: '$path.${entry.key}',
          );
        }
      }
    }
  }
  if (value is List) {
    final items = schema['items'];
    if (items is Map<String, dynamic>) {
      for (var i = 0; i < value.length; i++) {
        _validateAgainstSchema(value[i], items, path: '$path[$i]');
      }
    }
  }
}

bool _matchesType(Object? value, String type) {
  switch (type) {
    case 'string':
      return value is String;
    case 'number':
      return value is num;
    case 'integer':
      return value is int || (value is num && value == value.roundToDouble());
    case 'boolean':
      return value is bool;
    case 'array':
      return value is List;
    case 'object':
      return value is Map;
    case 'null':
      return value == null;
    default:
      return true;
  }
}

String _typeName(Object? value) {
  if (value == null) return 'null';
  if (value is String) return 'string';
  if (value is bool) return 'boolean';
  if (value is int) return 'integer';
  if (value is num) return 'number';
  if (value is List) return 'array';
  if (value is Map) return 'object';
  return value.runtimeType.toString();
}
