import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import 'derivative_source.dart';
import 'derivative_editor_state.dart';

/// 批量编辑时的图片条：切换当前图片，并标出每张生效的打码区域与水印取舍。
class DerivativeEditorFilmstrip extends StatefulWidget {
  const DerivativeEditorFilmstrip({
    super.key,
    required this.sources,
    required this.state,
    required this.onSelected,
  });

  final List<DerivativeSource> sources;
  final DerivativeEditorState state;
  final ValueChanged<int> onSelected;

  @override
  State<DerivativeEditorFilmstrip> createState() =>
      _DerivativeEditorFilmstripState();
}

class _DerivativeEditorFilmstripState extends State<DerivativeEditorFilmstrip> {
  static const double _extent = 72;
  static const double _padding = 8;

  final _controller = ScrollController();

  @override
  void didUpdateWidget(DerivativeEditorFilmstrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.imageIndex != widget.state.imageIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealCurrent());
    }
  }

  void _revealCurrent() {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    final start = _padding + widget.state.imageIndex * _extent;
    final target = position.pixels.clamp(
      start + _extent - position.viewportDimension,
      start,
    );
    final offset = target.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (offset == position.pixels) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpTo(offset);
    } else {
      _controller.animateTo(
        offset,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _extent,
    child: Scrollbar(
      controller: _controller,
      child: ListView.builder(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _padding),
        itemExtent: _extent,
        itemCount: widget.sources.length,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: _FilmstripItem(
            source: widget.sources[index],
            position: context.l10n.derivative_imagePosition(
              index + 1,
              widget.sources.length,
            ),
            regionCount: widget.state.images[index].regions
                .where((region) => region.isUsable)
                .length,
            skipsWatermark:
                widget.state.addsWatermark &&
                widget.state.images[index].skipsWatermark,
            selected: index == widget.state.imageIndex,
            onTap: () => widget.onSelected(index),
          ),
        ),
      ),
    ),
  );
}

class _FilmstripItem extends StatelessWidget {
  const _FilmstripItem({
    required this.source,
    required this.position,
    required this.regionCount,
    required this.skipsWatermark,
    required this.selected,
    required this.onTap,
  });

  final DerivativeSource source;
  final String position;
  final int regionCount;
  final bool skipsWatermark;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final cacheWidth = (64 * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Tooltip(
      message: source.fileName,
      child: Semantics(
        button: true,
        selected: selected,
        label: [
          position,
          source.fileName,
          if (regionCount > 0) '${l10n.mosaic_regions} $regionCount',
          if (skipsWatermark) l10n.derivative_skipWatermark,
        ].join(', '),
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: colors.surfaceContainerHighest,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: selected
                ? BorderSide(color: colors.primary, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            onTap: onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Ink.image(
                  image: ResizeImage.resizeIfNeeded(
                    cacheWidth,
                    null,
                    source.thumbnail,
                  ),
                  fit: BoxFit.cover,
                  onImageError: (_, __) {},
                ),
                if (regionCount > 0 || skipsWatermark)
                  Positioned(
                    right: 3,
                    bottom: 3,
                    child: _FilmstripBadge(
                      regionCount: regionCount,
                      skipsWatermark: skipsWatermark,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FilmstripBadge extends StatelessWidget {
  const _FilmstripBadge({
    required this.regionCount,
    required this.skipsWatermark,
  });

  final int regionCount;
  final bool skipsWatermark;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.68),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 3,
        children: [
          if (regionCount > 0) ...[
            const Icon(Icons.grid_on_rounded, size: 11, color: Colors.white),
            Text(
              '$regionCount',
              textScaler: TextScaler.noScaling,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                height: 1.1,
              ),
            ),
          ],
          if (skipsWatermark)
            const Icon(
              Icons.remove_circle_outline,
              size: 11,
              color: Colors.white,
            ),
        ],
      ),
    ),
  );
}
