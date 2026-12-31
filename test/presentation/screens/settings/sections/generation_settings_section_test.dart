import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/screens/settings/sections/generation_settings_section.dart';
import 'package:nai_launcher/presentation/widgets/common/themed_input.dart';

import '../../../../helpers/labeled_rows_expectations.dart';
import '../../../../helpers/text_layout_expectations.dart';

void main() {
  testWidgets('prompt weight wheel switch defaults on and persists changes', (
    tester,
  ) async {
    final storage = _MemoryLocalStorageService();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWith((ref) => storage)],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: GenerationSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pump();

    final tileFinder = find.widgetWithText(SwitchListTile, '滚轮调整提示词权重');
    expect(tileFinder, findsOneWidget);
    expect(tester.widget<SwitchListTile>(tileFinder).value, isTrue);
    expect(find.textContaining('不再触发页面滚动'), findsOneWidget);

    await tester.tap(find.text('滚轮调整提示词权重'));
    await tester.pump();

    expect(tester.widget<SwitchListTile>(tileFinder).value, isFalse);
    expect(storage.values[StorageKeys.enablePromptWeightScroll], isFalse);
  });

  testWidgets('prompt weight wheel switch rolls back and shows save failure', (
    tester,
  ) async {
    final storage = _MemoryLocalStorageService(
      writeError: StateError('settings write failed'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWith((ref) => storage)],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: GenerationSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('滚轮调整提示词权重'));
    await tester.pump();
    await tester.pump();

    final tileFinder = find.widgetWithText(SwitchListTile, '滚轮调整提示词权重');
    expect(tester.widget<SwitchListTile>(tileFinder).value, isTrue);
    expect(find.textContaining('保存失败'), findsOneWidget);
    expect(storage.values, isEmpty);
  });

  testWidgets('流式预览默认开启并可持久化关闭', (tester) async {
    final storage = _MemoryLocalStorageService();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWith((ref) => storage)],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: GenerationSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pump();

    final tileFinder = find.widgetWithText(SwitchListTile, '流式预览');
    expect(tileFinder, findsOneWidget);
    expect(tester.widget<SwitchListTile>(tileFinder).value, isTrue);
    expect(find.textContaining('直接等待最终图像'), findsOneWidget);

    await tester.tap(find.text('流式预览'));
    await tester.pump();

    expect(tester.widget<SwitchListTile>(tileFinder).value, isFalse);
    expect(storage.values[StorageKeys.generationStreamPreviewEnabled], isFalse);
  });

  testWidgets('按任务流展示输入、输出、连续生成、提醒四个小节', (tester) async {
    final storage = _MemoryLocalStorageService();
    await tester.binding.setSurfaceSize(const Size(1000, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWith((ref) => storage)],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: GenerationSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('输入'), findsOneWidget);
    expect(find.text('图像输出'), findsOneWidget);
    expect(find.text('连续生成'), findsOneWidget);
    expect(find.text('完成提醒'), findsOneWidget);
    expect(find.text('显示随机提示词工具'), findsOneWidget);
    expect(find.text('滚轮调整提示词权重'), findsOneWidget);
    expect(find.text('允许自动连续生成'), findsOneWidget);
    expect(find.text('失败重试次数'), findsOneWidget);
    expect(find.text('失败重试间隔'), findsOneWidget);
    expect(find.text('完成音效'), findsOneWidget);
  });

  testWidgets('重试滑块以设置名朗读，读数与说明一致并按一格步进', (tester) async {
    final storage = _MemoryLocalStorageService(
      initialValues: {StorageKeys.generationAutoContinueAllowed: true},
    );
    await tester.binding.setSurfaceSize(const Size(1000, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWith((ref) => storage)],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: GenerationSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widgetList<Slider>(find.byType(Slider)).map((s) => s.divisions),
      [29, 19],
    );
    final interval = _sliderNode('失败重试间隔');
    expect(interval.value, '随机 1.0–1.2 秒');
    expect(find.text(interval.value), findsOneWidget);

    final count = _sliderNode('失败重试次数');
    expect(find.text(count.value), findsOneWidget);
    final before = int.parse(RegExp(r'\d+').firstMatch(count.value)![0]!);
    expect(count.increasedValue, '最多 ${before + 1} 次');
    tester.semantics.increase(
      find.semantics.byPredicate(
        (node) => node.flagsCollection.isSlider && node.label == '失败重试次数',
      ),
    );
    await tester.pumpAndSettle();
    expect(count.value, '最多 ${before + 1} 次');
    expect(storage.values[StorageKeys.queueRetryCount], before + 1);
  });

  testWidgets('重试行的数值框与增减按钮以设置名朗读', (tester) async {
    final storage = _MemoryLocalStorageService(
      initialValues: {StorageKeys.generationAutoContinueAllowed: true},
    );
    await tester.binding.setSurfaceSize(const Size(1000, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWith((ref) => storage)],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: GenerationSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    SemanticsNode fieldNode(String label) {
      final field = find.semantics.byPredicate(
        (node) => node.flagsCollection.isTextField && node.label == label,
      );
      expect(field, findsOne, reason: label);
      return field.evaluate().single;
    }

    for (final label in const ['失败重试次数', '失败重试间隔']) {
      expect(fieldNode(label).value, isNotEmpty, reason: label);
      for (final action in ['减少$label', '增加$label']) {
        expect(
          find.semantics.byPredicate(
            (node) => node.flagsCollection.isButton && node.tooltip == action,
          ),
          findsOne,
          reason: action,
        );
      }
    }

    final before = int.parse(fieldNode('失败重试次数').value);
    await tester.tap(find.byTooltip('增加失败重试次数'));
    await tester.pumpAndSettle();
    expect(storage.values[StorageKeys.queueRetryCount], before + 1);
  });

  testWidgets('改重试次数和间隔不会重建存储服务及依赖它的服务', (tester) async {
    final values = <String, Object?>{
      StorageKeys.generationAutoContinueAllowed: true,
    };
    var dependentBuilds = 0;
    final storageDependent = Provider<Object>((ref) {
      ref.watch(localStorageServiceProvider);
      dependentBuilds++;
      return Object();
    });
    await tester.binding.setSurfaceSize(const Size(1000, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 同一实例会被当成没有变化，每次重建都给新的才能看出连带重建
          localStorageServiceProvider.overrideWith(
            (ref) => _MemoryLocalStorageService.sharing(values),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, child) {
                ref.watch(storageDependent);
                return child!;
              },
              child: const SingleChildScrollView(
                child: GenerationSettingsSection(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(dependentBuilds, 1);

    await tester.tap(find.byTooltip('增加失败重试次数'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('增加失败重试间隔'));
    await tester.pumpAndSettle();

    expect(values[StorageKeys.queueRetryCount], 11);
    expect(values[StorageKeys.queueRetryInterval], 1.5);
    expect(_sliderNode('失败重试次数').value, '最多 11 次');
    expect(_sliderNode('失败重试间隔').value, '随机 1.5–1.8 秒');
    expect(find.widgetWithText(ThemedInput, '11'), findsOneWidget);
    expect(find.widgetWithText(ThemedInput, '1.5'), findsOneWidget);
    expect(dependentBuilds, 1);
  });

  testWidgets('重试次数已到上限时输入更大的数，输入框收回到上限', (tester) async {
    final storage = _MemoryLocalStorageService(
      initialValues: {
        StorageKeys.generationAutoContinueAllowed: true,
        StorageKeys.queueRetryCount: 30,
      },
    );
    await _pumpRetrySettings(tester, storage);

    await tester.enterText(find.widgetWithText(ThemedInput, '30'), '99');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ThemedInput, '99'), findsNothing);
    expect(find.widgetWithText(ThemedInput, '30'), findsOneWidget);
    expect(storage.values[StorageKeys.queueRetryCount], 30);
  });

  testWidgets('重试设置写入失败时提示并退回已保存的值', (tester) async {
    final storage = _MemoryLocalStorageService(
      initialValues: {StorageKeys.generationAutoContinueAllowed: true},
      writeError: StateError('settings write failed'),
    );
    await _pumpRetrySettings(tester, storage);

    await tester.tap(find.byTooltip('增加失败重试次数'));
    await tester.pumpAndSettle();

    expect(find.textContaining('保存失败'), findsOneWidget);
    expect(find.widgetWithText(ThemedInput, '10'), findsOneWidget);
    expect(_sliderNode('失败重试次数').value, '最多 10 次');
  });

  testWidgets('透明图像 Alpha 模式默认直通并可切换为预乘', (tester) async {
    final storage = _MemoryLocalStorageService();
    await tester.binding.setSurfaceSize(const Size(1000, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWith((ref) => storage)],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: GenerationSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final selector = find.byKey(const Key('settings-alpha-mode-selector'));
    expect(selector, findsOneWidget);
    expect(
      find.ancestor(of: selector, matching: find.byType(ListTile)),
      findsOneWidget,
    );
    expect(tester.widget<SegmentedButton<bool>>(selector).selected, {true});

    await tester.tap(find.text('预乘（Premultiplied）'));
    await tester.pumpAndSettle();

    expect(tester.widget<SegmentedButton<bool>>(selector).selected, {false});
    expect(storage.values[StorageKeys.imageStraightAlpha], isFalse);
    expect(find.textContaining('RGB 已乘 Alpha'), findsOneWidget);
  });

  testWidgets('透明图像 Alpha 选择器在窄布局中不会溢出', (tester) async {
    final storage = _MemoryLocalStorageService();
    await tester.binding.setSurfaceSize(const Size(360, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWith((ref) => storage)],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Padding(
              padding: EdgeInsets.all(24),
              child: SingleChildScrollView(child: GenerationSettingsSection()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('settings-alpha-mode-selector')),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.byKey(const Key('settings-alpha-mode-selector')),
        matching: find.byType(ListTile),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  for (final locale in const ['zh', 'en']) {
    for (final width in labeledRowWidths) {
      for (final scale in labeledRowTextScales) {
        final scenario = '$locale ${width.toInt()} ${scale}x';
        testWidgets('$scenario 下表单无溢出，重试行标签完整且控件可达', (tester) async {
          // 取区间上限，读数与输入框内容都是最宽的
          final storage = _MemoryLocalStorageService(
            initialValues: {
              StorageKeys.generationAutoContinueAllowed: true,
              StorageKeys.queueRetryCount: 30,
              StorageKeys.queueRetryInterval: 10.0,
            },
          );
          await tester.binding.setSurfaceSize(Size(width, 1200));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                localStorageServiceProvider.overrideWith((ref) => storage),
              ],
              child: MaterialApp(
                locale: Locale(locale),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: const Scaffold(
                  body: SingleChildScrollView(
                    padding: EdgeInsets.all(12),
                    child: GenerationSettingsSection(),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull, reason: scenario);

          final l10n = lookupAppLocalizations(Locale(locale));
          final labels = [
            l10n.settings_queueRetryCount,
            l10n.settings_queueRetryInterval,
          ];
          await expectLabeledSliderRows(
            tester,
            labels: labels,
            labelsSingleLine: locale != 'en',
            reason: scenario,
          );
          for (final label in labels) {
            final description = labeledRowText(_sliderNode(label).value);
            expect(description, findsOneWidget, reason: '$label $scenario');
            expectFullyVisible(tester, description, reason: scenario);
            for (final tooltip in [
              l10n.settings_decreaseValue(label),
              l10n.settings_increaseValue(label),
            ]) {
              final button = find.byTooltip(tooltip);
              await tester.ensureVisible(button);
              await tester.pump();
              expect(button.hitTestable(), findsOneWidget, reason: tooltip);
            }
          }
          for (final unit in [l10n.unit_times, l10n.unit_seconds]) {
            expectFullyVisible(
              tester,
              labeledRowText(unit),
              reason: '$unit $scenario',
            );
          }
          expect(tester.takeException(), isNull, reason: scenario);
        });
      }
    }
  }

  testWidgets('音效开关关闭时隐藏自定义音效入口', (tester) async {
    final storage = _MemoryLocalStorageService();
    await tester.binding.setSurfaceSize(const Size(1000, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWith((ref) => storage)],
        child: const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: GenerationSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('自定义音效'), findsOneWidget);

    await tester.tap(find.text('完成音效'));
    await tester.pumpAndSettle();

    expect(find.text('自定义音效'), findsNothing);
  });
}

Future<void> _pumpRetrySettings(
  WidgetTester tester,
  LocalStorageService storage,
) async {
  await tester.binding.setSurfaceSize(const Size(1000, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [localStorageServiceProvider.overrideWithValue(storage)],
      child: const MaterialApp(
        locale: Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(child: GenerationSettingsSection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

SemanticsNode _sliderNode(String label) {
  final slider = find.semantics.byPredicate(
    (node) => node.flagsCollection.isSlider && node.label == label,
  );
  expect(slider, findsOne, reason: label);
  return slider.evaluate().single;
}

class _MemoryLocalStorageService extends LocalStorageService {
  _MemoryLocalStorageService({
    Map<String, Object?> initialValues = const {},
    this.writeError,
  }) : values = Map<String, Object?>.from(initialValues);

  _MemoryLocalStorageService.sharing(this.values) : writeError = null;

  final Map<String, Object?> values;
  final Object? writeError;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    return values.containsKey(key) ? values[key] as T? : defaultValue;
  }

  @override
  Future<void> setSetting<T>(String key, T value) async {
    if (writeError case final error?) {
      throw error;
    }
    values[key] = value;
  }
}
