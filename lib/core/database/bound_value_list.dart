import 'dart:convert';

// SQLite 单条语句最多绑定 32,766 个变量，数量随数据增长的集合只占一个参数传入

/// 接在列名后的条件，参数由 [boundValueList] 生成。
const inBoundValueList = 'IN (SELECT value FROM json_each(?))';

/// 把整数或字符串集合编码成 [inBoundValueList] 的那个参数。
String boundValueList(Iterable<Object> values) =>
    jsonEncode(values.toList(growable: false));
