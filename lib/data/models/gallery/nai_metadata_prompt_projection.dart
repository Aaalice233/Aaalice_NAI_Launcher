import 'dart:convert';
import 'dart:typed_data';

import '../../../core/constants/api_constants.dart';
import '../../../core/enums/precise_ref_type.dart';
import '../../../core/utils/nai_prompt_parser.dart';
import '../../../core/utils/portable_logger.dart';
import '../image/image_params.dart';
import 'nai_image_metadata.dart';

/// 判定 [source] 从 [start] 起是否逐段等于 [expected]（trim 后大小写不敏感）。
///
/// 固定词的剥离与回填必须共用这一条规则，否则会出现"判定说能剥、实际没剥"。
bool promptSegmentsMatchAt(
  List<String> source,
  List<String> expected,
  int start,
) {
  if (expected.isEmpty ||
      start < 0 ||
      start + expected.length > source.length) {
    return false;
  }
  for (var offset = 0; offset < expected.length; offset++) {
    if (NaiPromptParser.normalizeSegment(source[start + offset]) !=
        NaiPromptParser.normalizeSegment(expected[offset])) {
      return false;
    }
  }
  return true;
}

/// Projects imported metadata into prompt text and reusable image references.
///
/// This keeps display/copy policy separate from the persisted Hive/Freezed
/// record while preserving the model's compatibility getters.
class NaiMetadataPromptProjection {
  const NaiMetadataPromptProjection(this.metadata);

  final NaiImageMetadata metadata;

  bool get hasData =>
      metadata.prompt.isNotEmpty ||
      metadata.negativePrompt.isNotEmpty ||
      metadata.characterPrompts.isNotEmpty ||
      metadata.characterNegativePrompts.isNotEmpty ||
      metadata.characterInfos.isNotEmpty ||
      metadata.seed != null ||
      metadata.vibeReferences.isNotEmpty ||
      metadata.preciseReferenceImages.isNotEmpty;

  bool get hasRecordedTransparentBackgroundTag =>
      metadata.transparentBackground == true &&
      NaiPromptParser.splitSegments(metadata.prompt).any(
        (tag) =>
            tag.trim().toLowerCase() ==
            QualityTags.transparentBackgroundTag.toLowerCase(),
      );

  bool get hasCharacters => metadata.characterPrompts.isNotEmpty;

  String characterPositive(int index) {
    final prompt = metadata.characterPrompts.elementAtOrNull(index) ?? '';
    if (prompt.trim().isNotEmpty) return prompt;
    return metadata.characterInfos.elementAtOrNull(index)?.prompt ?? prompt;
  }

  bool get hasSeparatedFields =>
      metadata.fixedPrefixTags.isNotEmpty ||
      metadata.fixedSuffixTags.isNotEmpty ||
      metadata.fixedNegativePrefixTags.isNotEmpty ||
      metadata.fixedNegativeSuffixTags.isNotEmpty ||
      metadata.qualityTags.isNotEmpty ||
      metadata.transparentBackground == true ||
      metadata.characterInfos.isNotEmpty ||
      metadata.vibeReferences.isNotEmpty ||
      metadata.preciseReferenceImages.isNotEmpty;

  List<PreciseReference> get preciseReferences {
    final results = <PreciseReference>[];
    for (var i = 0; i < metadata.preciseReferenceImages.length; i++) {
      try {
        final image = Uint8List.fromList(
          base64Decode(metadata.preciseReferenceImages[i]),
        );
        final settings = parsePreciseReferenceDescription(
          i < metadata.preciseReferenceTypes.length
              ? metadata.preciseReferenceTypes[i]
              : null,
        );
        results.add(
          PreciseReference(
            image: image,
            type: settings.type,
            preferSameOutfit: settings.preferSameOutfit,
            strength: i < metadata.preciseReferenceStrengths.length
                ? metadata.preciseReferenceStrengths[i]
                : 1.0,
            fidelity: i < metadata.preciseReferenceFidelities.length
                ? metadata.preciseReferenceFidelities[i]
                : 1.0,
          ),
        );
      } catch (error) {
        PortableLogger.w(
          'Failed to decode precise reference image at index $i: $error',
          'NaiImageMetadata',
        );
      }
    }
    return results;
  }

  String get mainPrompt {
    if (!hasSeparatedFields) return metadata.prompt;

    final mainTags = _splitPromptSegments(metadata.prompt);
    var removed = false;
    removed =
        _removeLeadingSegments(
          mainTags,
          _splitPromptEntries(metadata.fixedPrefixTags),
        ) ||
        removed;
    removed =
        _removeTrailingSegments(
          mainTags,
          _splitPromptEntries(metadata.qualityTags),
        ) ||
        removed;
    if (hasRecordedTransparentBackgroundTag) {
      removed =
          _removeTrailingSegments(mainTags, const [
            QualityTags.transparentBackgroundTag,
          ]) ||
          removed;
    }
    removed =
        _removeTrailingSegments(
          mainTags,
          _splitPromptEntries(metadata.fixedSuffixTags),
        ) ||
        removed;
    if (!removed) return metadata.prompt;
    return mainTags.join(', ');
  }

  String get promptWithoutFixedTags => buildPositivePromptSelection(
    includeMainPrompt: true,
    includeCharacterPrompts: false,
    includeQualityTags: true,
    includeFixedTags: false,
  );

  /// 发送时 UC 预设拼在最外层：`[预设][固定前缀][主负面][固定后缀]`，
  /// 识别负向固定词前必须先拆掉预设。
  UcPresetSplit get negativePresetSplit {
    final ucPreset = metadata.ucPreset;
    if (ucPreset == null) {
      return (preset: '', body: metadata.negativePrompt.trim());
    }
    return UcPresets.splitPresetByInt(
      metadata.negativePrompt,
      metadata.importableModel,
      ucPreset,
    );
  }

  /// 不含 UC 预设与负向固定词的负面，与正面的 [mainPrompt] 对应。
  String get mainNegativePrompt {
    final body = negativePresetSplit.body;
    final prefix = _splitPromptEntries(metadata.fixedNegativePrefixTags);
    final suffix = _splitPromptEntries(metadata.fixedNegativeSuffixTags);
    if (prefix.isEmpty && suffix.isEmpty) return body;

    final tags = _splitPromptSegments(body);
    _removeLeadingSegments(tags, prefix);
    _removeTrailingSegments(tags, suffix);
    return tags.join(', ');
  }

  String get fullPrompt => _appendCharacterPrompts(metadata.prompt);

  String get fullPromptWithoutFixedTags => buildPositivePromptSelection(
    includeMainPrompt: true,
    includeCharacterPrompts: true,
    includeQualityTags: true,
    includeFixedTags: false,
  );

  String buildPositivePromptSelection({
    required bool includeMainPrompt,
    required bool includeCharacterPrompts,
    required bool includeQualityTags,
    required bool includeFixedTags,
  }) {
    final tags = <String>[];
    if (includeFixedTags) tags.addAll(metadata.fixedPrefixTags);

    final body = hasSeparatedFields ? mainPrompt : metadata.prompt.trim();
    if (includeMainPrompt && body.isNotEmpty) tags.add(body);

    if (includeFixedTags) tags.addAll(metadata.fixedSuffixTags);
    if (includeQualityTags) {
      if (hasRecordedTransparentBackgroundTag &&
          !metadata.qualityTags.any(
            (tag) =>
                tag.trim().toLowerCase() ==
                QualityTags.transparentBackgroundTag.toLowerCase(),
          )) {
        tags.add(QualityTags.transparentBackgroundTag);
      }
      tags.addAll(metadata.qualityTags);
    }

    var result = tags
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty)
        .join(', ');
    if (includeCharacterPrompts) {
      result = _appendCharacterPrompts(result);
    }
    return result;
  }

  String _appendCharacterPrompts(String basePrompt) {
    if (!hasCharacters) return basePrompt;

    final buffer = StringBuffer(basePrompt);
    for (final characterPrompt in metadata.characterPrompts) {
      if (characterPrompt.isEmpty) continue;
      if (buffer.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln();
      }
      buffer
        ..write('| ')
        ..write(characterPrompt);
    }
    return buffer.toString();
  }

  String get displayNegativePrompt => metadata.negativePrompt;

  String get sizeString {
    if (metadata.width != null && metadata.height != null) {
      return '${metadata.width} x ${metadata.height}';
    }
    return '';
  }

  String get displaySampler {
    final sampler = metadata.sampler;
    if (sampler == null) return '';
    return sampler
        .replaceAll('k_', '')
        .replaceAll('_', ' ')
        .split(' ')
        .where((word) => word.isNotEmpty)
        .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
        .join(' ');
  }

  static List<String> _splitPromptSegments(String text) =>
      NaiPromptParser.splitSegments(text);

  static List<String> _splitPromptEntries(List<String> entries) =>
      entries.expand(_splitPromptSegments).toList();

  static bool _removeLeadingSegments(
    List<String> source,
    List<String> expected,
  ) {
    if (!promptSegmentsMatchAt(source, expected, 0)) return false;
    source.removeRange(0, expected.length);
    return true;
  }

  static bool _removeTrailingSegments(
    List<String> source,
    List<String> expected,
  ) {
    final offset = source.length - expected.length;
    if (!promptSegmentsMatchAt(source, expected, offset)) return false;
    source.removeRange(offset, source.length);
    return true;
  }
}
