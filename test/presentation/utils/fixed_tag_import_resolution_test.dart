import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/presentation/utils/fixed_tag_import_resolution.dart';

void main() {
  test('structured empty snapshot is authoritative', () {
    final resolution = resolveFixedTagImport(
      metadata: const NaiImageMetadata(
        prompt: 'masterpiece, subject',
        fixedTagUsageData: {'version': 1, 'entries': <dynamic>[]},
      ),
      entries: [FixedTagEntry.create(name: 'A', content: 'masterpiece')],
    );

    expect(resolution.source, FixedTagImportSource.structured);
    expect(resolution.snapshot?.entries, isEmpty);
    expect(resolution.metadata.fixedPrefixTags, isEmpty);
  });

  test('structured snapshot strips fixed tags from the main prompt', () {
    final resolution = resolveFixedTagImport(
      metadata: const NaiImageMetadata(
        prompt: 'masterpiece, best quality, 1girl, watermark',
        fixedTagUsageData: {
          'version': 1,
          'entries': [
            {
              'name': 'A',
              'content': 'masterpiece, best quality',
              'weight': 1,
              'rendered_content': 'masterpiece, best quality',
              'position': 'prefix',
              'prompt_type': 'positive',
              'order': 0,
            },
            {
              'name': 'B',
              'content': 'watermark',
              'weight': 1,
              'rendered_content': 'watermark',
              'position': 'suffix',
              'prompt_type': 'positive',
              'order': 1,
            },
          ],
        },
      ),
      entries: const [],
    );

    expect(resolution.source, FixedTagImportSource.structured);
    expect(resolution.metadata.mainPrompt, '1girl');
  });

  test('legacy fields are authoritative and block extra inference', () {
    final resolution = resolveFixedTagImport(
      metadata: const NaiImageMetadata(
        prompt: 'recorded, current, subject',
        fixedPrefixTags: ['recorded'],
        hasRecordedFixedTagFields: true,
      ),
      entries: [FixedTagEntry.create(name: 'current', content: 'current')],
    );

    expect(resolution.source, FixedTagImportSource.legacyFields);
    expect(resolution.metadata.fixedPrefixTags, ['recorded']);
    expect(resolution.snapshot?.entries.single.renderedContent, 'recorded');
  });

  test('old image can match exact boundaries from the current library', () {
    final entry = FixedTagEntry.create(
      name: 'A',
      content: 'masterpiece, best quality',
    );
    final resolution = resolveFixedTagImport(
      metadata: const NaiImageMetadata(
        prompt: 'masterpiece, best quality, 1girl',
      ),
      entries: [entry],
    );

    expect(resolution.source, FixedTagImportSource.currentLibrary);
    expect(resolution.metadata.mainPrompt, '1girl');
    expect(resolution.snapshot?.entries.single.fixedTagId, entry.id);
  });

  test('issue 219 prompt remains intact when no user-library entry matches', () {
    const prompt =
        '<quality>\n2::best quality::,masterpiece,very aesthetic, highres, absurdres, highly finished\n</quality>';
    final resolution = resolveFixedTagImport(
      metadata: const NaiImageMetadata(prompt: prompt),
      entries: const [],
    );

    expect(resolution.source, FixedTagImportSource.unknown);
    expect(resolution.metadata.mainPrompt, prompt);
    expect(resolution.metadata.fixedPrefixTags, isEmpty);
  });

  group('images without a usage record', () {
    const userPrompt = '1girl';

    FixedTagImportResolution importGenerated(
      List<FixedTagEntry> sent, {
      List<FixedTagEntry>? library,
    }) => resolveFixedTagImport(
      metadata: NaiImageMetadata(
        prompt: sent.applyToPrompt(userPrompt),
        negativePrompt: sent.applyToNegativePrompt(userPrompt),
      ),
      entries: library ?? sent,
    );

    void expectLinked(
      FixedTagImportResolution resolution,
      List<FixedTagEntry> entries, {
      String? reason,
    }) {
      expect(resolution.metadata.mainPrompt, userPrompt, reason: reason);
      expect(
        resolution.metadata.mainNegativePrompt,
        userPrompt,
        reason: reason,
      );
      expect(resolution.snapshot?.entries.map((usage) => usage.fixedTagId), [
        for (final entry in entries) entry.id,
      ], reason: reason);
    }

    for (final promptType in FixedTagPromptType.values) {
      for (final position in FixedTagPosition.values) {
        test('weighted multi-tag entry is linked as '
            '${promptType.name} ${position.name}', () {
          final entry = FixedTagEntry.create(
            name: 'style',
            content: 'watercolor, soft lighting',
            weight: 1.05,
            position: position,
            promptType: promptType,
          );

          final resolution = importGenerated([entry]);

          expect(resolution.source, FixedTagImportSource.currentLibrary);
          expectLinked(resolution, [entry]);
        });
      }
    }

    test('neighbouring entries are linked in sending order', () {
      FixedTagEntry entry(
        String content,
        double weight,
        int sortOrder, {
        FixedTagPosition position = FixedTagPosition.prefix,
      }) => FixedTagEntry.create(
        name: content,
        content: content,
        weight: weight,
        position: position,
        sortOrder: sortOrder,
      );
      final entries = [
        entry('watercolor, soft lighting', 1.05, 0),
        entry('rain', 0.9, 1),
        entry('fog, mist', 1, 2),
        entry('film grain, bokeh', 0.9, 3, position: FixedTagPosition.suffix),
        entry('sunset, dusk', 1.1, 4, position: FixedTagPosition.suffix),
      ];

      expectLinked(importGenerated(entries), entries);
    });

    test('entry stays linked after its weight is changed', () {
      for (final content in ['watercolor', 'watercolor, soft lighting']) {
        for (final sentWeight in [0.9, 1.0, 1.05]) {
          final sent = FixedTagEntry.create(
            name: 'style',
            content: content,
            weight: sentWeight,
          );
          for (final currentWeight in [0.9, 1.0, 1.05, 1.2]) {
            final current = sent.update(weight: currentWeight);

            expectLinked(importGenerated([sent], library: [current]), [
              current,
            ], reason: '$content: sent at $sentWeight, now $currentWeight');
          }
        }
      }
    });

    test('weights, brackets and commas inside the content do not hide it', () {
      const contents = [
        '{watercolor}, {soft lighting}',
        '{watercolor, {soft lighting}}, [rain, fog]',
        '{rain, 1.2::fog::}, mist',
        '1.2::watercolor::',
        '1.2::watercolor::, soft lighting',
        '1.2::watercolor, soft lighting, ::',
        'watercolor,\nsoft lighting,',
        'watercolor,',
        'name (series, title), a girl {in red}, rain',
        ':}, smile,',
        'smile, :}, rain',
      ];
      for (final content in contents) {
        for (final weight in [0.9, 1.0, 1.05]) {
          final entry = FixedTagEntry.create(
            name: 'style',
            content: content,
            weight: weight,
          );

          expectLinked(importGenerated([entry]), [
            entry,
          ], reason: '$content at $weight');
        }
      }
    });

    test('entry stays linked after its own content is reweighted', () {
      const edits = {
        '1.2::Watercolor::': '1.3::watercolor::',
        '1.2::watercolor::, {rain}': 'watercolor, [rain]',
        '1.2::watercolor, soft lighting::': 'watercolor, soft lighting',
        '1.2::{watercolor,\nsoft lighting}::': 'watercolor, soft lighting',
        '1.2::{watercolor, rain}::, fog': '{watercolor, rain}, fog',
        'fog, 1.2::watercolor, rain::': 'fog, watercolor, rain',
        'fog, {watercolor, rain}': 'fog, watercolor, rain',
        'artist:foo, artist:bar': '1.2::artist:foo, artist:bar::',
        ':}, smile': '1.2:::}, smile::',
      };
      for (final MapEntry(key: sentContent, value: currentContent)
          in edits.entries) {
        for (final weight in [1.0, 1.05]) {
          final sent = FixedTagEntry.create(
            name: 'style',
            content: sentContent,
            weight: weight,
          );
          final current = sent.update(content: currentContent);

          expectLinked(importGenerated([sent], library: [current]), [
            current,
          ], reason: '$sentContent at $weight, now $currentContent');
        }
      }
    });

    test('the longest entry wins even after its weight is changed', () {
      final short = FixedTagEntry.create(name: 'short', content: 'watercolor');
      final long = FixedTagEntry.create(
        name: 'long',
        content: 'watercolor, rain',
        sortOrder: 1,
      );
      final current = long.update(weight: 1.05);

      expectLinked(importGenerated([long], library: [short, current]), [
        current,
      ]);
    });

    test('the entry sent with the same weight wins over its copies', () {
      const content = 'watercolor, soft lighting';
      for (final position in FixedTagPosition.values) {
        final copies = [
          for (final (index, (content, weight)) in [
            ('{$content}', 1.2),
            (content, 1.2),
            (content, 1.05),
            (content, 1.0),
          ].indexed)
            FixedTagEntry.create(
              name: '$content x$weight',
              content: content,
              weight: weight,
              position: position,
              sortOrder: index,
            ),
        ];

        for (final sent in copies) {
          expectLinked(importGenerated([sent], library: copies), [
            sent,
          ], reason: '${position.name} ${sent.name}');
        }
      }
    });

    test('copies used together are each linked in order', () {
      for (final position in FixedTagPosition.values) {
        for (final secondWeight in [1.0, 1.2]) {
          final entries = [
            for (final (index, (content, weight)) in [
              ('watercolor', 1.0),
              ('watercolor', secondWeight),
              ('rain', 1.0),
            ].indexed)
              FixedTagEntry.create(
                name: '$index',
                content: content,
                weight: weight,
                position: position,
                sortOrder: index,
              ),
          ];

          expectLinked(
            importGenerated(entries),
            entries,
            reason: '${position.name} x$secondWeight',
          );
        }
      }
    });

    test('copies stay linked after all of them were regrouped', () {
      final sent = FixedTagEntry.create(
        name: 'sent',
        content: '{watercolor, rain}, fog',
      );
      final current = sent.update(content: 'watercolor, rain, fog');
      final copy = FixedTagEntry.create(
        name: 'copy',
        content: current.content,
        weight: 1.2,
        sortOrder: 1,
      );

      expectLinked(importGenerated([sent], library: [copy, current]), [
        current,
      ]);
    });

    test('a prefix and a suffix entry never claim the same tag', () {
      final prefix = FixedTagEntry.create(
        name: 'prefix',
        content: 'watercolor, rain',
      );
      final suffix = FixedTagEntry.create(
        name: 'suffix',
        content: 'rain',
        position: FixedTagPosition.suffix,
      );

      final resolution = resolveFixedTagImport(
        metadata: const NaiImageMetadata(prompt: 'watercolor, rain'),
        entries: [suffix, prefix],
      );

      expect(resolution.snapshot?.entries.map((entry) => entry.name), [
        'prefix',
      ]);
    });

    test('separate entries are not mistaken for one regrouped entry', () {
      FixedTagEntry entry(String content, {int sortOrder = 0}) =>
          FixedTagEntry.create(
            name: content,
            content: content,
            sortOrder: sortOrder,
          );

      for (final (sent, lookalike) in [
        (
          [entry('watercolor'), entry('rain', sortOrder: 1)],
          '{watercolor, rain}',
        ),
        (
          [entry('1.2::watercolor, rain::'), entry('fog', sortOrder: 1)],
          'watercolor, rain, fog',
        ),
      ]) {
        expectLinked(
          importGenerated(sent, library: [entry(lookalike), ...sent]),
          sent,
          reason: lookalike,
        );
      }
    });

    test('a numeric weight opened and closed by two entries links both', () {
      for (final opening in ['1.2::watercolor', '1.2::']) {
        for (final (closing, position) in [
          ('rain::', FixedTagPosition.prefix),
          ('2024::', FixedTagPosition.prefix),
          ('::', FixedTagPosition.suffix),
        ]) {
          final entries = [
            FixedTagEntry.create(name: 'start', content: opening),
            FixedTagEntry.create(name: 'middle', content: 'fog', sortOrder: 1),
            FixedTagEntry.create(
              name: 'end',
              content: closing,
              position: position,
              sortOrder: 2,
            ),
          ];

          expectLinked(
            importGenerated(entries),
            entries,
            reason: '$opening ... $closing',
          );
        }
      }
    });

    void expectUntouched(String prompt, List<FixedTagEntry> library) {
      final resolution = resolveFixedTagImport(
        metadata: NaiImageMetadata(prompt: prompt),
        entries: library,
      );

      expect(
        resolution.source,
        FixedTagImportSource.unknown,
        reason: '$prompt <- ${library.map((entry) => entry.content)}',
      );
      expect(resolution.metadata.mainPrompt, prompt);
    }

    test('a weighted group is never taken apart', () {
      for (final last in ['soft lighting', '2024']) {
        for (final (opening, closing) in [('{', '}'), ('1.2::', '::')]) {
          final group = '${opening}watercolor, rain, $last$closing';
          for (final position in FixedTagPosition.values) {
            final entries = [
              for (final content in [
                'watercolor, rain',
                'watercolor',
                'rain, $last',
                last,
              ])
                FixedTagEntry.create(
                  name: content,
                  content: content,
                  position: position,
                ),
            ];

            expectUntouched(
              position == FixedTagPosition.prefix
                  ? '$group, 1girl'
                  : '1girl, $group',
              entries,
            );
          }
        }
      }
    });

    test('a weight closed without a comma is still one group', () {
      expectUntouched('1.2::watercolor, rain:: 1girl, solo', [
        FixedTagEntry.create(name: 'start', content: 'watercolor'),
      ]);
    });

    test('an image that ends midway through an entry is left alone', () {
      for (final position in FixedTagPosition.values) {
        for (final content in ['watercolor, rain', 'rain, watercolor']) {
          expectUntouched('watercolor', [
            FixedTagEntry.create(
              name: content,
              content: content,
              position: position,
            ),
          ]);
        }
      }
    });

    test('an unpaired weight marker does not hide the entry next to it', () {
      final entries = [
        FixedTagEntry.create(name: 'start', content: 'watercolor'),
        FixedTagEntry.create(
          name: 'end',
          content: 'rain',
          position: FixedTagPosition.suffix,
        ),
      ];
      for (final prompt in [
        'watercolor, 1girl::, solo, rain',
        'watercolor, 1girl, 1.2::solo, rain',
        '1.2::watercolor, 1girl, solo, rain',
        '1.2::watercolor::, 1girl::, solo, rain',
        '1.2::watercolor, 1.3::1girl, solo::, rain',
      ]) {
        final resolution = resolveFixedTagImport(
          metadata: NaiImageMetadata(prompt: prompt),
          entries: entries,
        );

        expect(resolution.snapshot?.entries.map((entry) => entry.name), [
          'start',
          'end',
        ], reason: prompt);
      }
    });

    test('brackets inside a tag are part of the tag', () {
      const lookalikes = {
        'a b': 'a[b]',
        'tag 1': 'tag[1]',
        'a b c': 'a{b}c',
        ':}': ':{',
        '{}': '{,}',
        '[]': '{{}, {}}',
      };
      for (final MapEntry(key: content, value: written) in lookalikes.entries) {
        for (final position in FixedTagPosition.values) {
          final entry = FixedTagEntry.create(
            name: content,
            content: content,
            position: position,
          );

          expectUntouched(
            position == FixedTagPosition.prefix
                ? '$written, 1girl'
                : '1girl, $written',
            [entry],
          );
        }
      }
    });
  });
}
