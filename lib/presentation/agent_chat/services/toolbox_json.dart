import 'defined_agent_tool.dart';

Map<String, dynamic> toolboxObject({
  Map<String, dynamic> properties = const {},
  List<String> required = const [],
}) => {
  'type': 'object',
  'properties': properties,
  'required': required,
  'additionalProperties': false,
};

Map<String, dynamic> toolboxSingleKeyObject(
  String key, {
  Map<String, dynamic> schema = const {'type': 'string'},
}) => toolboxObject(properties: {key: schema}, required: [key]);

Map<String, dynamic> toolboxInt({
  int? minimum,
  int? maximum,
  String? description,
}) => {
  'type': 'integer',
  if (minimum != null) 'minimum': minimum,
  if (maximum != null) 'maximum': maximum,
  if (description != null) 'description': description,
};

Map<String, dynamic> toolboxEnum(
  List<String> values, {
  String? description,
}) => {
  'type': 'string',
  'enum': values,
  if (description != null) 'description': description,
};

Map<String, dynamic> toolboxStringArray({
  int? minItems,
  int? maxItems,
  Map<String, dynamic> items = const {'type': 'string'},
  String? description,
}) => {
  'type': 'array',
  'items': items,
  if (minItems != null) 'minItems': minItems,
  if (maxItems != null) 'maxItems': maxItems,
  if (description != null) 'description': description,
};

List<String> toolboxStrings(dynamic value) =>
    (value as List? ?? const []).map((item) => item.toString()).toList();

String toolboxTrimmedString(Map<String, dynamic> params, String key) =>
    (params[key] as String? ?? '').trim();

int toolboxClampedInt(
  Map<String, dynamic> params,
  String key, {
  required int fallback,
  required int min,
  required int max,
}) => ((params[key] as num?)?.toInt() ?? fallback).clamp(min, max);

double? toolboxDouble(Map<String, dynamic> params, String key) =>
    (params[key] as num?)?.toDouble();

String? toolboxNullableUpdate(
  Map<String, dynamic> params,
  String key, {
  required String? current,
  String? clearKey,
}) {
  if (clearKey != null && params[clearKey] == true) return null;
  return params.containsKey(key) ? params[key] as String? : current;
}

DefinedAgentTool toolboxIdTool({
  required String name,
  required String label,
  required String description,
  required String idKey,
  required Future<bool> Function(String id) execute,
  bool requireNonEmpty = true,
  String errorCode = 'not_found',
  String? errorMessage,
}) => DefinedAgentTool(
  name: name,
  label: label,
  description: description,
  parameters: toolboxSingleKeyObject(
    idKey,
    schema: requireNonEmpty
        ? const {'type': 'string', 'minLength': 1}
        : const {'type': 'string'},
  ),
  executeFn: (_, params) async {
    final id = params[idKey] as String;
    final changed = await execute(id);
    return changed
        ? agentToolOk({idKey: id})
        : agentToolError(
            errorCode,
            errorMessage ?? '$label target was not found.',
          );
  },
);

DefinedAgentTool toolboxIndexTool({
  required String name,
  required String label,
  required String description,
  required int Function() max,
  required void Function(int index) action,
}) => DefinedAgentTool(
  name: name,
  label: label,
  description: description,
  parameters: toolboxSingleKeyObject('index', schema: toolboxInt(minimum: 0)),
  executeFn: (_, params) async {
    final index = params['index'] as int;
    if (index >= max()) {
      return agentToolError('invalid_index', 'Index out of range.');
    }
    action(index);
    return agentToolOk({'index': index});
  },
);
