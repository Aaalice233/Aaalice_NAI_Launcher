import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/widgets/bulk_action_bar.dart';

void main() {
  Future<void> pumpBar(
    WidgetTester tester, {
    required bool pageSelected,
    required bool allSelected,
    double width = 1400,
    double textScale = 1,
    List<BulkActionItem>? actions,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 180));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: BulkActionBar(
              selectedCount: 12,
              isAllSelected: pageSelected,
              isAllAvailableSelected: allSelected,
              onExit: () {},
              onSelectAll: () {},
              onSelectAllAvailable: () {},
              selectAllLabel: 'Select page',
              deselectAllLabel: 'Deselect page',
              selectAllAvailableLabel: 'Select all results',
              deselectAllAvailableLabel: 'Deselect all results',
              actions:
                  actions ??
                  [
                    BulkActionItem(
                      icon: Icons.archive_outlined,
                      label: 'Pack',
                      onPressed: () {},
                    ),
                    BulkActionItem(
                      icon: Icons.delete_outline,
                      label: 'Delete',
                      onPressed: () {},
                      isDanger: true,
                    ),
                  ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('uses distinct icons for page and all-result selection states', (
    tester,
  ) async {
    await pumpBar(tester, pageSelected: false, allSelected: false);

    expect(find.byIcon(Icons.check_box_outlined), findsOneWidget);
    expect(find.byIcon(Icons.done_all), findsOneWidget);

    await pumpBar(tester, pageSelected: true, allSelected: true);

    expect(find.byIcon(Icons.indeterminate_check_box_outlined), findsOneWidget);
    expect(find.byIcon(Icons.remove_done), findsOneWidget);
  });

  testWidgets('keeps visible actions aligned to the trailing edge', (
    tester,
  ) async {
    await pumpBar(tester, pageSelected: false, allSelected: false);

    expect(find.text('Pack'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    final trailingButton = tester.getRect(
      find.widgetWithText(TextButton, 'Delete'),
    );
    final bar = tester.getRect(find.byType(BulkActionBar));
    expect(trailingButton.right, closeTo(bar.right - 10, 0.01));
  });

  testWidgets('uses icon-only actions on compact widths without overflow', (
    tester,
  ) async {
    await pumpBar(tester, pageSelected: false, allSelected: false, width: 900);

    expect(find.byIcon(Icons.archive_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('many actions', () {
    const labels = [
      'Upscale',
      'DLSSNR Image Enhancement…',
      'Watermark & redact…',
      'Edit metadata',
      'Move to category',
      'Pack selected',
      'Add to album',
      'Remove from album',
      'Delete',
    ];
    final actions = [
      for (final label in labels)
        BulkActionItem(
          icon: Icons.photo_outlined,
          label: label,
          onPressed: () {},
          isDanger: label == 'Delete',
          showDividerBefore: label == 'Delete',
        ),
    ];

    testWidgets('labels give way before the row overflows', (tester) async {
      for (final (width, labelled) in [
        (900.0, false),
        (1180.0, false),
        (1400.0, false),
        (3200.0, true),
      ]) {
        await pumpBar(
          tester,
          pageSelected: false,
          allSelected: false,
          width: width,
          actions: actions,
        );
        expect(
          find.text('Watermark & redact…'),
          labelled ? findsOneWidget : findsNothing,
          reason: '$width',
        );
        expect(find.byTooltip('Watermark & redact…'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '$width');
      }
    });

    testWidgets('large text collapses into the menu when icons do not fit', (
      tester,
    ) async {
      for (final width in [320.0, 700.0, 840.0]) {
        await pumpBar(
          tester,
          pageSelected: false,
          allSelected: false,
          width: width,
          textScale: 3,
          actions: actions,
        );
        expect(tester.takeException(), isNull, reason: '$width');
      }
      await pumpBar(
        tester,
        pageSelected: false,
        allSelected: false,
        width: 320,
        actions: actions,
      );
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('Watermark & redact…'), findsOneWidget);
    });
  });
}
