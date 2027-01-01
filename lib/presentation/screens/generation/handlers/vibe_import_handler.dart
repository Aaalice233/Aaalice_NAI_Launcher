import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Import for locale-aware string comparison

import '../../../../core/platform/import_file_picker.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../../core/utils/vibe_file_parser.dart';
import '../../../../core/utils/vibe_performance_diagnostics.dart';
import '../../../../data/models/vibe/vibe_library_entry.dart';
import '../../../../data/models/vibe/vibe_reference.dart';
import '../../../../data/services/vibe_file_storage_service.dart';
import '../../../../data/services/vibe_library_storage_service.dart';
import '../../../adaptive/adaptive_presenter.dart';
import '../../../utils/card_drop_reader.dart';
import '../../../utils/import_file_selection.dart';
import '../../../providers/image_generation_provider.dart';
import '../../../providers/vibe_library_provider.dart';
import '../../../widgets/common/app_toast.dart';
import '../../../widgets/common/editable_double_field.dart';
import '../../../widgets/common/themed_slider.dart';
import '../../vibe_library/widgets/vibe_selector_dialog.dart';

/// Vibe 导入处理器
///
/// 封装 Vibe 文件导入相关逻辑，包括：
/// - 从文件系统选择并导入 Vibe 文件
/// - 将原始图片加入列表，按用户最终参数延迟编码
/// - 保存到 Vibe 库
/// - 从 Vibe 库导入
class VibeImportHandler {
  VibeImportHandler({required this.ref, required this.context});

  final WidgetRef ref;
  final BuildContext context;

  static const String _tag = 'VibeImportHandler';
  static const _importExtensions = [
    'png',
    'jpg',
    'jpeg',
    'webp',
    'naiv4vibe',
    'naiv4vibebundle',
  ];

  /// 从文件系统选择并导入 Vibe 文件
  ///
  /// 支持格式：png, jpg, jpeg, webp, naiv4vibe, naiv4vibebundle
  /// 原始图片会直接加入列表，用户可调整参数后主动编码或在生成时自动编码。
  Future<void> importFromFiles() async {
    final span = VibePerformanceDiagnostics.start(
      'importHandler.importFromFiles',
    );
    var pickedFiles = 0;
    var parsedFiles = 0;
    var parsedVibes = 0;
    var addedVibes = 0;
    try {
      // 通过路径异步读取文件内容，避免阻塞 UI
      // lockParentWindow: true 在 Windows 上可提高对话框打开性能
      final picked = await pickImportFiles(
        extensions: _importExtensions,
        lockParentWindow: true,
      );
      if (picked == null || !context.mounted) return;

      pickedFiles = picked.length;
      final files = await takeSupportedImportFiles(
        context,
        picked,
        extensions: _importExtensions,
      );
      if (files.isEmpty || !context.mounted) return;

      final notifier = ref.read(generationParamsNotifierProvider.notifier);
      for (final file in files) {
        Uint8List? bytes;
        final String fileName = file.name;

        // 优先使用已加载的字节（如果有），否则通过路径读取
        if (file.bytes != null) {
          bytes = file.bytes;
        } else if (file.path != null) {
          bytes = await File(file.path!).readAsBytes();
        }

        if (bytes != null) {
          try {
            final vibes = await VibeFileParser.parseFile(fileName, bytes);
            parsedFiles++;
            parsedVibes += vibes.length;

            notifier.addVibeReferences(vibes);
            addedVibes += vibes.length;
          } catch (e) {
            if (context.mounted) {
              AppLogger.e('Failed to parse file: $fileName', e, null, _tag);
              AppToast.error(context, context.l10n.vibe_import_fileParseFailed);
            }
          }
        }
      }
      // 保存生成状态
      await notifier.saveGenerationState();
    } catch (e) {
      AppLogger.e('File selection failed', e, null, _tag);
      if (context.mounted) {
        AppToast.error(context, context.l10n.vibe_import_fileSelectionFailed);
      }
    } finally {
      span.finish(
        details: {
          'pickedFiles': pickedFiles,
          'parsedFiles': parsedFiles,
          'parsedVibes': parsedVibes,
          'addedVibes': addedVibes,
        },
      );
    }
  }

  /// Resolve and validate the complete set before changing generation inputs.
  Future<int> importDroppedResources(
    List<CardDroppedResource> resources,
  ) async {
    final notifier = ref.read(generationParamsNotifierProvider.notifier);
    final storage = ref.read(vibeLibraryStorageServiceProvider);
    final fileStorage = ref.read(vibeFileStorageServiceProvider);
    final groups = <({List<VibeReference> vibes, String? libraryId})>[];
    for (final resource in resources) {
      final entry = resource.vibe;
      final List<VibeReference> vibes;
      if (entry == null) {
        final file = resource.image;
        vibes = await VibeFileParser.parseFile(file.fileName, file.bytes);
      } else if (entry.isBundle) {
        final path = entry.filePath;
        if (path == null) {
          throw StateError('Vibe Bundle file is unavailable: ${entry.id}');
        }
        vibes = (await fileStorage.extractVibesFromBundle(path))
            .map((vibe) => vibe.copyWith(bundleSource: entry.displayName))
            .toList();
        if (vibes.length != entry.bundledVibeCount) {
          throw StateError('Vibe Bundle contents are incomplete: ${entry.id}');
        }
      } else {
        vibes = [entry.toVibeReference()];
      }
      if (vibes.isEmpty) {
        throw StateError('The dropped resource contains no Vibes');
      }
      groups.add((vibes: vibes, libraryId: entry?.id));
    }
    if (!context.mounted) return 0;
    final all = groups.expand((group) => group.vibes).toList();
    notifier.validateVibeReferenceBatch(all);
    // No asynchronous gap between validation and applying the ordered groups.
    for (final group in groups) {
      notifier.addVibeReferences(
        group.vibes,
        recordUsage: group.libraryId == null,
      );
    }
    await notifier.saveGenerationState();
    for (final group in groups) {
      if (group.libraryId != null) {
        await storage.incrementUsedCount(group.libraryId!);
      }
    }
    return all.length;
  }

  /// 从库导入 Vibes
  ///
  /// 显示选择器对话框，支持替换或追加模式
  Future<void> importFromLibrary() async {
    final span = VibePerformanceDiagnostics.start(
      'importHandler.importFromLibrary',
    );
    final storageService = ref.read(vibeLibraryStorageServiceProvider);
    var selectedEntries = 0;
    var totalAdded = 0;
    var bundleEntries = 0;
    var replacedExisting = false;

    try {
      // 显示选择器对话框
      final result = await VibeSelectorDialog.show(
        context: context,
        initialSelectedIds: const {},
        showReplaceOption: true,
        title: context.l10n.vibe_import_title,
      );

      if (result == null || result.selectedEntries.isEmpty) return;
      selectedEntries = result.selectedEntries.length;

      final notifier = ref.read(generationParamsNotifierProvider.notifier);

      if (result.shouldReplace) {
        // 替换模式：清除现有并添加新的
        notifier.clearVibeReferences();
        replacedExisting = true;
      }

      // 处理每个选中的条目（支持 bundle 展开）
      for (final selectedEntry in result.selectedEntries) {
        final currentCount = ref
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4
            .length;
        if (currentCount >= 16) break;

        var addedForEntry = 0;
        var canRecordUsage = selectedEntry.filePath != null;

        if (selectedEntry.isBundle) {
          bundleEntries++;
          final hydratedEntry = selectedEntry.filePath == null
              ? await storageService.getEntry(selectedEntry.id)
              : null;
          final importEntry = hydratedEntry ?? selectedEntry;
          canRecordUsage = canRecordUsage || hydratedEntry != null;

          // 从 bundle 提取 vibes；display entry 已包含 filePath 和数量缓存。
          addedForEntry = await extractAndAddBundleVibes(importEntry);
          totalAdded += addedForEntry;
        } else {
          final hydratedEntry = await storageService.getEntry(selectedEntry.id);
          final importEntry = hydratedEntry ?? selectedEntry;
          canRecordUsage = canRecordUsage || hydratedEntry != null;

          // 普通 vibe
          final existingNames = ref
              .read(generationParamsNotifierProvider)
              .vibeReferencesV4
              .map((v) => v.displayName)
              .toSet();
          if (!existingNames.contains(importEntry.displayName)) {
            final vibe = importEntry.toVibeReference();
            notifier.addVibeReferences([vibe], recordUsage: false);
            addedForEntry = 1;
            totalAdded++;
          }
        }

        // 仅在真正添加成功后记录一次库条目使用次数。
        if (addedForEntry > 0 && canRecordUsage) {
          await storageService.incrementUsedCount(selectedEntry.id);
        }
      }

      if (context.mounted) {
        AppToast.success(context, context.l10n.vibe_import_result(totalAdded));
      }
    } catch (e, stackTrace) {
      AppLogger.e('Failed to import from library', e, stackTrace, _tag);
      if (context.mounted) {
        AppToast.error(context, context.l10n.vibe_import_importFailed);
      }
    } finally {
      span.finish(
        details: {
          'selectedEntries': selectedEntries,
          'bundleEntries': bundleEntries,
          'totalAdded': totalAdded,
          'replacedExisting': replacedExisting,
        },
      );
    }
  }

  /// 从 bundle 提取 vibes 并添加到生成参数
  ///
  /// 返回实际添加的数量
  Future<int> extractAndAddBundleVibes(VibeLibraryEntry entry) async {
    return _addBundleVibesToGeneration(
      entry: entry,
      maxCount: 16,
      showToast: false,
    );
  }

  /// 添加 bundle vibes 到生成参数
  Future<int> _addBundleVibesToGeneration({
    required VibeLibraryEntry entry,
    required int maxCount,
    required bool showToast,
  }) async {
    final span = VibePerformanceDiagnostics.start(
      'importHandler.addBundleVibesToGeneration',
      details: {
        'entryId': entry.id,
        'bundledVibes': entry.bundledVibeCount,
        'maxCount': maxCount,
        'showToast': showToast,
      },
    );
    final notifier = ref.read(generationParamsNotifierProvider.notifier);
    final currentCount = ref
        .read(generationParamsNotifierProvider)
        .vibeReferencesV4
        .length;
    final availableSlots = maxCount - currentCount;
    var extractedCount = 0;

    try {
      if (availableSlots <= 0 || entry.filePath == null) return 0;

      final fileStorage = ref.read(vibeFileStorageServiceProvider);
      final extractLimit = entry.bundledVibeCount
          .clamp(0, availableSlots)
          .toInt();
      final extractedVibes = await fileStorage.extractVibesFromBundle(
        entry.filePath!,
        limit: extractLimit,
      );

      if (extractedVibes.isNotEmpty) {
        // 设置 bundle 来源
        final vibesWithSource = extractedVibes
            .map((vibe) => vibe.copyWith(bundleSource: entry.displayName))
            .toList();
        notifier.addVibeReferences(vibesWithSource, recordUsage: false);

        if (showToast && context.mounted) {
          AppToast.success(
            context,
            context.l10n.vibe_addedCount(extractedVibes.length),
          );
        }
      }
      extractedCount = extractedVibes.length;

      return extractedVibes.length;
    } catch (e, stackTrace) {
      AppLogger.e('Failed to extract vibes from bundle', e, stackTrace, _tag);
      return 0;
    } finally {
      span.finish(
        details: {
          'availableSlots': availableSlots,
          'extracted': extractedCount,
        },
      );
    }
  }

  /// 保存 Vibes 到库
  ///
  /// 显示保存对话框，允许用户设置名称和参数
  Future<void> saveToLibrary(List<VibeReference> vibes) async {
    if (vibes.isEmpty) return;

    final l10n = context.l10n;

    // 检查是否有未编码的原始图片
    final unencodedVibes = vibes.where((v) => v.vibeEncoding.isEmpty).toList();

    if (unencodedVibes.isNotEmpty) {
      AppToast.warning(
        context,
        l10n.vibe_saveToLibrary_saving(unencodedVibes.length),
      );
      return;
    }

    // 使用第一个 vibe 的默认值
    final firstVibe = vibes.first;
    final overwriteCandidate = await ref
        .read(vibeLibraryStorageServiceProvider)
        .findOverwriteCandidate(vibes);
    final showInfoExtractedControl = shouldShowInfoExtractedForLibrarySave(
      vibes,
    );

    if (!context.mounted) return;

    final result = await showVibeLibrarySaveForm(
      context: context,
      vibeCount: vibes.length,
      initialName: vibes.length == 1 ? firstVibe.displayName : '',
      initialStrength: firstVibe.strength,
      initialInfoExtracted: firstVibe.infoExtracted,
      showInfoExtractedControl: showInfoExtractedControl,
      overwriteCandidate: overwriteCandidate,
    );

    if (result != null && context.mounted) {
      final storageService = ref.read(vibeLibraryStorageServiceProvider);
      final (:name, :strength, :infoExtracted, :overwriteOriginal) = result;

      try {
        var savedCount = 0;
        var reusedCount = 0;
        final generationParams = ref.read(generationParamsNotifierProvider);
        final paramsNotifier = ref.read(
          generationParamsNotifierProvider.notifier,
        );

        Future<void> save() async {
          for (final vibe in vibes) {
            final preparedVibe = await paramsNotifier
                .prepareVibeForLibraryParamSave(
                  vibe,
                  strength: strength,
                  infoExtracted: infoExtracted,
                  model: generationParams.model,
                );
            if (preparedVibe == null) {
              throw StateError(
                l10n.vibe_import_reencodeFailed(vibe.displayName),
              );
            }

            // 使用用户设置的参数创建新的 vibe
            final vibeWithParams = preparedVibe.normalizedForLibraryStorage();

            final existingEntry = await storageService.findEntryByName(name);

            if (!overwriteOriginal && existingEntry != null) {
              // 已存在相同名称：删除旧条目
              await storageService.deleteEntry(existingEntry.id);
              reusedCount++;
            }

            final shouldOverwrite =
                overwriteOriginal &&
                overwriteCandidate != null &&
                vibes.length == 1;
            final entry = shouldOverwrite
                ? overwriteCandidate.update(
                    vibeDisplayName: vibeWithParams.displayName,
                    vibeEncoding: vibeWithParams.vibeEncoding,
                    vibeThumbnail: vibeWithParams.thumbnail,
                    rawImageData: vibeWithParams.rawImageData,
                    strength: vibeWithParams.strength,
                    infoExtracted: vibeWithParams.infoExtracted,
                    sourceType: vibeWithParams.sourceType,
                    thumbnail:
                        overwriteCandidate.thumbnail ??
                        vibeWithParams.thumbnail,
                  )
                : VibeLibraryEntry.fromVibeReference(
                    name: vibes.length == 1
                        ? name
                        : '$name - ${vibe.displayName}',
                    vibeData: vibeWithParams,
                  );
            await storageService.saveEntry(entry);
            savedCount++;
          }
        }

        await paramsNotifier.runVibeLibrarySave(
          vibes,
          infoExtracted: infoExtracted,
          model: generationParams.model,
          save: save,
        );

        if (context.mounted) {
          final message = _buildSaveMessage(savedCount, reusedCount);
          AppToast.success(context, message);
          // 通知 Vibe 库刷新
          ref.read(vibeLibraryNotifierProvider.notifier).reload();
        }
      } catch (e, stackTrace) {
        AppLogger.e('Failed to save to library', e, stackTrace, _tag);
        if (context.mounted) {
          AppToast.error(context, context.l10n.vibe_saveToLibrary_saveFailed);
        }
      }
    }
  }

  /// 构建保存消息
  String _buildSaveMessage(int savedCount, int reusedCount) {
    final l10n = context.l10n;
    if (savedCount > 0 && reusedCount > 0) {
      return l10n.vibe_saveToLibrary_mixed(savedCount, reusedCount);
    } else if (savedCount > 0) {
      return l10n.vibe_saveToLibrary_saved(savedCount);
    } else {
      return l10n.vibe_saveToLibrary_reused(reusedCount);
    }
  }
}

typedef VibeLibrarySaveFormResult = ({
  String name,
  double strength,
  double infoExtracted,
  bool overwriteOriginal,
});

/// 显示保存到 Vibe 库的多字段自适应表单；取消时返回 null。
Future<VibeLibrarySaveFormResult?> showVibeLibrarySaveForm({
  required BuildContext context,
  required int vibeCount,
  required String initialName,
  required double initialStrength,
  required double initialInfoExtracted,
  required bool showInfoExtractedControl,
  VibeLibraryEntry? overwriteCandidate,
}) {
  return AdaptivePresenter.showForm<VibeLibrarySaveFormResult>(
    context: context,
    title: context.l10n.vibe_saveToLibrary_title,
    dialogWidth: 440,
    builder: (_, scrollController) => _VibeLibrarySaveForm(
      scrollController: scrollController,
      vibeCount: vibeCount,
      initialName: initialName,
      initialStrength: initialStrength,
      initialInfoExtracted: initialInfoExtracted,
      showInfoExtractedControl: showInfoExtractedControl,
      overwriteCandidate: overwriteCandidate,
    ),
  );
}

class _VibeLibrarySaveForm extends StatefulWidget {
  const _VibeLibrarySaveForm({
    required this.scrollController,
    required this.vibeCount,
    required this.initialName,
    required this.initialStrength,
    required this.initialInfoExtracted,
    required this.showInfoExtractedControl,
    required this.overwriteCandidate,
  });

  final ScrollController scrollController;
  final int vibeCount;
  final String initialName;
  final double initialStrength;
  final double initialInfoExtracted;
  final bool showInfoExtractedControl;
  final VibeLibraryEntry? overwriteCandidate;

  @override
  State<_VibeLibrarySaveForm> createState() => _VibeLibrarySaveFormState();
}

class _VibeLibrarySaveFormState extends State<_VibeLibrarySaveForm> {
  // 退场动画期间输入框还在，只能随表单一起释放
  late final _nameController = TextEditingController(text: widget.initialName);
  late double _strength = widget.initialStrength;
  late double _infoExtracted = widget.initialInfoExtracted;
  bool _overwriteOriginal = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop((
      name: name,
      strength: _strength,
      infoExtracted: _infoExtracted,
      overwriteOriginal: _overwriteOriginal,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          fit: FlexFit.loose,
          child: SingleChildScrollView(
            key: const ValueKey('vibe-library-save-form-scroll'),
            controller: widget.scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.vibe_saveToLibrary_savingCount(widget.vibeCount),
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const ValueKey('vibe-library-save-name'),
                  controller: _nameController,
                  decoration: InputDecoration(
                    labelText: context.l10n.vibe_saveToLibrary_nameLabel,
                    hintText: context.l10n.vibe_saveToLibrary_nameHint,
                  ),
                  autofocus: true,
                ),
                const SizedBox(height: 24),
                _buildVibeLibraryDialogSlider(
                  context,
                  label: context.l10n.vibe_saveToLibrary_strength,
                  value: _strength,
                  min: VibeReference.minSliderStrength,
                  max: VibeReference.maxSliderStrength,
                  unboundedInput: true,
                  onChanged: (value) => setState(() => _strength = value),
                ),
                if (widget.showInfoExtractedControl) ...[
                  const SizedBox(height: 16),
                  _buildVibeLibraryDialogSlider(
                    context,
                    label: context.l10n.vibe_saveToLibrary_infoExtracted,
                    value: _infoExtracted,
                    min: VibeReference.minInfoExtracted,
                    max: VibeReference.maxInfoExtracted,
                    onChanged: (value) =>
                        setState(() => _infoExtracted = value),
                  ),
                ],
                if (widget.overwriteCandidate case final candidate?) ...[
                  const SizedBox(height: 16),
                  CheckboxListTile(
                    key: const ValueKey('vibe-library-save-overwrite'),
                    value: _overwriteOriginal,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      context.l10n.vibe_import_overwriteOriginalParams,
                    ),
                    subtitle: Text(
                      context.l10n.vibe_import_overwriteOriginalParamsHint(
                        candidate.displayName,
                      ),
                    ),
                    onChanged: (value) =>
                        setState(() => _overwriteOriginal = value ?? false),
                  ),
                ],
              ],
            ),
          ),
        ),
        Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  key: const ValueKey('vibe-library-save-cancel'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.l10n.common_cancel),
                ),
                FilledButton(
                  key: const ValueKey('vibe-library-save-confirm'),
                  onPressed: _submit,
                  child: Text(context.l10n.common_save),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Widget _buildVibeLibraryDialogSlider(
  BuildContext context, {
  required String label,
  required double value,
  required double min,
  required double max,
  required ValueChanged<double> onChanged,
  bool unboundedInput = false,
}) {
  const decimals = 2;

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          EditableDoubleField(
            value: value,
            semanticLabel: label,
            min: unboundedInput ? null : min,
            max: unboundedInput ? null : max,
            decimals: decimals,
            width: 64,
            onChanged: onChanged,
            textStyle: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      NamedSlider(
        label: label,
        valueText: (v) => EditableDoubleField.format(v, decimals: decimals),
        value: value,
        min: min,
        max: max,
        divisions: 99,
        onChanged: onChanged,
      ),
    ],
  );
}

bool shouldShowInfoExtractedForLibrarySave(List<VibeReference> vibes) {
  if (vibes.isEmpty) {
    return false;
  }
  return vibes.every((vibe) => vibe.canReencodeFromRawSource);
}

VibeReference buildEncodedImportVibe(
  VibeReference vibe,
  String encoding, {
  String? model,
}) {
  return vibe.withEncodedVibe(encoding, model: model);
}
