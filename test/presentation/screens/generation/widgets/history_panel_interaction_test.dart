import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/core/utils/image_share_sanitizer.dart';
import 'package:nai_launcher/presentation/providers/copy_drag_watermark_provider.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/adaptive/interaction_policy.dart';
import 'package:nai_launcher/presentation/providers/generation/image_card_selection_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/preview_selection_provider.dart';
import 'package:nai_launcher/presentation/providers/history_click_behavior_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/history_panel.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/history_panel/history_panel_list.dart';
import 'package:nai_launcher/presentation/widgets/common/image_detail/components/detail_image_page.dart';
import 'package:nai_launcher/presentation/widgets/common/image_detail/components/detail_top_bar.dart';
import 'package:nai_launcher/presentation/widgets/common/image_card_hover_motion.dart';
import 'package:nai_launcher/presentation/widgets/common/image_detail/image_detail_viewer.dart';
import 'package:nai_launcher/presentation/widgets/common/pro_context_menu.dart';
import 'package:nai_launcher/presentation/widgets/common/selectable_image_card.dart';
import 'package:nai_launcher/presentation/widgets/common/workspace_panel_header.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('watermark preheat excludes offscreen history', (tester) async {
    final service = _RecordingSharePreparation();
    final container = _createContainer(
      List.generate(20, (i) => _image('preheat-$i')),
      transform: ShareImageTransform(
        cacheKey: 'synthetic',
        apply: (image, {required stripMetadata}) async => image,
      ),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      _historyApp(container, preparationService: service),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(service.enqueued, isNotEmpty);
    expect(service.enqueued.length, lessThan(20));
    expect(service.enqueued, isNot(contains('preheat-19')));
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });

  testWidgets('历史记录使用统一面板顶栏且收起按钮贴齐左侧', (tester) async {
    final container = _createContainer([_image('header-alignment')]);
    addTearDown(container.dispose);

    await tester.pumpWidget(_historyApp(container));
    await tester.pump();

    final panelRect = tester.getRect(find.byType(HistoryPanel));
    final collapseRect = tester.getRect(
      find.byKey(const ValueKey('generation-history-collapse')),
    );
    expect(find.byType(WorkspacePanelHeader), findsOneWidget);
    expect(tester.getSize(find.byType(WorkspacePanelHeader)).height, 56);
    expect(collapseRect.left, closeTo(panelRect.left + 4, 0.01));
  });

  testWidgets('classic single click opens one image detail', (tester) async {
    final folder = Directory.systemTemp.createTempSync('history_viewer_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/classic.png')
      ..writeAsBytesSync(_solidPng(20, 40, 60));
    final container = _createContainer([
      _image('classic', filePath: file.path),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(_historyApp(container));
    await _pumpRoute(tester);
    await tester.tap(find.byKey(const ValueKey('classic')));
    await _pumpRoute(tester);

    final detail = find.byType(ImageDetailViewer);
    final viewer = tester.widget<ImageDetailViewer>(detail);
    expect(viewer.images, hasLength(1));
    expect(viewer.initialIndex, 0);
    expect(viewer.showThumbnails, isFalse);
    expect(viewer.callbacks?.onDelete, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(ModalRoute.of(tester.element(detail))!.isCurrent, isTrue);
    expect(
      find.widgetWithIcon(ImageDetailViewer, Icons.delete_outline),
      findsNothing,
    );
    expect(file.existsSync(), isTrue);
    expect(_historyIds(container), ['classic']);
  });

  testWidgets('classic detail browses history with left and right arrows', (
    tester,
  ) async {
    final container = _createContainer([
      _image('first'),
      _image('second'),
      _image('third'),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(_historyApp(container));
    await _pumpRoute(tester);
    final second = find.byKey(const ValueKey('second'));
    await tester.ensureVisible(second);
    await tester.tap(second);
    await _pumpRoute(tester);

    final viewer = tester.widget<ImageDetailViewer>(
      find.byType(ImageDetailViewer),
    );
    expect(viewer.images.map((image) => image.identifier), [
      'first',
      'second',
      'third',
    ]);
    expect(viewer.initialIndex, 1);
    expect(viewer.showThumbnails, isTrue);
    expect(_detailIndex(tester), 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await _pumpDetailNavigation(tester);
    expect(_detailIndex(tester), 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await _pumpDetailNavigation(tester);
    expect(_detailIndex(tester), 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _pumpDetailNavigation(tester);
    expect(_detailIndex(tester), 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _pumpDetailNavigation(tester);
    expect(_detailIndex(tester), 2);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _pumpDetailNavigation(tester);
    expect(_detailIndex(tester), 2);
  });

  testWidgets(
    'linked single click selects and second click opens the merged sequence',
    (tester) async {
      final container = _createContainer([
        _image('first'),
        _image('second'),
      ], behavior: HistoryClickBehavior.selectPreview);
      addTearDown(container.dispose);

      await tester.pumpWidget(_historyApp(container));
      await _pumpRoute(tester);

      await tester.tap(find.byKey(const ValueKey('first')));
      await tester.pump();
      expect(container.read(generationPreviewSelectionProvider), 'first');
      expect(find.byType(ImageDetailViewer), findsNothing);
      expect(
        tester
            .widget<SelectableImageCard>(find.byKey(const ValueKey('first')))
            .isPreviewActive,
        isTrue,
      );
      expect(
        container.read(generationPreviewFocusNodeProvider).hasFocus,
        isTrue,
      );

      await tester.tap(find.byKey(const ValueKey('first')));
      await _pumpRoute(tester);
      _expectLinkedViewer(tester, initialIndex: 0);
    },
  );

  testWidgets('linked long press selects its image for bulk actions', (
    tester,
  ) async {
    final container = _createContainer([
      _image('first'),
      _image('second'),
    ], behavior: HistoryClickBehavior.selectPreview);
    addTearDown(container.dispose);

    await tester.pumpWidget(_historyApp(container));
    await _pumpRoute(tester);
    final second = find.byKey(const ValueKey('second'));
    await tester.ensureVisible(second);
    await tester.longPress(second);
    await _pumpRoute(tester);

    expect(tester.widget<SelectableImageCard>(second).isSelected, isTrue);
    expect(find.byType(ImageDetailViewer), findsNothing);
  });

  testWidgets('linked context detail opens the merged sequence at its image', (
    tester,
  ) async {
    final container = _createContainer([
      _image('first'),
      _image('second'),
    ], behavior: HistoryClickBehavior.selectPreview);
    addTearDown(container.dispose);

    await tester.pumpWidget(_historyApp(container));
    await _pumpRoute(tester);
    final second = find.byKey(const ValueKey('second'));
    await tester.ensureVisible(second);
    await _openContextMenu(tester, second);
    await tester.tap(find.text('查看详情'));
    await _pumpRoute(tester);
    await tester.pump();

    _expectLinkedViewer(tester, initialIndex: 1);
  });

  testWidgets('历史详情里在图片上点右键，弹出反推、图生图等菜单', (tester) async {
    final container = _createContainer([
      _image('first'),
      _image('second'),
    ], behavior: HistoryClickBehavior.selectPreview);
    addTearDown(container.dispose);

    await tester.pumpWidget(_historyApp(container));
    await _pumpRoute(tester);
    final second = find.byKey(const ValueKey('second'));
    await tester.ensureVisible(second);
    await _openContextMenu(tester, second);
    await tester.tap(find.text('查看详情'));
    await _pumpRoute(tester);
    await tester.pump();
    expect(find.byType(ImageDetailViewer), findsOneWidget);

    // 图片解码完成后加载遮罩才会撤掉，遮罩在时点不到图片
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    await tester.pump();

    await _openContextMenu(tester, find.byType(DetailImagePage));

    expect(find.text('反推'), findsOneWidget);
    expect(find.text('图生图'), findsOneWidget);
    expect(find.text('风格迁移'), findsOneWidget);
  });

  testWidgets('linked Ctrl rapid clicks toggle bulk selection on every click', (
    tester,
  ) async {
    final container = _createContainer([
      _image('toggle'),
    ], behavior: HistoryClickBehavior.selectPreview);
    addTearDown(container.dispose);

    await tester.pumpWidget(_historyApp(container));
    await tester.pumpAndSettle();
    final finder = find.byKey(const ValueKey('toggle'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(finder);
    await tester.pump();
    expect(tester.widget<SelectableImageCard>(finder).isSelected, isTrue);

    await tester.tap(finder);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(tester.widget<SelectableImageCard>(finder).isSelected, isFalse);
    expect(container.read(generationPreviewSelectionProvider), isNull);
  });

  testWidgets(
    'classic Ctrl rapid clicks stay bulk-only and context opens one',
    (tester) async {
      final container = _createContainer([_image('classic-toggle')]);
      addTearDown(container.dispose);

      await tester.pumpWidget(_historyApp(container));
      await tester.pumpAndSettle();
      final finder = find.byKey(const ValueKey('classic-toggle'));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(finder);
      await tester.pump();
      expect(tester.widget<SelectableImageCard>(finder).isSelected, isTrue);
      await tester.tap(finder);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

      expect(tester.widget<SelectableImageCard>(finder).isSelected, isFalse);
      expect(container.read(generationPreviewSelectionProvider), isNull);
      expect(find.byType(ImageDetailViewer), findsNothing);

      await _openContextMenu(tester, finder);
      await tester.tap(find.text('查看详情'));
      await _pumpRoute(tester);
      await tester.pump();
      final viewer = tester.widget<ImageDetailViewer>(
        find.byType(ImageDetailViewer),
      );
      expect(viewer.images, hasLength(1));
      expect(viewer.showThumbnails, isFalse);
    },
  );

  testWidgets('Windows key does not turn a classic click into bulk selection', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final container = _createContainer([_image('windows-meta')]);
      addTearDown(container.dispose);

      await tester.pumpWidget(_historyApp(container));
      await tester.pumpAndSettle();
      final finder = find.byKey(const ValueKey('windows-meta'));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.tap(finder);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await _pumpRoute(tester);

      final viewer = tester.widget<ImageDetailViewer>(
        find.byType(ImageDetailViewer),
      );
      expect(viewer.images, hasLength(1));
      expect(viewer.initialIndex, 0);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('rapid tall-row navigation settles on the latest selection', (
    tester,
  ) async {
    final images = [
      for (var index = 0; index < 8; index++)
        _image(
          'rapid-$index',
          width: 100,
          height: 400,
          kind: GeneratedImageKind.failedStreamSnapshot,
        ),
    ];
    final container = _createContainer(
      images,
      behavior: HistoryClickBehavior.selectPreview,
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_historyApp(container));
    await tester.pumpAndSettle();
    final selection = container.read(
      generationPreviewSelectionProvider.notifier,
    );
    selection.select('rapid-0');
    for (var index = 0; index < 7; index++) {
      selection.selectNext();
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(milliseconds: 220));
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    final latestPosition = scrollable.position.pixels;
    await tester.pump(const Duration(milliseconds: 300));

    expect(container.read(generationPreviewSelectionProvider), 'rapid-7');
    expect(find.byKey(const ValueKey('rapid-7')), findsOneWidget);
    expect(scrollable.position.pixels, greaterThan(0));
    expect(
      scrollable.position.pixels,
      greaterThanOrEqualTo(latestPosition - 10),
    );
  });

  testWidgets('scroll idle refreshes hover under a stationary pointer', (
    tester,
  ) async {
    final images = [
      for (var index = 0; index < 6; index++)
        _image('hover-$index', kind: GeneratedImageKind.failedStreamSnapshot),
    ];
    final container = _createContainer(images);
    addTearDown(container.dispose);

    await tester.pumpWidget(_historyApp(container));
    await tester.pumpAndSettle();

    final firstCard = find.byKey(const ValueKey('hover-0'));
    final pointerPosition = tester.getCenter(firstCard);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(pointerPosition);
    await tester.pump();

    expect(
      tester
          .widget<ImageCardHoverMotion>(
            find.descendant(
              of: firstCard,
              matching: find.byType(ImageCardHoverMotion),
            ),
          )
          .hovered,
      isTrue,
    );

    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: pointerPosition,
        scrollDelta: const Offset(0, 360),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.pixels, greaterThan(0));
    expect(
      find
          .byType(ImageCardHoverMotion)
          .evaluate()
          .map((element) => (element.widget as ImageCardHoverMotion).hovered)
          .where((hovered) => hovered),
      hasLength(1),
    );
  });

  testWidgets('generation placeholder row participates in selected offset', (
    tester,
  ) async {
    final target = _image('after-placeholder');
    final container = _createContainer(
      [target],
      behavior: HistoryClickBehavior.selectPreview,
      currentImages: [_image('completed-current')],
      status: GenerationStatus.generating,
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_historyApp(container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    container
        .read(generationPreviewSelectionProvider.notifier)
        .select(target.id);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(find.byKey(ValueKey(target.id)), findsOneWidget);
    expect(scrollable.position.pixels, greaterThan(250));
  });

  testWidgets('remount scrolls to selection changed while panel was hidden', (
    tester,
  ) async {
    final images = [
      for (var index = 0; index < 5; index++)
        _image(
          'portrait-$index',
          width: 100,
          height: 400,
          kind: GeneratedImageKind.failedStreamSnapshot,
        ),
    ];
    final container = _createContainer(
      images,
      behavior: HistoryClickBehavior.selectPreview,
    );
    addTearDown(container.dispose);
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);

    await tester.pumpWidget(_historyApp(container, visible: visible));
    await tester.pumpAndSettle();
    visible.value = false;
    await tester.pumpAndSettle();

    final selection = container.read(
      generationPreviewSelectionProvider.notifier,
    );
    selection.select('portrait-0');
    for (var index = 0; index < 4; index++) {
      selection.selectNext();
    }
    expect(container.read(generationPreviewSelectionProvider), 'portrait-4');

    visible.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('portrait-4')), findsOneWidget);
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scrollable.position.pixels, greaterThan(0));
  });

  testWidgets('hands each completion preview to its own history card', (
    tester,
  ) async {
    final firstFrame = StreamPreviewFrame(bytes: _solidPng(255, 0, 0));
    final secondFrame = StreamPreviewFrame(bytes: _solidPng(0, 0, 255));
    final container = _createContainer([]);
    addTearDown(container.dispose);
    final first = _image('batch-first');
    final second = _image('batch-second');
    final notifier = container.read(imageGenerationNotifierProvider.notifier);
    notifier.state = notifier.state.copyWith(
      status: GenerationStatus.completed,
      currentImages: [first, second],
      completionPreviews: {first.id: firstFrame, second.id: secondFrame},
    );

    await tester.pumpWidget(_historyApp(container));
    await tester.pump();

    final firstCard = tester.widget<SelectableImageCard>(
      find.byKey(const ValueKey('batch-first')),
    );
    final secondCard = tester.widget<SelectableImageCard>(
      find.byKey(const ValueKey('batch-second')),
    );
    expect(firstCard.completionPreview, same(firstFrame));
    expect(secondCard.completionPreview, same(secondFrame));
  });

  group('card actions', () {
    testWidgets('hover pins copy and delete left of favorite instead of the '
        'full action bar', (tester) async {
      final container = _createContainer([_image('pinned')]);
      addTearDown(container.dispose);
      await tester.pumpWidget(_cardActionApp(container, width: 200));
      await tester.pump();

      final card = find.byKey(const ValueKey('pinned'));
      expect(_cardAction(card, '收藏'), findsOneWidget);
      expect(_cardAction(card, '复制'), findsNothing);
      expect(_cardAction(card, '删除'), findsNothing);

      final gesture = await _hover(tester, card);
      addTearDown(gesture.removePointer);

      expect(
        find.byKey(const ValueKey('image-card-hover-action-bar-surface')),
        findsNothing,
      );
      final copy = tester.getRect(_cardAction(card, '复制'));
      final delete = tester.getRect(_cardAction(card, '删除'));
      final favorite = tester.getRect(_cardAction(card, '收藏'));
      expect(copy.right, lessThanOrEqualTo(delete.left));
      expect(delete.right, lessThanOrEqualTo(favorite.left));
      expect(copy.center.dy, closeTo(favorite.center.dy, 0.01));
      expect(delete.center.dy, closeTo(favorite.center.dy, 0.01));
      final checkbox = tester.getRect(
        find.descendant(of: card, matching: find.byType(Checkbox)),
      );
      expect(checkbox.right, lessThanOrEqualTo(copy.left));
      final cardRect = tester.getRect(card);
      expect(favorite.right, lessThanOrEqualTo(cardRect.right));
      expect(tester.takeException(), isNull);
    });

    testWidgets('failed snapshots expose delete without copy or favorite', (
      tester,
    ) async {
      final container = _createContainer([
        _image('snapshot', kind: GeneratedImageKind.failedStreamSnapshot),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(_cardActionApp(container));
      await tester.pump();

      final card = find.byKey(const ValueKey('snapshot'));
      final gesture = await _hover(tester, card);
      addTearDown(gesture.removePointer);

      expect(_cardAction(card, '删除'), findsOneWidget);
      expect(_cardAction(card, '复制'), findsNothing);
      expect(_cardAction(card, '收藏'), findsNothing);
    });

    testWidgets('delete asks once and can skip confirmation for this run', (
      tester,
    ) async {
      final container = _createContainer([
        _image('first'),
        _image('second'),
        _image('third'),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(_cardActionApp(container));
      await tester.pump();

      final first = find.byKey(const ValueKey('first'));
      final gesture = await _hover(tester, first);
      addTearDown(gesture.removePointer);
      await tester.tap(_cardAction(first, '删除'), kind: PointerDeviceKind.mouse);
      await _pumpRoute(tester);
      expect(find.text('从历史记录中删除这张图片？此操作不可撤销。'), findsOneWidget);
      await tester.tap(find.text('取消'), kind: PointerDeviceKind.mouse);
      await _pumpRoute(tester);
      expect(_historyIds(container), ['first', 'second', 'third']);

      // 对话框遮罩会让卡片退出悬停，指针再动一下才重新进入。
      await gesture.moveTo(tester.getCenter(first));
      await tester.pump();
      await tester.tap(_cardAction(first, '删除'), kind: PointerDeviceKind.mouse);
      await _pumpRoute(tester);
      await tester.tap(find.text('本次运行期间不再询问'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.tap(
        find.widgetWithText(FilledButton, '删除'),
        kind: PointerDeviceKind.mouse,
      );
      await _pumpRoute(tester);
      expect(_historyIds(container), ['second', 'third']);
      expect(find.byKey(const ValueKey('first')), findsNothing);

      final second = find.byKey(const ValueKey('second'));
      await gesture.moveTo(tester.getCenter(second));
      await tester.pump();
      expect(_cardAction(second, '删除'), findsOneWidget);
      await tester.tap(
        _cardAction(second, '删除'),
        kind: PointerDeviceKind.mouse,
      );
      await _pumpRoute(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(_historyIds(container), ['third']);
    });

    testWidgets('生成历史提示已删文件的登记和图库索引清理原因', (tester) async {
      final cause = StateError('registry write failed');
      const path = 'gallery/history.png';
      final container = _createContainer(
        [_image('saved', filePath: path)],
        deletionResult: SavedFileDeletionResult(
          deletedPaths: [path],
          cleanupFailures: {path: cause},
          indexCleanupFailure: StateError('index write failed'),
        ),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(_cardActionApp(container));
      await tester.pump();
      final card = find.byKey(const ValueKey('saved'));
      final gesture = await _hover(tester, card);
      addTearDown(gesture.removePointer);
      await tester.tap(_cardAction(card, '删除'), kind: PointerDeviceKind.mouse);
      await _pumpRoute(tester);
      await tester.tap(
        find.widgetWithText(FilledButton, '删除'),
        kind: PointerDeviceKind.mouse,
      );
      await _pumpRoute(tester);
      final l10n = lookupAppLocalizations(const Locale('zh'));
      expect(
        find.text(
          l10n.localGallery_deleteCleanupFailed(
            'history.png: ${l10n.localGallery_deleteRegistryCleanupFailed}\n'
            '${l10n.localGallery_deleteIndexCleanupFailed}',
          ),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });

    testWidgets('context menu lists delete for a single card', (tester) async {
      final container = _createContainer([_image('menu')]);
      addTearDown(container.dispose);
      await tester.pumpWidget(_cardActionApp(container));
      await tester.pump();

      await _openContextMenu(tester, find.byKey(const ValueKey('menu')));
      final menuDelete = find.text('删除').last;
      await tester.ensureVisible(menuDelete);
      await tester.pump();
      await tester.tap(menuDelete, kind: PointerDeviceKind.mouse);
      await _pumpRoute(tester);
      expect(find.text('从历史记录中删除这张图片？此操作不可撤销。'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, '删除'),
        kind: PointerDeviceKind.mouse,
      );
      await _pumpRoute(tester);

      expect(_historyIds(container), isEmpty);
    });

    testWidgets('bulk delete removes every selected image after one prompt', (
      tester,
    ) async {
      final container = _createContainer([
        _image('keep'),
        _image('drop-a'),
        _image('drop-b'),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(_cardActionApp(container, width: 200));
      await tester.pump();

      container.read(generationImageCardSelectionProvider.notifier)
        ..enterAndSelect('drop-a')
        ..enterAndSelect('drop-b');
      await tester.pump();

      final bulkDelete = find.byKey(
        const ValueKey('history-batch-action-delete'),
      );
      expect(bulkDelete, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(bulkDelete, kind: PointerDeviceKind.mouse);
      await _pumpRoute(tester);
      expect(find.text('从历史记录中删除选中的 2 张图片？此操作不可撤销。'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(FilledButton, '删除'),
        kind: PointerDeviceKind.mouse,
      );
      await _pumpRoute(tester);

      expect(_historyIds(container), ['keep']);
      expect(bulkDelete, findsNothing);
    });

    for (final width in [200.0, 280.0]) {
      testWidgets('bulk save-as wraps to its own row at ${width.toInt()}px', (
        tester,
      ) async {
        final container = _createContainer([_image('a'), _image('b')]);
        addTearDown(container.dispose);
        await tester.pumpWidget(_cardActionApp(container, width: width));
        await tester.pump();

        container.read(generationImageCardSelectionProvider.notifier)
          ..enterAndSelect('a')
          ..enterAndSelect('b');
        await tester.pump();

        Rect rectOf(String id) =>
            tester.getRect(find.byKey(ValueKey('history-batch-action-$id')));
        final save = rectOf('save');
        final saveAs = rectOf('saveAs');
        final delete = rectOf('delete');

        expect(tester.takeException(), isNull);
        expect(rectOf('export').top, save.top);
        expect(saveAs.top, greaterThan(save.bottom));
        expect(delete.top, greaterThan(saveAs.bottom));
        expect(saveAs.width, delete.width);
      });
    }
  });

  group('多选处理', () {
    tearDown(() => PlatformCapabilities.debugOverride = null);
    const processing = ValueKey('history-batch-processing');

    testWidgets('清空历史后留在预览里的图片，选中后底栏照样能处理', (tester) async {
      final container = _createContainer(const []);
      addTearDown(container.dispose);
      final generation = container.read(
        imageGenerationNotifierProvider.notifier,
      );
      generation.state = generation.state.copyWith(
        displayImages: [_image('kept')],
      );
      await tester.pumpWidget(_cardActionApp(container));
      await tester.pump();
      container
          .read(generationImageCardSelectionProvider.notifier)
          .enterAndSelect('kept');
      await tester.pump();

      await tester.tap(
        find.byKey(const ValueKey('history-batch-action-delete')),
        kind: PointerDeviceKind.mouse,
      );
      await _pumpRoute(tester);
      expect(find.widgetWithText(FilledButton, '删除'), findsOneWidget);
    });

    testWidgets('右键已选中的图片可直接批量放大与增强', (tester) async {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        TargetPlatform.windows,
      );
      await _pumpSelection(tester);
      await _openContextMenu(tester, find.byKey(const ValueKey('a')));

      final labels = tester
          .widget<ProContextMenu>(find.byType(ProContextMenu))
          .items
          .map((item) => item.label);
      expect(labels, containsAll(['放大', 'DLSSNR 图像增强…', '保存', '删除']));
      expect(labels, isNot(contains('图生图')));
    });

    testWidgets('底栏把几种处理收进一个菜单，菜单在按钮上方展开', (tester) async {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        TargetPlatform.windows,
      );
      await _pumpSelection(tester);
      final button = find.byKey(processing);
      expect(
        find.descendant(of: button, matching: find.text('图片处理 (2)')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('history-batch-action-upscale')),
        findsNothing,
      );
      final buttonRect = tester.getRect(button);
      await tester.tap(button, kind: PointerDeviceKind.mouse);
      await _pumpRoute(tester);

      final upscale = find.text('放大');
      expect(upscale.hitTestable(), findsOneWidget);
      expect(find.text('DLSSNR 图像增强…').hitTestable(), findsOneWidget);
      expect(
        tester.getRect(find.byType(ProContextMenu)).bottom,
        lessThanOrEqualTo(buttonRect.top),
        reason: '压住按钮时，鼠标会直接落在菜单项上',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('面板很矮时底栏可滚动到最后一个按钮，列表仍留出位置', (tester) async {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        TargetPlatform.windows,
      );
      await _pumpSelection(tester, height: 220);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(HistoryPanelList)).height,
        greaterThan(40),
      );

      final delete = find.byKey(const ValueKey('history-batch-action-delete'));
      expect(delete.hitTestable(), findsNothing);
      await tester.ensureVisible(delete);
      await tester.pumpAndSettle();
      expect(delete.hitTestable(), findsOneWidget);
    });

    testWidgets('只有一种处理可用时直接给出按钮', (tester) async {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        TargetPlatform.android,
      );
      await _pumpSelection(tester);
      expect(find.byKey(processing), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('history-batch-action-upscale')),
          matching: find.text('放大 (2)'),
        ),
        findsOneWidget,
      );
    });
  });
}

/// 选中两张图并打开历史面板。
Future<ProviderContainer> _pumpSelection(
  WidgetTester tester, {
  double height = 640,
}) async {
  final container = _createContainer([_image('a'), _image('b')]);
  addTearDown(container.dispose);
  await tester.pumpWidget(_cardActionApp(container, height: height));
  await tester.pump();
  container.read(generationImageCardSelectionProvider.notifier)
    ..enterAndSelect('a')
    ..enterAndSelect('b');
  await tester.pump();
  return container;
}

/// 悬停效果要等拖拽文件就绪；卡片动作测试直接给出就绪快照。
Widget _cardActionApp(
  ProviderContainer container, {
  double width = 320,
  double height = 640,
}) => _historyApp(
  container,
  width: width,
  height: height,
  embedded: true,
  preparationService: _ReadySharePreparation(),
);

class _ReadySharePreparation extends ShareImagePreparationService {
  @override
  ShareImagePreparationSnapshot snapshotFor(
    String imageId, {
    required bool stripMetadata,
    ShareImageTransform? transform,
  }) => ShareImagePreparationSnapshot(
    imageId: imageId,
    stripMetadata: stripMetadata,
    status: ShareImagePreparationStatus.ready,
    file: File('$imageId.png'),
  );

  @override
  void enqueue({
    required String imageId,
    required Uint8List imageBytes,
    required String fileName,
    required bool stripMetadata,
    String? sourceFilePath,
    ShareImageTransform? transform,
  }) {}

  @override
  Future<void> retainHistoryImageIds(Set<String> imageIds) async {}
}

Finder _cardAction(Finder card, String tooltip) => find.descendant(
  of: card,
  matching: find.byWidgetPredicate(
    (widget) => widget is IconButton && widget.tooltip == tooltip,
  ),
);

Future<TestGesture> _hover(WidgetTester tester, Finder target) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: Offset.zero);
  await gesture.moveTo(tester.getCenter(target));
  await tester.pump();
  // 测试环境的拖拽设备检测初值是触屏，首个鼠标事件会让卡片重建，第二次移动才进入新区域。
  await gesture.moveTo(tester.getCenter(target) + const Offset(1, 1));
  await tester.pump();
  return gesture;
}

List<String> _historyIds(ProviderContainer container) => [
  for (final image in container.read(imageGenerationNotifierProvider).history)
    image.id,
];

Uint8List _solidPng(int red, int green, int blue) {
  final image = img.Image(width: 4, height: 4, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(red, green, blue, 255));
  return Uint8List.fromList(img.encodePng(image));
}

ProviderContainer _createContainer(
  List<GeneratedImage> images, {
  HistoryClickBehavior behavior = HistoryClickBehavior.openDetail,
  List<GeneratedImage> currentImages = const [],
  GenerationStatus status = GenerationStatus.idle,
  ShareImageTransform? transform,
  SavedFileDeletionResult? deletionResult,
}) {
  final container = ProviderContainer(
    overrides: [
      if (deletionResult != null)
        imageGenerationNotifierProvider.overrideWith(
          () => _HistoryDeletionResult(deletionResult),
        ),
      if (transform != null)
        copyDragWatermarkProvider.overrideWithValue(transform),
      localStorageServiceProvider.overrideWith(
        (_) => _HistoryBehaviorStorage(behavior),
      ),
      shortcutConfigNotifierProvider.overrideWith(
        _HistoryShortcutConfigNotifier.new,
      ),
    ],
  );
  final notifier = container.read(imageGenerationNotifierProvider.notifier);
  notifier.state = notifier.state.copyWith(
    status: status,
    currentImages: currentImages,
    history: images,
    batchWidth: 100,
    batchHeight: 100,
  );
  return container;
}

class _HistoryDeletionResult extends ImageGenerationNotifier {
  _HistoryDeletionResult(this.files);
  final SavedFileDeletionResult files;
  @override
  Future<GeneratedImageRemovalResult> removeImages(
    Iterable<String> imageIds,
  ) async =>
      GeneratedImageRemovalResult(removedCount: imageIds.length, files: files);
}

class _RecordingSharePreparation extends ShareImagePreparationService {
  final enqueued = <String>[];
  @override
  void enqueue({
    required String imageId,
    required Uint8List imageBytes,
    required String fileName,
    required bool stripMetadata,
    String? sourceFilePath,
    ShareImageTransform? transform,
  }) {
    enqueued.add(imageId);
  }

  @override
  Future<void> retainHistoryImageIds(Set<String> imageIds) async {}
}

class _HistoryBehaviorStorage extends LocalStorageService {
  _HistoryBehaviorStorage(this.behavior);

  HistoryClickBehavior behavior;

  @override
  String getHistoryClickBehavior() => behavior.storageValue;

  @override
  Future<void> setHistoryClickBehavior(String value) async {
    behavior = HistoryClickBehavior.fromStorageValue(value);
  }
}

class _HistoryShortcutConfigNotifier extends ShortcutConfigNotifier {
  @override
  Future<ShortcutConfig> build() async => ShortcutConfig.createDefault();
}

GeneratedImage _image(
  String id, {
  String? filePath,
  int width = 32,
  int height = 32,
  GeneratedImageKind kind = GeneratedImageKind.completed,
}) {
  return GeneratedImage(
    id: id,
    filePath: filePath,
    bytes: Uint8List.fromList(
      img.encodePng(img.Image(width: 4, height: 4, numChannels: 4)),
    ),
    width: width,
    height: height,
    kind: kind,
  );
}

Widget _historyApp(
  ProviderContainer container, {
  ValueNotifier<bool>? visible,
  ShareImagePreparationService? preparationService,
  double width = 320,
  double height = 640,
  bool embedded = false,
}) {
  final previewFocusNode = container.read(generationPreviewFocusNodeProvider);
  return InteractionPolicyScope(
    initialPolicy: const InteractionPolicy(
      modality: InteractionModality.pointer,
      touchAvailable: false,
      precisePointerAvailable: true,
    ),
    child: UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Focus(
            focusNode: previewFocusNode,
            child: SizedBox(
              width: width,
              height: height,
              child: visible == null
                  ? HistoryPanel(
                      embedded: embedded,
                      sharePreparationService: preparationService,
                    )
                  : ValueListenableBuilder(
                      valueListenable: visible,
                      builder: (_, isVisible, __) => isVisible
                          ? HistoryPanel(
                              sharePreparationService: preparationService,
                            )
                          : const SizedBox.shrink(),
                    ),
            ),
          ),
        ),
      ),
    ),
  );
}

void _expectLinkedViewer(WidgetTester tester, {required int initialIndex}) {
  final viewer = tester.widget<ImageDetailViewer>(
    find.byType(ImageDetailViewer),
  );
  expect(viewer.images, hasLength(2));
  expect(viewer.initialIndex, initialIndex);
  expect(viewer.showThumbnails, isTrue);
}

int _detailIndex(WidgetTester tester) {
  return tester.widget<DetailTopBar>(find.byType(DetailTopBar)).currentIndex;
}

Future<void> _pumpDetailNavigation(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump();
}

Future<void> _openContextMenu(WidgetTester tester, Finder target) async {
  final gesture = await tester.startGesture(
    tester.getCenter(target),
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await tester.pump();
  await gesture.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _pumpRoute(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}
