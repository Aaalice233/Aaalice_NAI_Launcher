import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/online_gallery/gallery_item.dart';
import 'package:nai_launcher/data/models/online_gallery/gallery_source.dart';
import 'package:nai_launcher/presentation/widgets/online_gallery/gallery_detail_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recomputes media index when only focused media index changes', () {
    const media = [GalleryMedia(id: 'first'), GalleryMedia(id: 'second')];
    const initialItem = GalleryItem(
      id: 1,
      workId: 'work-1',
      sourceId: GallerySourceId.aiTag,
      focusedMediaIndex: 0,
    );
    const updatedItem = GalleryItem(
      id: 1,
      workId: 'work-1',
      sourceId: GallerySourceId.aiTag,
      focusedMediaIndex: 1,
    );
    const detail = GalleryDetail(item: initialItem, media: media);
    final controller = GalleryDetailController(
      item: initialItem,
      detail: detail,
      isFavorited: false,
    );
    addTearDown(controller.dispose);

    controller.update(item: updatedItem, detail: detail, isFavorited: false);

    expect(controller.mediaIndex, 1);
    expect(controller.currentMedia?.id, 'second');
  });

  test(
    'sendToPreciseReference tracks pending state and resets on error',
    () async {
      const item = GalleryItem(
        id: 2,
        workId: 'work-2',
        sourceId: GallerySourceId.danbooru,
      );
      final controller = GalleryDetailController(
        item: item,
        detail: const GalleryDetail(item: item, media: []),
        isFavorited: false,
      );
      addTearDown(controller.dispose);

      final completer = Completer<void>();
      final pending = controller.sendToPreciseReference(() => completer.future);
      expect(controller.preciseReferenceActionPending, isTrue);

      completer.completeError(StateError('boom'));
      await expectLater(pending, throwsStateError);
      expect(controller.preciseReferenceActionPending, isFalse);
    },
  );
}
