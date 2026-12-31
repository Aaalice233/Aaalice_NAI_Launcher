import 'package:flutter/material.dart';

import '../../../../core/cloud_sync/change_review.dart';
import '../../../../core/utils/text_comparison.dart';
import '../../../themes/design_tokens.dart';
import 'cloud_sync_review_labels.dart';

/// Shows part by part how an item differs between this device and the other
/// side, or what it contains if only one of them has it.
class CloudSyncReviewComparison extends StatelessWidget {
  const CloudSyncReviewComparison({
    super.key,
    required this.change,
    required this.labels,
  });

  final CloudSyncItemChange change;
  final CloudSyncReviewLabels labels;

  static const _columnsExtent = 480.0;
  static const _nameExtent = 112.0;

  bool get _hasTwoSides => change.kind == CloudSyncItemChangeKind.modified;

  @override
  Widget build(BuildContext context) {
    final parts = _parts();
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= _columnsExtent * scale;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: DesignTokens.spacingXs,
          children: [
            if (columns && _hasTwoSides && parts.any((part) => !part.differs))
              _columnsRow(
                scale,
                const SizedBox.shrink(),
                _caption(context, labels.localSide),
                _caption(context, labels.remoteSide),
              ),
            for (final part in parts)
              if (columns)
                _wide(context, part, scale)
              else
                _narrow(context, part),
          ],
        );
      },
    );
  }

  List<_Part> _parts() {
    final parts = [
      for (final detail in change.details)
        _Part.of(detail, change.kind, labels),
    ];
    final named = [
      for (final part in parts)
        if (part.name != null) part,
    ];
    return named.isEmpty ? parts.take(1).toList() : named;
  }

  Widget _wide(BuildContext context, _Part part, double scale) {
    if (part.name == null) return _narrow(context, part);
    final name = _caption(context, part.name!);
    if (part.differs) {
      return _columnsRow(scale, name, _value(context, labels.differs));
    }
    return _columnsRow(
      scale,
      name,
      _values(context, part.local ?? part.remote!),
      _hasTwoSides ? _values(context, part.remote!) : null,
    );
  }

  Widget _columnsRow(
    double scale,
    Widget name,
    Widget first, [
    Widget? second,
  ]) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: DesignTokens.spacingMd,
    children: [
      SizedBox(width: _nameExtent * scale, child: name),
      Expanded(child: first),
      if (second != null) Expanded(child: second),
    ],
  );

  Widget _narrow(BuildContext context, _Part part) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: DesignTokens.spacingXxs,
    children: [
      if (part.name case final name?) _caption(context, name),
      if (part.differs)
        _value(context, labels.differs)
      else ...[
        if (part.local case final local?)
          _values(context, local, side: _hasTwoSides ? labels.localSide : null),
        if (part.remote case final remote?)
          _values(
            context,
            remote,
            side: _hasTwoSides ? labels.remoteSide : null,
          ),
      ],
    ],
  );

  Widget _caption(BuildContext context, String text) =>
      Text(text, style: _captionStyle(context));

  TextStyle? _captionStyle(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
  }

  Widget _value(BuildContext context, String text) =>
      Text(text, style: Theme.of(context).textTheme.bodyMedium);

  Widget _values(
    BuildContext context,
    List<ComparedText> texts, {
    String? side,
  }) {
    final theme = Theme.of(context);
    final marked = TextStyle(
      fontWeight: FontWeight.w600,
      backgroundColor: theme.colorScheme.surfaceContainerHighest,
    );
    return Text.rich(
      TextSpan(
        style: theme.textTheme.bodyMedium,
        children: [
          if (side != null)
            TextSpan(text: '$side  ', style: _captionStyle(context)),
          for (final text in texts)
            TextSpan(text: text.text, style: text.differs ? marked : null),
        ],
      ),
    );
  }
}

/// One differing part, ready to be shown. A side without the item is null.
class _Part {
  const _Part(this.name, this.local, this.remote) : differs = false;

  const _Part.unreadable(this.name)
    : local = null,
      remote = null,
      differs = true;

  factory _Part.of(
    CloudSyncItemDetail detail,
    CloudSyncItemChangeKind kind,
    CloudSyncReviewLabels labels,
  ) {
    final name = labels.field(detail);
    List<ComparedText> plain(Object? value) => [
      ComparedText(
        labels.value(detail, value) ?? labels.present,
        differs: false,
      ),
    ];
    switch (kind) {
      case CloudSyncItemChangeKind.deleted:
        return _Part(name, plain(detail.local), null);
      case CloudSyncItemChangeKind.added:
        return _Part(name, null, plain(detail.remote));
      case CloudSyncItemChangeKind.modified:
        final CloudSyncItemDetail(:local, :remote) = detail;
        if (local == null || remote == null) {
          return _Part(name, plain(local), plain(remote));
        }
        final here = labels.value(detail, local);
        final there = labels.value(detail, remote);
        if (here == null || there == null || here == there) {
          return _Part.unreadable(name);
        }
        final comparison = TextComparison(here, there);
        return _Part(name, comparison.left, comparison.right);
    }
  }

  final String? name;
  final List<ComparedText>? local;
  final List<ComparedText>? remote;

  /// Set when nothing but the fact that both sides differ can be shown.
  final bool differs;
}
