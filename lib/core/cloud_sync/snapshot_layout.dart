import 'models.dart';

/// How a backup is divided into packs and manifest pages. The next one keeps
/// that division where it can, so that unchanged parts need no upload. Only the
/// members listed for a pack have to be right; the rest is a hint.
class SnapshotLayout {
  const SnapshotLayout({
    this.packs = const {},
    this.singles = const {},
    this.pageStarts = const {},
  });

  factory SnapshotLayout.of(
    SnapshotManifest manifest, {
    required Set<String> pageStarts,
  }) {
    final packed = {for (final members in manifest.packs.values) ...members};
    return SnapshotLayout(
      packs: manifest.packs,
      singles: {
        for (final record in manifest.records)
          if (record.objectId case final id? when !packed.contains(id)) id,
      },
      pageStarts: pageStarts,
    );
  }

  factory SnapshotLayout.fromJson(Object? value) {
    List<String> strings(Object? value) => switch (value) {
      final List<Object?> items => items.cast<String>().toList(),
      _ => throw const CloudFormatException('invalid snapshot layout'),
    };
    final json = strictJsonMap(value, const {'packs', 'singles', 'pageStarts'});
    final packs = json['packs'];
    if (packs is! Map<String, Object?>) {
      throw const CloudFormatException('invalid snapshot layout');
    }
    return SnapshotLayout(
      packs: packs.map((id, members) => MapEntry(id, strings(members))),
      singles: strings(json['singles']).toSet(),
      pageStarts: strings(json['pageStarts']).toSet(),
    );
  }

  /// The members of every pack, in the order of their bytes. Packs are listed
  /// by age, so that what is only ever added ends up on the last manifest page.
  final Map<String, List<String>> packs;

  /// Objects that stay on their own, so that the images of an earlier release
  /// are not uploaded again in packs.
  final Set<String> singles;

  /// The first record or pack of every manifest page.
  final Set<String> pageStarts;

  /// For a cloud without a backup, which has to receive every object anyway.
  SnapshotLayout withoutSingles() => withSinglesOf(const SnapshotLayout());

  /// Leaves out what is new since [previous], so that an image that was added by
  /// itself still ends up in a pack with the next ones.
  SnapshotLayout withSinglesOf(SnapshotLayout previous) => SnapshotLayout(
    packs: packs,
    singles: singles.intersection(previous.singles),
    pageStarts: pageStarts,
  );

  Map<String, Object> toJson() => {
    'packs': packs,
    'singles': singles.toList(growable: false),
    'pageStarts': pageStarts.toList(growable: false),
  };
}
