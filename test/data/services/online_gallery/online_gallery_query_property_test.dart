import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/online_gallery/gallery_item.dart';
import 'package:nai_launcher/data/models/online_gallery/gallery_source.dart';
import 'package:nai_launcher/data/services/online_gallery/online_gallery_query.dart';

import '../../../helpers/pbt/pbt.dart';

const _tagWords = [
  '1girl',
  'solo',
  'blue_eyes',
  'long hair',
  'rating:g',
  '-nsfw',
  '*wild*',
  'artist:foo',
  '桜',
  'cat_ears',
];

GalleryItem _makeItem({
  required int id,
  required GallerySourceId sourceId,
  required String rating,
  required List<String> tags,
  String? title,
}) => GalleryItem(
  id: id,
  sourceId: sourceId,
  site: sourceId.key,
  rating: rating,
  title: title,
  tags: tags,
  tagString: tags.join(' '),
);

void main() {
  const queryService = OnlineGalleryQuery();

  group('OnlineGalleryQuery properties', () {
    test('buildSearchQuery is idempotent for both fuzzyMatch=false and true', () {
      const seps = [' ', ', ', '，', '\t', '  '];
      checkProperty<String>(
        description: 'OnlineGalleryQuery.buildSearchQuery idempotency and special-tag safety',
        pinnedExamples: const [
          '',
          '   , ，  ',
          '1girl, solo，blue_eyes',
          'rating:g, -bad_tag, *star*, plain',
        ],
        generate: (rng, size) {
          final count = rng.nextInt(1 + (size ~/ 15).clamp(1, 6));
          final buffer = StringBuffer();
          for (var i = 0; i < count; i++) {
            if (i > 0) buffer.write(seps[rng.nextInt(seps.length)]);
            buffer.write(_tagWords[rng.nextInt(_tagWords.length)]);
          }
          return buffer.toString();
        },
        shrink: shrinkString,
        runs: 120,
        property: (raw) {
          final exact = queryService.buildSearchQuery(raw, fuzzyMatch: false);
          final fuzzy = queryService.buildSearchQuery(raw, fuzzyMatch: true);

          // Idempotency in both modes.
          expect(
            queryService.buildSearchQuery(exact, fuzzyMatch: false),
            equals(exact),
          );
          expect(
            queryService.buildSearchQuery(fuzzy, fuzzyMatch: true),
            equals(fuzzy),
          );

          // Output never contains commas or consecutive spaces.
          expect(exact.contains(','), isFalse);
          expect(exact.contains('，'), isFalse);
          expect(exact.contains('  '), isFalse);
          expect(fuzzy.contains('  '), isFalse);

          // Special tags are never wrapped with extra '*...*'.
          if (exact.isNotEmpty) {
            final exactTokens = exact.split(' ');
            final fuzzyTokens = fuzzy.split(' ');
            expect(fuzzyTokens.length, equals(exactTokens.length));
            for (var i = 0; i < exactTokens.length; i++) {
              final tok = exactTokens[i];
              if (queryService.isSpecialTag(tok)) {
                expect(fuzzyTokens[i], equals(tok));
              } else {
                expect(fuzzyTokens[i], equals('*$tok*'));
              }
            }
          }
        },
      );
    });

    test('normalizePolicyTag is idempotent and strips leading negation and whitespace', () {
      checkProperty<String>(
        description: 'OnlineGalleryQuery.normalizePolicyTag idempotency and invariants',
        pinnedExamples: const [
          '',
          '   ',
          '---',
          ' - - Blue   Eyes ',
          'RATING:G',
          '-long_hair',
        ],
        generate: (rng, size) {
          final prefix = '-' * rng.nextInt(4);
          final leadSpace = ' ' * rng.nextInt(3);
          final core = _tagWords[rng.nextInt(_tagWords.length)];
          final extra = rng.nextBool() ? '  ${_tagWords[rng.nextInt(_tagWords.length)]}' : '';
          final cased = rng.nextBool() ? core.toUpperCase() : core;
          return '$leadSpace$prefix$leadSpace$cased$extra ';
        },
        shrink: shrinkString,
        runs: 120,
        property: (raw) {
          final norm = queryService.normalizePolicyTag(raw);
          if (norm == null) return;
          expect(norm, isNotEmpty);
          expect(norm.startsWith('-'), isFalse);
          expect(RegExp(r'\s').hasMatch(norm), isFalse);
          expect(norm, equals(norm.toLowerCase()));
          // Idempotent.
          expect(queryService.normalizePolicyTag(norm), equals(norm));
          // Invariant under adding leading '-' or surrounding whitespace.
          expect(queryService.normalizePolicyTag(' -- $norm '), equals(norm));
        },
      );
    });

    test('rawPageIdentity is permutation- and duplicate-invariant', () {
      checkProperty<List<GalleryItem>>(
        description: 'OnlineGalleryQuery.rawPageIdentity set invariance',
        generate: (rng, size) {
          final count = rng.nextInt(1 + (size ~/ 12).clamp(1, 8));
          return List.generate(
            count,
            (_) => _makeItem(
              id: 1 + rng.nextInt(6),
              sourceId:
                  GallerySourceId.values[rng.nextInt(GallerySourceId.values.length)],
              rating: 'g',
              tags: const ['1girl'],
            ),
          );
        },
        runs: 100,
        property: (items) {
          final rng = Random(items.length * 17 + 3);
          final shuffled = List<GalleryItem>.of(items)..shuffle(rng);
          final duplicated = [...items, ...shuffled];
          final idBase = queryService.rawPageIdentity(items);
          expect(queryService.rawPageIdentity(shuffled), equals(idBase));
          expect(queryService.rawPageIdentity(duplicated), equals(idBase));
        },
      );
    });

    test(
      'matchesFavoriteSearch is monotonic on added terms and space/underscore invariant',
      () {
        checkProperty<({GalleryItem item, String term1, String term2})>(
          description: 'OnlineGalleryQuery.matchesFavoriteSearch monotonicity and normalization',
          generate: (rng, size) {
            final tags = [
              for (var i = 0; i < 1 + rng.nextInt(4); i++)
                _tagWords[rng.nextInt(_tagWords.length)],
            ];
            return (
              item: _makeItem(
                id: 1,
                sourceId: GallerySourceId.danbooru,
                rating: 'g',
                tags: tags,
                title: rng.nextBool() ? 'Sunset_${_tagWords[rng.nextInt(_tagWords.length)]}' : null,
              ),
              term1: _tagWords[rng.nextInt(_tagWords.length)],
              term2: _tagWords[rng.nextInt(_tagWords.length)],
            );
          },
          runs: 120,
          property: (s) {
            // Empty query always matches.
            expect(queryService.matchesFavoriteSearch(s.item, ''), isTrue);
            expect(queryService.matchesFavoriteSearch(s.item, ' , ， '), isTrue);

            final matchOne = queryService.matchesFavoriteSearch(s.item, s.term1);
            final matchBoth = queryService.matchesFavoriteSearch(
              s.item,
              '${s.term1}, ${s.term2}',
            );
            // Monotonicity: adding a term never expands matches.
            if (matchBoth) expect(matchOne, isTrue);

            // Space/underscore and ASCII case invariance.
            expect(
              queryService.matchesFavoriteSearch(
                s.item,
                s.term1.replaceAll('_', ' ').toUpperCase(),
              ),
              equals(matchOne),
            );
            expect(
              queryService.matchesFavoriteSearch(
                s.item,
                s.term1.replaceAll(' ', '_').toLowerCase(),
              ),
              equals(matchOne),
            );
          },
        );
      },
    );

    test(
      'filterLocal enforces blacklist and ratings, preserves order, and is idempotent',
      () {
        const allRatings = ['g', 's', 'q', 'e'];
        checkProperty<
          ({
            List<GalleryItem> items,
            Set<String> ratings,
            Set<String> blacklist,
          })
        >(
          description: 'OnlineGalleryQuery.filterLocal soundness, order, and idempotency',
          generate: (rng, size) {
            final count = 1 + rng.nextInt(10);
            final items = List.generate(count, (i) {
              final source =
                  GallerySourceId.values[rng.nextInt(GallerySourceId.values.length)];
              final tags = [
                for (var t = 0; t < 1 + rng.nextInt(3); t++)
                  _tagWords[rng.nextInt(_tagWords.length)],
              ];
              return _makeItem(
                id: i + 1,
                sourceId: source,
                rating: allRatings[rng.nextInt(allRatings.length)],
                tags: tags,
              );
            });
            final ratings = {
              for (final r in allRatings)
                if (rng.nextBool()) r,
            };
            final blacklist = {
              for (var i = 0; i < rng.nextInt(3); i++)
                (rng.nextBool() ? '-' : '') +
                    _tagWords[rng.nextInt(_tagWords.length)]
                        .replaceAll('_', ' ')
                        .toUpperCase(),
            };
            return (items: items, ratings: ratings, blacklist: blacklist);
          },
          runs: 100,
          property: (s) {
            final filtered = queryService.filterLocal(
              items: s.items,
              ratings: s.ratings,
              blacklist: s.blacklist,
            );
            final normalizedBlack = s.blacklist
                .map(queryService.normalizePolicyTag)
                .whereType<String>()
                .toSet();

            // Soundness: every kept item obeys rating and normalized blacklist.
            var lastIndex = -1;
            for (final item in filtered) {
              final idx = s.items.indexOf(item);
              expect(idx, greaterThan(lastIndex)); // Preserves relative order!
              lastIndex = idx;

              final supportsRatings =
                  gallerySourceCapabilities[item.sourceId]!.supportsRatings;
              if (supportsRatings && s.ratings.length != 4) {
                expect(s.ratings, contains(item.rating));
              }
              for (final tag in item.tags) {
                expect(
                  normalizedBlack,
                  isNot(contains(queryService.normalizePolicyTag(tag))),
                );
              }
            }

            // Idempotency.
            final refiltered = queryService.filterLocal(
              items: filtered,
              ratings: s.ratings,
              blacklist: s.blacklist,
            );
            expect(refiltered, equals(filtered));
          },
        );
      },
    );
  });
}
