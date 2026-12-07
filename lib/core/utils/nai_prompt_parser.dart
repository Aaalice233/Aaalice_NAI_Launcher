import '../../data/models/prompt/prompt_tag.dart';

/// NAI 提示词解析器
/// 将文本提示词解析为标签列表，支持权重语法
class NaiPromptParser {
  /// NAI 权重步进值（每层括号 5%）
  static const double weightStep = 0.05;

  /// 解析提示词文本为标签列表
  static List<PromptTag> parse(String prompt) {
    if (prompt.trim().isEmpty) return [];

    final tags = <PromptTag>[];
    final segments = _splitByDelimiters(prompt);
    double? activeNumericWeight;

    for (final segment in segments) {
      final trimmed = segment.trim();
      if (trimmed.isEmpty) continue;

      final openNumericMatch = _numericWeightPrefixPattern.firstMatch(trimmed);
      if (openNumericMatch != null) {
        final parsedWeight = double.tryParse(openNumericMatch.group(1)!);
        if (parsedWeight != null && parsedWeight.isFinite) {
          final closesHere = trimmed.endsWith('::');
          final body = openNumericMatch.group(2)!.trim();
          activeNumericWeight = closesHere ? null : parsedWeight;
          if (body.isNotEmpty) {
            tags.add(
              PromptTag.create(
                text: body,
                weight: parsedWeight,
                rawSyntax: trimmed,
                syntaxType: WeightSyntaxType.numeric,
              ),
            );
          }
          continue;
        }
      }

      if (activeNumericWeight != null) {
        final closesHere = trimmed.endsWith('::');
        final body = closesHere
            ? trimmed.substring(0, trimmed.length - 2).trim()
            : trimmed;
        final inheritedWeight = activeNumericWeight;
        if (closesHere) {
          activeNumericWeight = null;
        }
        if (body.isNotEmpty) {
          tags.add(
            PromptTag.create(
              text: body,
              weight: inheritedWeight,
              rawSyntax: trimmed,
              syntaxType: WeightSyntaxType.numeric,
            ),
          );
        }
        continue;
      }

      final tag = _parseSegment(trimmed);
      if (tag != null) {
        tags.add(tag);
      }
    }

    return tags;
  }

  static final RegExp _numericWeightPrefixPattern = RegExp(
    r'^(-?\d+\.?\d*)::(.+?)(?:::)?$',
  );

  /// 按 NAI 语法边界拆分提示词，并保留每个片段的原始权重语法。
  ///
  /// 逗号仅在所有括号和 `||` 语法之外作为分隔符，因此
  /// `{{{masterpiece, best_quality}}}` 会保持为一个片段。
  static List<String> splitSegments(String prompt) =>
      _splitByDelimiters(prompt);

  /// 返回用于完整片段身份比较的稳定形式。
  ///
  /// 这里只规范化大小写和空白，不剥离权重，也不做 substring 匹配。
  static String normalizeSegment(String segment) => segment
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'\s*,\s*'), ',');

  /// 判断 [prompt] 是否包含完整且连续的 [fragment] 语义片段。
  static bool containsFragment(String prompt, String fragment) {
    final source = splitSegments(prompt).map(normalizeSegment).toList();
    final expected = splitSegments(fragment).map(normalizeSegment).toList();
    if (expected.isEmpty || expected.length > source.length) return false;

    for (var start = 0; start <= source.length - expected.length; start++) {
      var matches = true;
      for (var offset = 0; offset < expected.length; offset++) {
        if (source[start + offset] != expected[offset]) {
          matches = false;
          break;
        }
      }
      if (matches) return true;
    }
    return false;
  }

  /// 仅剥离单个片段上的权重语法，尽量保留其他字符。
  static String stripWeightSyntax(String segment) {
    final trimmed = segment.trim();
    if (trimmed.isEmpty) {
      return trimmed;
    }
    return _extractWeight(trimmed).text.trim();
  }

  /// 按分隔符拆分提示词
  /// 支持逗号分隔，同时保护特殊语法（如 || 随机选择）
  static List<String> _splitByDelimiters(String prompt) {
    final segments = <String>[];
    final buffer = StringBuffer();
    var braceDepth = 0;
    var bracketDepth = 0;
    var parenDepth = 0;
    var inPipe = false;

    for (var i = 0; i < prompt.length; i++) {
      final char = prompt[i];

      // 反斜杠只转义紧随其后的一个字符。成对反斜杠会互相转义，
      // 因此只有奇数个连续反斜杠才能保护后面的语法字符。
      if (char == '\\' && i + 1 < prompt.length) {
        buffer
          ..write(char)
          ..write(prompt[i + 1]);
        i++;
        continue;
      }

      // 不平衡的闭括号不能把深度降为负数，否则后续顶层逗号会失效。
      if (char == '{') {
        braceDepth++;
      } else if (char == '}' && braceDepth > 0) {
        braceDepth--;
      } else if (char == '[') {
        bracketDepth++;
      } else if (char == ']' && bracketDepth > 0) {
        bracketDepth--;
      } else if (char == '(') {
        parenDepth++;
      } else if (char == ')' && parenDepth > 0) {
        parenDepth--;
      }

      // 检测双竖线语法 ||
      if (char == '|' && i + 1 < prompt.length && prompt[i + 1] == '|') {
        inPipe = !inPipe;
        buffer.write('||');
        i++; // 跳过下一个 |
        continue;
      }

      // 在顶层遇到逗号时分割
      if (char == ',' &&
          braceDepth == 0 &&
          bracketDepth == 0 &&
          parenDepth == 0 &&
          !inPipe) {
        final segment = buffer.toString().trim();
        if (segment.isNotEmpty) {
          segments.add(segment);
        }
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }

    // 添加最后一个片段
    final lastSegment = buffer.toString().trim();
    if (lastSegment.isNotEmpty) {
      segments.add(lastSegment);
    }

    return segments;
  }

  /// 解析单个标签片段
  static PromptTag? _parseSegment(String segment) {
    if (segment.isEmpty) return null;

    var text = segment;
    final rawSyntax = segment;

    // 解析权重语法
    final weightResult = _extractWeight(text);
    text = weightResult.text;

    // 清理文本
    text = text.trim();
    if (text.isEmpty) return null;

    return PromptTag.create(
      text: text,
      weight: weightResult.weight,
      rawSyntax: rawSyntax,
      syntaxType: weightResult.syntaxType,
    );
  }

  /// 提取权重信息
  static _WeightResult _extractWeight(String text) {
    var weight = 1.0;
    var processedText = text;
    var syntaxType = WeightSyntaxType.none;

    // 1. 先处理 NAI 数值权重语法: weight::text::
    // 匹配: 数字::内容:: 或 数字::内容
    final naiWeightMatch = RegExp(
      r'^(-?\d+\.?\d*)::(.+?)(?:::)?$',
    ).firstMatch(text);
    if (naiWeightMatch != null) {
      final weightValue = double.tryParse(naiWeightMatch.group(1)!);
      if (weightValue != null) {
        weight = weightValue;
        processedText = naiWeightMatch.group(2)!.trim();
        return _WeightResult(processedText, weight, WeightSyntaxType.numeric);
      }
    }

    // 2. 处理无数字权重的结尾 :: (NAI格式残留)
    // 例如: "ucupumar::" -> "ucupumar"
    if (text.endsWith('::')) {
      processedText = text.substring(0, text.length - 2).trim();
      if (processedText.isNotEmpty) {
        return _WeightResult(processedText, 1.0, WeightSyntaxType.none);
      }
    }

    // 3. 处理括号权重语法：仅剥离真正包裹整段的最外层成对 {} / []
    var netLayers = 0;
    var hasBracketWrapper = false;
    while (true) {
      if (_isEnclosingPair(processedText, '{', '}')) {
        netLayers++;
        hasBracketWrapper = true;
        processedText = processedText.substring(1, processedText.length - 1);
      } else if (_isEnclosingPair(processedText, '[', ']')) {
        netLayers--;
        hasBracketWrapper = true;
        processedText = processedText.substring(1, processedText.length - 1);
      } else {
        break;
      }
    }

    if (hasBracketWrapper) {
      weight = 1.0 + (netLayers * weightStep);
      syntaxType = netLayers == 0
          ? WeightSyntaxType.none
          : WeightSyntaxType.bracket;
    }

    return _WeightResult(
      processedText.trim(),
      weight.clamp(PromptTag.minWeight, PromptTag.maxWeight),
      syntaxType,
    );
  }

  static bool _isEnclosingPair(String text, String open, String close) {
    if (text.length < 2 || !text.startsWith(open) || !text.endsWith(close)) {
      return false;
    }
    var depth = 0;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == r'\' && i + 1 < text.length) {
        i++;
        continue;
      }
      if (char == open) {
        depth++;
      } else if (char == close) {
        depth--;
        if (depth == 0) {
          return i == text.length - 1;
        }
      }
    }
    return false;
  }

  /// 将标签列表转换回提示词文本
  static String toPromptString(List<PromptTag> tags) {
    return tags
        .where((tag) => tag.enabled)
        .map((tag) => tag.toSyntaxString())
        .where((s) => s.isNotEmpty)
        .join(', ');
  }

  /// 在指定位置插入新标签
  static List<PromptTag> insertTag(
    List<PromptTag> tags,
    int index,
    String text,
  ) {
    final newTag = PromptTag.create(text: text.trim());
    final result = List<PromptTag>.from(tags);
    if (index < 0 || index > result.length) {
      result.add(newTag);
    } else {
      result.insert(index, newTag);
    }
    return result;
  }

  /// 移动标签位置
  static List<PromptTag> moveTag(
    List<PromptTag> tags,
    int oldIndex,
    int newIndex,
  ) {
    if (oldIndex < 0 || oldIndex >= tags.length) return tags;
    if (newIndex < 0 || newIndex >= tags.length) return tags;
    if (oldIndex == newIndex) return tags;

    final result = List<PromptTag>.from(tags);
    final tag = result.removeAt(oldIndex);
    result.insert(newIndex, tag);
    return result;
  }

  /// 更新标签
  static List<PromptTag> updateTag(
    List<PromptTag> tags,
    String id,
    PromptTag newTag,
  ) {
    return tags.map((tag) => tag.id == id ? newTag : tag).toList();
  }

  /// 删除标签
  static List<PromptTag> removeTag(List<PromptTag> tags, String id) {
    return tags.where((tag) => tag.id != id).toList();
  }

  /// 切换标签启用状态
  static List<PromptTag> toggleTagEnabled(List<PromptTag> tags, String id) {
    return tags.map((tag) => tag.id == id ? tag.toggleEnabled() : tag).toList();
  }

  /// 增加标签权重
  static List<PromptTag> increaseTagWeight(List<PromptTag> tags, String id) {
    return tags
        .map((tag) => tag.id == id ? tag.increaseWeight() : tag)
        .toList();
  }

  /// 减少标签权重
  static List<PromptTag> decreaseTagWeight(List<PromptTag> tags, String id) {
    return tags
        .map((tag) => tag.id == id ? tag.decreaseWeight() : tag)
        .toList();
  }
}

/// 权重解析结果
class _WeightResult {
  final String text;
  final double weight;
  final WeightSyntaxType syntaxType;

  _WeightResult(this.text, this.weight, this.syntaxType);
}
