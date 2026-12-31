import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/change_review.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_review_selection_provider.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_ui_provider.dart';
import 'package:nai_launcher/presentation/screens/cloud_sync/cloud_sync_dashboard.dart';
import 'package:nai_launcher/presentation/screens/settings/settings_screen.dart';
import 'package:nai_launcher/presentation/screens/settings/settings_section.dart';
import 'package:nai_launcher/presentation/widgets/app_branch_visibility.dart';

import 'cloud_sync_review_samples.dart';

void main() {
  for (final size in const [
    Size(320, 640),
    Size(600, 900),
    Size(840, 900),
    Size(1180, 900),
    Size(1600, 900),
    Size(740, 360),
  ]) {
    for (final scale in const [1.0, 3.0]) {
      testWidgets('${size.width}×${size.height}、$scale 倍文字下全部操作可达', (
        tester,
      ) async {
        final page = await _Page.open(tester, size: size, textScale: scale);
        await page.pull(reviewSamples);
        expect(tester.takeException(), isNull);

        await page.reveal(_row('watermark'));
        await tester.tap(_expandButtonOf('watermark'));
        await tester.pumpAndSettle();
        expect(find.text('内容不同，无法直接显示'), findsOneWidget);
        await page.reveal(_row('autocomplete'));
        await tester.tap(_checkboxOf('autocomplete'));
        await tester.pumpAndSettle();
        expect(page.selection, contains('autocomplete'));

        await page.reveal(_key('kinds'));
        final deletions = find.descendant(
          of: _key('kinds'),
          matching: find.textContaining('删除'),
        );
        await tester.ensureVisible(deletions);
        await tester.pumpAndSettle();
        await tester.tap(deletions);
        await tester.pumpAndSettle();
        await page.reveal(_row('mine'));
        expect(_row('light'), findsNothing);

        await page.reveal(_key('confirm'));
        for (final action in ['cancel', 'confirm']) {
          expect(_key(action).hitTestable(), findsOneWidget, reason: action);
        }
        expect(tester.takeException(), isNull);
        await tester.tap(_key('confirm'));
        await page.settle();
        expect(page.port.confirmed.single, contains('autocomplete'));
      });
    }
  }

  for (final (size, scale, locale) in const [
    (Size(320, 640), 1.0, Locale('zh')),
    (Size(320, 640), 3.0, Locale('en')),
    (Size(740, 360), 3.0, Locale('ja')),
    (Size(1180, 900), 1.0, Locale('zh', 'TW')),
  ]) {
    testWidgets('同步记录丢失时说明原因：${size.width}、$scale 倍、$locale', (tester) async {
      final page = await _Page.open(
        tester,
        size: size,
        textScale: scale,
        locale: locale,
      );
      page.port.isBaseLost = true;
      await page.pull(reviewSamples);

      final l10n = AppLocalizations.of(page.context)!;
      await page.reveal(find.text(l10n.cloudSync_reviewBaseLostHint));
      expect(find.text(l10n.cloudSync_reviewPullHint), findsNothing);
      await page.reveal(_row('mine'));
      await page.reveal(_key('confirm'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('四种语言下没有溢出', (tester) async {
    for (final locale in AppLocalizations.supportedLocales) {
      for (final width in const [340.0, 1180.0]) {
        final page = await _Page.open(
          tester,
          size: Size(width, 900),
          locale: locale,
        );
        await page.pull(reviewSamples);
        for (final id in ['quality', 'sky', 'autocomplete']) {
          await page.reveal(_row(id));
          await tester.tap(_expandButtonOf(id));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull, reason: '$locale $width');
      }
    }
  });

  testWidgets('按类别分组，写明动作和来源，并按规则预先勾选', (tester) async {
    final page = await _Page.open(tester, size: const Size(1180, 2000));
    await page.pull(reviewSamples);

    expect(find.text('固定词'), findsOneWidget);
    expect(find.text('2 / 4'), findsOneWidget);
    expect(find.text('词库'), findsOneWidget);
    expect(find.text('3 / 6'), findsOneWidget);
    expect(find.text('已勾选 6 / 12'), findsOneWidget);
    final summaries = <String, String>{};
    for (final item in reviewSamples) {
      await page.reveal(_row(item.id));
      summaries[item.id] = page.summaryOf(item.id);
    }
    expect(summaries, {
      'light': '覆盖 · 云端有更新 · 内容、权重',
      'quality': '覆盖 · 两边都改过 · 内容、启用、位置',
      'gone': '删除 · 云端已删除',
      'link': '新增',
      'folder': '新增',
      'dress': '新增',
      'sky': '覆盖 · 只有本机改过 · 预览图、分类',
      'mine': '删除 · 只有本机有',
      'back': '新增 · 本机已删除',
      'order': '覆盖 · 云端有更新',
      'autocomplete': '覆盖 · 没有同步记录可比 · 结果数量、显示命中的别名',
      'watermark': '覆盖 · 云端有更新',
    });
    for (final title in ['分类：服装', '联动：画质 ↔ 低质量', '排列顺序']) {
      await page.reveal(find.text(title));
    }
    expect(find.text('更新 6 项'), findsOneWidget);
  });

  testWidgets('展开后逐项对比两边内容', (tester) async {
    final page = await _Page.open(tester, size: const Size(1180, 2000));
    await page.pull(reviewSamples);
    final shown = <String, List<String>>{};
    for (final id in ['light', 'dress', 'gone', 'sky', 'autocomplete']) {
      await page.reveal(_expandButtonOf(id));
      await tester.tap(_expandButtonOf(id));
      await tester.pumpAndSettle();
      shown[id] = page.textsIn(id);
    }

    expect(shown['light'], containsAllInOrder(['本机', '云端', '内容']));
    expect(shown['light'], containsAllInOrder(['权重', '1.0', '1.2']));
    expect(shown['dress'], isNot(contains('本机')));
    expect(
      shown['dress'],
      containsAllInOrder([
        '内容',
        'white dress, sleeveless, frilled hem',
        '预览图',
        '有',
      ]),
    );
    expect(shown['gone'], contains('dutch angle, from below'));
    expect(
      shown['sky'],
      containsAllInOrder(['预览图', '内容不同，无法直接显示', '分类', '无', '自然']),
    );
    expect(
      shown['autocomplete'],
      containsAllInOrder(['结果数量', '20', '50', '显示命中的别名', '开', '关']),
    );
  });

  testWidgets('全选只作用于筛选和搜索后显示的项目', (tester) async {
    final page = await _Page.open(tester, size: const Size(1180, 1600));
    await page.pull(reviewSamples);
    final before = page.selection;

    await tester.tap(
      find.descendant(of: _key('kinds'), matching: find.text('删除 2')),
    );
    await tester.pumpAndSettle();
    expect(find.text('已勾选 0 / 2'), findsOneWidget);
    await tester.tap(_key('select-all'));
    await tester.pumpAndSettle();
    expect(page.selection, {...before, 'gone', 'mine'});
    expect(page.confirmColor, Theme.of(page.context).colorScheme.error);

    await tester.tap(_key('select-all'));
    await tester.pumpAndSettle();
    expect(page.selection, before);
    expect(page.confirmColor, isNull);

    await tester.tap(
      find.descendant(of: _key('kinds'), matching: find.text('全部 12')),
    );
    await tester.enterText(_key('search'), 'RIM light');
    await tester.pumpAndSettle();
    expect(_row('light'), findsOneWidget);
    expect(_row('quality'), findsNothing);
    await tester.tap(_key('select-all'));
    await tester.pumpAndSettle();
    expect(page.selection, before.difference({'light'}));

    await tester.enterText(_key('search'), '没有这个词');
    await tester.pumpAndSettle();
    expect(find.text('没有符合条件的项目'), findsOneWidget);
    await tester.tap(find.byTooltip('清除'));
    await tester.pumpAndSettle();
    expect(_row('quality'), findsOneWidget);

    await tester.tap(_key('defaults'));
    await tester.pumpAndSettle();
    expect(page.selection, before);
  });

  testWidgets('整组勾选、收起，以及跟着分类一起走的词条', (tester) async {
    final page = await _Page.open(tester, size: const Size(1180, 1600));
    await page.pull(reviewSamples);
    final group = _key('group-tagLibrary');
    Finder inGroup(Type type) =>
        find.descendant(of: group, matching: find.byType(type));

    expect(tester.widget<Checkbox>(inGroup(Checkbox)).value, isNull);
    await tester.tap(inGroup(Checkbox));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(inGroup(Checkbox)).value, isTrue);
    expect(page.selection, containsAll(['sky', 'mine', 'back', 'dress']));
    await tester.tap(inGroup(Checkbox));
    await tester.pumpAndSettle();
    expect(page.selection, {'light', 'link', 'watermark'});

    await page.reveal(_checkboxOf('dress'));
    await tester.tap(_checkboxOf('dress'));
    await tester.pumpAndSettle();
    expect(page.selection, containsAll(['dress', 'folder']));
    await page.reveal(_checkboxOf('folder'));
    await tester.tap(_checkboxOf('folder'));
    await tester.pumpAndSettle();
    expect(page.selection, isNot(contains('dress')));

    await page.reveal(inGroup(IconButton));
    await tester.tap(inGroup(IconButton));
    await tester.pumpAndSettle();
    expect(_row('dress'), findsNothing);
    expect(_row('autocomplete'), findsOneWidget);
  });

  testWidgets('关闭后可以接着选，取消则作废，都不动本机', (tester) async {
    final page = await _Page.open(tester);
    await page.pull(reviewSamples);
    await tester.tap(_checkboxOf('light'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    expect(_key('list'), findsNothing);
    expect(find.text('拉取前确认'), findsOneWidget);
    expect(find.text('覆盖 6 · 删除 2 · 新增 4'), findsOneWidget);
    expect(page.port.confirmed, isEmpty);
    expect(page.port.discards, 0);

    await page.tapOnPage(_key('open'));
    expect(page.selection, isNot(contains('light')));
    await tester.tap(_key('cancel'));
    await tester.pumpAndSettle();
    expect(page.port.discards, 1);
    expect(page.port.confirmed, isEmpty);
    expect(find.text('拉取前确认'), findsNothing);
  });

  testWidgets('不打开确认表也能直接取消', (tester) async {
    final page = await _Page.open(tester);
    await page.pull(reviewSamples);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();

    await page.tapOnPage(_key('discard'));
    expect(page.port.discards, 1);
    expect(find.text('拉取前确认'), findsNothing);
  });

  testWidgets('确认后只提交勾选的项目，并说明结果', (tester) async {
    final page = await _Page.open(tester);
    await page.pull(reviewSamples);
    await tester.tap(_checkboxOf('light'));
    await tester.pumpAndSettle();
    page.port.report = const CloudSyncPullReport(applied: 4, kept: 1);
    await page.confirm();

    expect(page.port.confirmed.single, {
      'link',
      'folder',
      'dress',
      'order',
      'watermark',
    });
    expect(find.text('已从云端更新 4 项'), findsOneWidget);
    expect(find.text('有 1 项在选择期间又被改过，已保留本机版本'), findsOneWidget);
    await page.settle();
  });

  testWidgets('一项都不勾也能拉取，表示全部保留本机版本', (tester) async {
    final page = await _Page.open(tester);
    await page.pull(reviewSamples);
    await tester.tap(_key('select-all'));
    await tester.pumpAndSettle();
    await tester.tap(_key('select-all'));
    await tester.pumpAndSettle();
    expect(page.selection, isEmpty);
    expect(find.text('全部保留本机版本'), findsOneWidget);
    page.port.report = const CloudSyncPullReport(applied: 0);
    await page.confirm();

    expect(page.port.confirmed.single, isEmpty);
    expect(find.text('已保留本机内容，没有改动'), findsOneWidget);
    await page.settle();
  });

  testWidgets('没有需要确认的内容时直接完成', (tester) async {
    final page = await _Page.open(tester);
    page.port.report = const CloudSyncPullReport(applied: 0);
    await page.tapOnPage(find.text('从云端拉取'));
    expect(_key('list'), findsNothing);
    expect(find.text('本机内容已经和云端一致'), findsOneWidget);
    await page.settle();

    page.port.report = const CloudSyncPullReport(applied: 3);
    await page.tapOnPage(find.text('从云端拉取'));
    expect(find.text('已从云端更新 3 项'), findsOneWidget);
    await page.settle();
  });

  testWidgets('恢复以前的备份用同一张表，至少要选一项', (tester) async {
    final page = await _Page.open(tester);
    page.port.review = reviewSamples;
    await page.tapOnPage(find.text('查看并恢复'));

    expect(find.text('选择要恢复的内容'), findsOneWidget);
    expect(page.summaryOf('gone'), '删除 · 这份备份里没有');
    expect(page.summaryOf('quality'), '覆盖 · 本机有未推送的修改 · 内容、启用、位置');
    expect(page.selection, contains('back'));
    await tester.tap(_key('select-all'));
    await tester.pumpAndSettle();
    await tester.tap(_key('select-all'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(_key('confirm')).onPressed, isNull);
    await tester.tap(_checkboxOf('light'));
    await tester.pumpAndSettle();
    page.port.report = const CloudSyncPullReport(applied: 1);
    await page.confirm();
    expect(page.port.confirmed.single, {'light'});
    expect(find.text('已恢复 1 项'), findsOneWidget);
    await page.settle();
  });

  testWidgets('比对完时已经切到别的页面，就不弹出确认表', (tester) async {
    final page = await _Page.open(tester, visible: false);
    await page.pull(reviewSamples);

    expect(_key('list'), findsNothing);
    expect(find.text('拉取前确认'), findsOneWidget);
  });

  testWidgets('待确认的内容失效后，确认表自己关掉', (tester) async {
    final page = await _Page.open(tester);
    await page.pull(reviewSamples);
    expect(_key('list'), findsOneWidget);

    page.state.show(page.state.value.copyWith(clearPendingPreview: true));
    await tester.pumpAndSettle();
    expect(_key('list'), findsNothing);
    expect(find.text('从云端拉取'), findsOneWidget);
    expect(page.port.confirmed, isEmpty);
    expect(page.port.discards, 0);
  });

  group('转屏或改变窗口宽度会重建设置页', () {
    const portrait = Size(412, 915);
    const landscape = Size(915, 412);

    testWidgets('清单开着时重建，确认仍然写入并说明结果', (tester) async {
      final page = await _Page.open(tester, size: portrait);
      page.port.report = const CloudSyncPullReport(applied: 5);
      await page.pull(reviewSamples);
      await page.reveal(_checkboxOf('light'));
      await tester.tap(_checkboxOf('light'));
      await page.resize(landscape);
      await page.confirm();

      expect(page.port.confirmed.single, isNot(contains('light')));
      expect(page.port.confirmed.single, contains('link'));
      expect(find.text('已从云端更新 5 项'), findsOneWidget);
      await page.settle();
    });

    testWidgets('清单开着时重建，取消仍然作废', (tester) async {
      final page = await _Page.open(tester, size: landscape);
      await page.pull(reviewSamples);
      await page.resize(portrait);
      await page.resize(landscape);
      await page.reveal(_key('cancel'));
      await tester.tap(_key('cancel'));
      await tester.pumpAndSettle();

      expect(page.port.discards, 1);
      expect(find.text('拉取前确认'), findsNothing);
    });

    testWidgets('比对期间重建，清单照常弹出', (tester) async {
      final page = await _Page.open(tester, size: portrait);
      final compared = page.port.gate = Completer<void>();
      await page.pull(reviewSamples);
      expect(_key('list'), findsNothing);
      await page.resize(landscape);
      compared.complete();
      await tester.pumpAndSettle();

      expect(_key('list'), findsOneWidget);
    });

    testWidgets('写入期间重建，成功和失败都有提示', (tester) async {
      final page = await _Page.open(tester, size: portrait);
      page.port.report = const CloudSyncPullReport(applied: 6);
      for (final error in [null, StateError('Writing failed.')]) {
        await page.resize(portrait);
        page.port.error = null;
        await page.pull(reviewSamples);
        page.port.error = error;
        final written = page.port.gate = Completer<void>();
        await page.confirm();
        await page.resize(landscape);
        written.complete();
        await tester.pump(_FakePort.historyDelay);
        await tester.pumpAndSettle();

        expect(
          error == null ? find.text('已从云端更新 6 项') : find.byType(SnackBar),
          findsOneWidget,
        );
        await page.settle();
      }
    });
  });

  testWidgets('手机横过来后不用滑动就能看到条目，搜索内容和焦点还在', (tester) async {
    final page = await _Page.open(tester, size: const Size(412, 915));
    const insets = FakeViewPadding(top: 24, bottom: 24);
    tester.view
      ..padding = insets
      ..viewPadding = insets;
    await page.pull(reviewSamples);
    await tester.tap(_key('search'));
    await tester.enterText(_key('search'), 'light');
    await page.resize(const Size(915, 412));

    expect(tester.widget<TextField>(_key('search')).controller!.text, 'light');
    final focused = tester
        .state<EditableTextState>(
          find.descendant(
            of: _key('search'),
            matching: find.byType(EditableText),
          ),
        )
        .widget
        .focusNode;
    expect(focused.hasFocus, isTrue);
    await tester.enterText(_key('search'), '');
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('固定词')).bottom,
      lessThanOrEqualTo(tester.getRect(_key('list')).bottom),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('从页面上的卡片继续时，卡片消失后仍说明结果', (tester) async {
    final page = await _Page.open(tester);
    page.port.report = const CloudSyncPullReport(applied: 6);
    await page.pull(reviewSamples);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    await page.tapOnPage(_key('open'));
    await page.confirm();

    expect(_key('open'), findsNothing);
    expect(find.text('已从云端更新 6 项'), findsOneWidget);
    await page.settle();
  });

  testWidgets('写入期间收起卡片，失败后可以重新选择', (tester) async {
    final page = await _Page.open(tester);
    await page.pull(reviewSamples);
    page.port.error = StateError('Writing failed.');
    final written = page.port.gate = Completer<void>();
    await page.confirm();
    expect(find.text('拉取前确认'), findsNothing);
    expect(find.text('请先确认下方变化。'), findsNothing);

    written.complete();
    await tester.pumpAndSettle();
    expect(find.text('拉取前确认'), findsOneWidget);
    expect(find.text('请先确认下方变化。'), findsOneWidget);
    await page.settle();
  });

  testWidgets('内容少时弹窗按内容高度，内容多时按需生成', (tester) async {
    final page = await _Page.open(tester, size: const Size(1180, 1000));
    await page.pull(reviewSamples.take(2).toList());
    final panel = find.byKey(const ValueKey('adaptive-centered-form'));
    expect(tester.getSize(panel).height, lessThan(460));
    expect(_key('search'), findsNothing);
    expect(_key('kinds'), findsNothing);
    await tester.tap(_key('cancel'));
    await tester.pumpAndSettle();

    await page.pull([
      for (var index = 0; index < 5000; index++)
        reviewItem('item-$index', category: CloudSyncItemCategory.tagLibrary),
    ]);
    expect(tester.getSize(panel).height, 800);
    expect(find.byType(Checkbox).evaluate().length, lessThan(30));
    await tester.enterText(_key('search'), 'item-4999');
    await tester.pumpAndSettle();
    expect(_row('item-4999'), findsOneWidget);
    expect(tester.getSize(panel).height, 800);
  });
}

Finder _key(String name) => find.byKey(ValueKey('cloud-sync-review-$name'));

Finder _row(String id) => _key('item-$id');

Finder _checkboxOf(String id) =>
    find.descendant(of: _row(id), matching: find.byType(Checkbox));

Finder _expandButtonOf(String id) =>
    find.descendant(of: _row(id), matching: find.byType(IconButton));

/// The sync page over a port that behaves like a connected service.
class _Page {
  _Page._(this.tester, this.state) : port = _FakePort(state);

  final WidgetTester tester;
  final _State state;
  final _FakePort port;

  static Future<_Page> open(
    WidgetTester tester, {
    Size size = const Size(1180, 1600),
    double textScale = 1,
    Locale locale = const Locale('zh'),
    bool visible = true,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    final page = _Page._(tester, _State());
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          _stateProvider.overrideWith(() => page.state),
          cloudSyncUiStateProvider.overrideWith(
            (ref) => ref.watch(_stateProvider),
          ),
          cloudSyncUiPortProvider.overrideWithValue(page.port),
        ],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: AppBranchVisibility(isVisible: visible, child: child!),
          ),
          home: const SettingsScreen(initialSection: SettingsSection.cloudSync),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return page;
  }

  BuildContext get context => tester.element(_key('list'));

  Set<String> get selection => ProviderScope.containerOf(
    tester.element(find.byType(CloudSyncDashboard)),
  ).read(cloudSyncReviewSelectionProvider);

  Color? get confirmColor => tester
      .widget<FilledButton>(_key('confirm'))
      .style
      ?.backgroundColor
      ?.resolve({});

  Future<void> pull(List<CloudSyncItemChange> review) async {
    port.review = review;
    await tapOnPage(find.byIcon(Icons.cloud_download_outlined));
  }

  Future<void> tapOnPage(Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      160,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey('settings-section-scroll-view')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Scrolls through the dialog from its top until [finder] can be tapped.
  Future<void> reveal(Finder finder) async {
    if (finder.hitTestable().evaluate().isNotEmpty) return;
    final list = find
        .descendant(
          of: _key('list'),
          matching: find.byWidgetPredicate(
            (widget) => widget is Scrollable && widget.axis == Axis.vertical,
          ),
        )
        .first;
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      finder,
      120,
      maxScrolls: 200,
      scrollable: list,
    );
    await tester.pumpAndSettle();
  }

  Future<void> resize(Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  Future<void> confirm() async {
    await reveal(_key('confirm'));
    await tester.tap(_key('confirm'));
    await tester.pumpAndSettle();
    await tester.pump(_FakePort.historyDelay);
    await tester.pumpAndSettle();
  }

  /// Lets the toasts disappear, which would otherwise outlive the test.
  Future<void> settle() async {
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  }

  List<String> textsIn(String id) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(of: _row(id), matching: find.byType(Text)),
    ))
      text.data ?? text.textSpan!.toPlainText(),
  ];

  String summaryOf(String id) => textsIn(id)[1];
}

final _stateProvider = NotifierProvider<_State, CloudSyncUiState>(_State.new);

class _State extends Notifier<CloudSyncUiState> {
  @override
  CloudSyncUiState build() => CloudSyncUiState(
    connectionStatus: CloudSyncConnectionStatus.connected,
    backend: CloudSyncBackendKind.webDav,
    remoteExists: true,
    snapshots: [
      CloudSyncSnapshotView(
        id: 'old',
        createdAt: DateTime.utc(2026),
        objectCount: 1,
      ),
    ],
  );

  CloudSyncUiState get value => state;

  void show(CloudSyncUiState next) => state = next;
}

class _FakePort extends CloudSyncUiPortAdapter {
  _FakePort(this._state);

  final _State _state;
  List<CloudSyncItemChange>? review;
  var isBaseLost = false;

  /// Holds the next comparison or update back until it completes.
  Completer<void>? gate;
  Object? error;
  CloudSyncPullReport report = const CloudSyncPullReport(applied: 0);
  final confirmed = <Set<String>>[];
  var discards = 0;

  /// The real one loads the history last, while the page is shown again.
  static const historyDelay = Duration(milliseconds: 500);

  Future<void> _work() async {
    _state.show(
      _state.value.copyWith(activityStatus: CloudSyncActivityStatus.syncing),
    );
    try {
      await gate?.future;
      gate = null;
      if (error case final error?) throw error;
    } finally {
      _state.show(
        _state.value.copyWith(activityStatus: CloudSyncActivityStatus.idle),
      );
    }
  }

  Future<CloudSyncPullReport?> _compare({String? snapshotId}) async {
    await _work();
    if (review == null) return report;
    _state.show(
      _state.value.copyWith(
        pendingPreview: CloudSyncPreviewView.items(
          review!,
          snapshotId: snapshotId,
          isBaseLost: isBaseLost,
        ),
      ),
    );
    return null;
  }

  @override
  Future<CloudSyncPullReport?> pullNow() => _compare();

  @override
  Future<CloudSyncPullReport?> previewRestoreSnapshot(String snapshotId) =>
      _compare(snapshotId: snapshotId);

  @override
  Future<CloudSyncPullReport> confirmPreview(Set<String> accepted) async {
    confirmed.add(accepted);
    await _work();
    _state.show(_state.value.copyWith(clearPendingPreview: true));
    await Future<void>.delayed(historyDelay);
    return report;
  }

  @override
  Future<void> discardPreview() async {
    discards++;
    _state.show(_state.value.copyWith(clearPendingPreview: true));
  }
}
