import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/prompt/algorithm_config.dart';
import 'package:nai_launcher/data/models/prompt/conditional_branch.dart';
import 'package:nai_launcher/data/models/prompt/dependency_config.dart';
import 'package:nai_launcher/data/models/prompt/diy_category_references.dart';
import 'package:nai_launcher/data/models/prompt/post_process_rule.dart';
import 'package:nai_launcher/data/models/prompt/random_category.dart';
import 'package:nai_launcher/data/models/prompt/random_preset.dart';
import 'package:nai_launcher/data/models/prompt/random_tag_group.dart';
import 'package:nai_launcher/data/models/prompt/rule_tag_match.dart';
import 'package:nai_launcher/data/models/prompt/tag_scope.dart';
import 'package:nai_launcher/data/models/prompt/visibility_rule.dart';
import 'package:nai_launcher/data/models/prompt/weighted_tag.dart';
import 'package:nai_launcher/data/services/random_preset_generation_context.dart';
import 'package:nai_launcher/data/services/random_preset_rules.dart';

import '../../helpers/pbt/pbt.dart';

typedef _PresetScenario = ({
  RandomPreset preset,
  RandomPreset legacyKeyPreset,
  RandomPreset legacyNamePreset,
  String sourceTag,
  int sourceCount,
  bool sourcePresent,
  String gender,
  TagScope scope,
});

_PresetScenario _genPresetScenario(Random rng, int size) {
  final catCount = 2 + rng.nextInt(3); // 2..4 categories
  final catIds = [for (var i = 0; i < catCount; i++) 'cat_id_$i'];
  final catKeys = [for (var i = 0; i < catCount; i++) 'cat_key_$i'];
  final catNames = [for (var i = 0; i < catCount; i++) 'Category $i'];

  const sampleTags = ['blue_eyes', 'red hair', 'closed eyes', 'skirt', 'hat'];
  final triggerTag = sampleTags[rng.nextInt(sampleTags.length)];
  final minDraw = rng.nextInt(3);
  final maxDraw = minDraw + rng.nextInt(4);
  final rangeStr = minDraw == maxDraw ? '$minDraw' : '$minDraw-$maxDraw';
  final cat0Enabled = rng.nextInt(4) != 0;
  final groupEnabled = rng.nextInt(4) != 0;
  final branchEnabled = rng.nextBool();
  final visCondition = VisibilityConditionType
      .values[rng.nextInt(VisibilityConditionType.values.length)];
  final visibleWhenMatched = rng.nextBool();
  final childEnabled = [for (var i = 0; i < catCount; i++) rng.nextBool()];

  RandomPreset buildPreset(List<String> refForCat) {
    final categories = <RandomCategory>[];
    for (var i = 0; i < catCount; i++) {
      final targetIdx = (i + 1) % catCount;
      final groupAId = 'grp_${i}_a';
      final groupBId = 'grp_${i}_b';
      final childId = 'grp_${i}_child';

      final groupA = RandomTagGroup(
        id: groupAId,
        name: 'Group ${i}A',
        enabled: i == 0 ? groupEnabled : true,
        tags: [WeightedTag(tag: sampleTags[i % sampleTags.length], weight: 10)],
        dependencyConfig: i == 1
            ? DependencyConfig(
                type: DependencyType.count,
                sourceCategoryId: refForCat[0],
                mappingRules: {'1': rangeStr, '2-4': '$minDraw-$maxDraw'},
                defaultValue: '0',
              )
            : null,
        visibilityRules: i == 0
            ? [
                VisibilityRule(
                  id: 'vis_$i',
                  name: 'Vis $i',
                  conditionType: visCondition,
                  targetCategoryId: refForCat[targetIdx],
                  sourceCategoryId: refForCat[0],
                  conditionValue: triggerTag,
                  visibleWhenMatched: visibleWhenMatched,
                ),
              ]
            : const [],
        conditionalBranchConfig: i == 0
            ? ConditionalBranchConfig(
                id: 'branch_cfg_$i',
                name: 'Branch $i',
                enabled: branchEnabled,
                branches: [
                  ConditionalBranch(
                    name: 'b0',
                    enabled: branchEnabled,
                    tagGroupIds: [groupBId],
                    conditions: {refForCat[0]: triggerTag},
                  ),
                ],
              )
            : null,
        postProcessRules: i == 0
            ? [
                PostProcessRule(
                  id: 'pp_$i',
                  name: 'PP $i',
                  triggerTags: [triggerTag],
                  action: PostProcessAction.removeCategory,
                  targetCategoryIds: [refForCat[targetIdx]],
                ),
              ]
            : const [],
        children: [
          RandomTagGroup(
            id: childId,
            name: 'Child $i',
            enabled: childEnabled[i],
            tags: const [WeightedTag(tag: 'child_tag', weight: 10)],
          ),
        ],
      );

      final groupB = RandomTagGroup(
        id: groupBId,
        name: 'Group ${i}B',
        enabled: true,
        tags: [
          WeightedTag(tag: sampleTags[(i + 2) % sampleTags.length], weight: 10),
        ],
      );

      categories.add(
        RandomCategory(
          id: catIds[i],
          key: catKeys[i],
          name: catNames[i],
          enabled: i == 0 ? cat0Enabled : true,
          groups: [groupA, groupB],
        ),
      );
    }

    return RandomPreset(
      id: 'preset_test',
      name: 'Test Preset',
      algorithmConfig: AlgorithmConfig(
        globalVisibilityRules: VisibilityRuleSet(
          rules: [
            VisibilityRule(
              id: 'gvis_0',
              name: 'Global Vis',
              conditionType: VisibilityConditionType.tagNotExists,
              targetCategoryId: refForCat[catCount - 1],
              sourceCategoryId: refForCat[0],
              conditionValue: 'forbid_tag',
              visibleWhenMatched: true,
            ),
          ],
        ),
        globalPostProcessRules: PostProcessRuleSet(
          rules: [
            PostProcessRule(
              id: 'gpp_0',
              name: 'Global PP',
              triggerCategoryIds: [refForCat[0]],
              action: PostProcessAction.remove,
              targetTags: const ['removed_tag'],
            ),
          ],
        ),
      ),
      categories: categories,
    );
  }

  return (
    preset: buildPreset(catIds),
    legacyKeyPreset: buildPreset(catKeys),
    legacyNamePreset: buildPreset(catNames),
    sourceTag: triggerTag,
    sourceCount: 1 + rng.nextInt(4),
    sourcePresent: rng.nextBool(),
    gender: const ['girl', 'boy', 'other'][rng.nextInt(3)],
    scope: TagScope.values[rng.nextInt(TagScope.values.length)],
  );
}

Set<String> _collectAllCategoryAndGroupIds(RandomPreset preset) {
  final ids = <String>{};
  void visitGroup(RandomTagGroup g) {
    ids.add(g.id);
    for (final child in g.children) {
      visitGroup(child);
    }
  }

  for (final c in preset.categories) {
    ids.add(c.id);
    for (final g in c.groups) {
      visitGroup(g);
    }
  }
  return ids;
}

Set<String> _collectAllReferencedIds(RandomPreset preset) {
  final refs = <String>{};
  for (final r in preset.algorithmConfig.globalVisibilityRules?.rules ??
      const <VisibilityRule>[]) {
    refs.add(r.sourceCategoryId);
    refs.add(r.targetCategoryId);
  }
  for (final r in preset.algorithmConfig.globalPostProcessRules?.rules ??
      const <PostProcessRule>[]) {
    refs.addAll(r.triggerCategoryIds);
    refs.addAll(r.targetCategoryIds);
  }
  void visitGroup(RandomTagGroup g) {
    if (g.dependencyConfig != null &&
        g.dependencyConfig!.sourceCategoryId != characterCountReference) {
      refs.add(g.dependencyConfig!.sourceCategoryId);
    }
    for (final r in g.visibilityRules) {
      refs.add(r.sourceCategoryId);
      refs.add(r.targetCategoryId);
    }
    for (final r in g.postProcessRules) {
      refs.addAll(r.triggerCategoryIds);
      refs.addAll(r.targetCategoryIds);
    }
    for (final b in g.conditionalBranchConfig?.branches ??
        const <ConditionalBranch>[]) {
      refs.addAll(b.tagGroupIds);
      for (final key in b.conditions.keys) {
        if (key != characterCountReference &&
            key != characterGenderVariable &&
            key != characterCountCategoryVariable) {
          refs.add(key);
        }
      }
    }
    for (final child in g.children) {
      visitGroup(child);
    }
  }

  for (final c in preset.categories) {
    for (final g in c.groups) {
      visitGroup(g);
    }
  }
  return refs;
}

void main() {
  group('RandomPresetRules properties', () {
    test(
      'canonicalization is idempotent and legacy key/name references resolve identically to IDs',
      () {
        checkProperty<_PresetScenario>(
          description:
              'RandomPresetRules canonicalization idempotency and legacy reference equivalence',
          generate: _genPresetScenario,
          runs: 80,
          property: (s) {
            final byId = RandomPresetRules(s.preset);
            final byKey = RandomPresetRules(s.legacyKeyPreset);
            final byName = RandomPresetRules(s.legacyNamePreset);

            // Idempotency: constructing RandomPresetRules a second time is a no-op.
            expect(RandomPresetRules(byId.preset).preset, equals(byId.preset));

            // Legacy key and unique name references canonicalize to identical preset.
            expect(byKey.preset, equals(byId.preset));
            expect(byName.preset, equals(byId.preset));

            // Build identical generation contexts and assert identical rule evaluation.
            RandomPresetGenerationContext makeContext() {
              final ctx = RandomPresetGenerationContext(
                characterGender: s.gender,
                characterCount: s.sourceCount,
              );
              if (s.sourcePresent) {
                final cat0 = byId.preset.categories.first;
                ctx.addCategoryTags(
                  cat0.key,
                  List.filled(s.sourceCount, s.sourceTag),
                  categoryId: cat0.id,
                );
              }
              return ctx;
            }

            final ctxId = makeContext();
            final ctxKey = makeContext();
            final ctxName = makeContext();

            for (var i = 0; i < byId.preset.categories.length; i++) {
              final cat = byId.preset.categories[i];
              final eligId = byId.isCategoryEligible(
                cat,
                ctxId,
                scope: s.scope,
              );
              expect(
                byKey.isCategoryEligible(
                  byKey.preset.categories[i],
                  ctxKey,
                  scope: s.scope,
                ),
                equals(eligId),
              );
              expect(
                byName.isCategoryEligible(
                  byName.preset.categories[i],
                  ctxName,
                  scope: s.scope,
                ),
                equals(eligId),
              );

              if (!cat.enabled) {
                expect(eligId, isFalse);
              }

              for (final group in cat.groups) {
                if (!group.enabled) {
                  expect(
                    byId.isGroupEligible(group, ctxId, scope: s.scope),
                    isFalse,
                  );
                }
                final count = byId.dependentSelectionCount(
                  group,
                  ctxId,
                  () => 7,
                );
                expect(
                  byKey.dependentSelectionCount(group, ctxKey, () => 7),
                  equals(count),
                );
                expect(
                  byName.dependentSelectionCount(group, ctxName, () => 7),
                  equals(count),
                );
              }
            }
          },
        );
      },
    );

    test(
      'RandomPreset JSON round-trip and copyFrom isolate 100% of internal IDs without dangling refs',
      () {
        checkProperty<_PresetScenario>(
          description: 'RandomPreset JSON round-trip and copyFrom ID isolation',
          generate: _genPresetScenario,
          runs: 60,
          property: (s) {
            // Exact JSON round-trip (jsonEncode invokes nested toJson()).
            final encoded = jsonDecode(jsonEncode(s.preset.toJson()))
                as Map<String, dynamic>;
            final roundTripped = RandomPreset.fromJson(encoded);
            expect(roundTripped, equals(s.preset));

            // copyFrom remaps 100% of category & group IDs and leaves 0 dangling refs.
            final copied = RandomPreset.copyFrom(s.preset, name: 'Copied');
            final originalIds = _collectAllCategoryAndGroupIds(s.preset);
            final copiedIds = _collectAllCategoryAndGroupIds(copied);
            final copiedRefs = _collectAllReferencedIds(copied);

            expect(copied.id, isNot(equals(s.preset.id)));
            expect(
              copiedIds.intersection(originalIds),
              isEmpty,
              reason: 'copied preset reused original category/group IDs',
            );
            expect(
              copiedRefs.intersection(originalIds),
              isEmpty,
              reason: 'copied preset still references original IDs',
            );
            expect(
              copiedIds.containsAll(copiedRefs),
              isTrue,
              reason: 'copied preset contains dangling internal reference',
            );
          },
        );
      },
    );

    test(
      'disabled categories and groups never leak visibility, branch ownership, or post-process rules',
      () {
        checkProperty<({bool disableCategory, bool disableGroup})>(
          description: 'disabled category/group rule isolation in RandomPresetRules',
          pinnedExamples: const [
            (disableCategory: true, disableGroup: false),
            (disableCategory: false, disableGroup: true),
            (disableCategory: true, disableGroup: true),
          ],
          generate: (rng, size) => (
            disableCategory: rng.nextBool(),
            disableGroup: rng.nextBool(),
          ),
          runs: 40,
          property: (flags) {
            if (!flags.disableCategory && !flags.disableGroup) return;
            final ownerGroup = RandomTagGroup(
              id: 'g_owner',
              name: 'Owner',
              enabled: !flags.disableGroup,
              visibilityRules: const [
                VisibilityRule(
                  id: 'v1',
                  name: 'Hide target',
                  conditionType: VisibilityConditionType.tagExists,
                  targetCategoryId: 'cat_target',
                  sourceCategoryId: 'cat_src',
                  conditionValue: 'trigger',
                  visibleWhenMatched: false,
                ),
              ],
              conditionalBranchConfig: const ConditionalBranchConfig(
                id: 'bc1',
                name: 'BC',
                branches: [
                  ConditionalBranch(
                    name: 'b1',
                    tagGroupIds: ['g_owned'],
                  ),
                ],
              ),
              postProcessRules: const [
                PostProcessRule(
                  id: 'pp1',
                  name: 'Remove alpha',
                  triggerTags: ['trigger'],
                  action: PostProcessAction.remove,
                  targetTags: ['alpha'],
                ),
              ],
            );
            const ownedGroup = RandomTagGroup(id: 'g_owned', name: 'Owned');
            final srcCat = RandomCategory(
              id: 'cat_src',
              key: 'src',
              name: 'Source',
              enabled: !flags.disableCategory,
              groups: [ownerGroup, ownedGroup],
            );
            const targetCat = RandomCategory(
              id: 'cat_target',
              key: 'target',
              name: 'Target',
              groups: [RandomTagGroup(id: 'g_t', name: 'T')],
            );

            final rules = RandomPresetRules(
              RandomPreset(
                id: 'p_disabled',
                name: 'Disabled Test',
                categories: [srcCat, targetCat],
              ),
            );
            final ctx = RandomPresetGenerationContext()
              ..addCategoryTags('src', ['trigger'], categoryId: 'cat_src');

            // Disabled owner's visibility rule must NOT hide targetCat.
            expect(rules.isCategoryEligible(targetCat, ctx), isTrue);
            // Disabled owner's post-process rule must NOT remove 'alpha'.
            expect(
              rules.applyPostProcess(['trigger', 'alpha'], ctx),
              equals(['trigger', 'alpha']),
            );
            // When the group itself is disabled, g_owned is NOT branch-owned.
            if (flags.disableGroup) {
              expect(rules.isBranchOwned(srcCat, ownedGroup), isFalse);
            }
          },
        );
      },
    );

    test(
      'dependentSelectionCount stays within [min, max] bounds and exists/excludes are complements',
      () {
        checkProperty<({int lo, int hi, int sourceCount, int drawSeed})>(
          description: 'DependencyConfig range bounds and exists/excludes complement',
          pinnedExamples: const [
            (lo: 0, hi: 0, sourceCount: 1, drawSeed: 0),
            (lo: 1, hi: 5, sourceCount: 2, drawSeed: 999),
            (lo: 3, hi: 3, sourceCount: 0, drawSeed: 42),
          ],
          generate: (rng, size) {
            final lo = rng.nextInt(5);
            final hi = lo + rng.nextInt(6);
            return (
              lo: lo,
              hi: hi,
              sourceCount: rng.nextInt(5),
              drawSeed: rng.nextInt(100000),
            );
          },
          runs: 100,
          property: (s) {
            final depCount = DependencyConfig(
              type: DependencyType.count,
              sourceCategoryId: 'cat_a',
              mappingRules: {'${s.sourceCount}': '${s.lo}-${s.hi}'},
            );
            const depExists = DependencyConfig(
              type: DependencyType.exists,
              sourceCategoryId: 'cat_a',
            );
            const depExcludes = DependencyConfig(
              type: DependencyType.excludes,
              sourceCategoryId: 'cat_a',
            );

            final gCount = RandomTagGroup(
              id: 'g_count',
              name: 'Count',
              dependencyConfig: depCount,
            );
            const gExists = RandomTagGroup(
              id: 'g_exists',
              name: 'Exists',
              dependencyConfig: depExists,
            );
            const gExcludes = RandomTagGroup(
              id: 'g_excludes',
              name: 'Excludes',
              dependencyConfig: depExcludes,
            );
            final preset = RandomPreset(
              id: 'p_dep',
              name: 'Dep',
              categories: [
                const RandomCategory(id: 'cat_a', key: 'a', name: 'A'),
                RandomCategory(
                  id: 'cat_b',
                  key: 'b',
                  name: 'B',
                  groups: [gCount, gExists, gExcludes],
                ),
              ],
            );
            final rules = RandomPresetRules(preset);
            final ctx = RandomPresetGenerationContext();
            if (s.sourceCount > 0) {
              ctx.addCategoryTags(
                'a',
                List.generate(s.sourceCount, (i) => 't_$i'),
                categoryId: 'cat_a',
              );
            }

            final draw = rules.dependentSelectionCount(
              gCount,
              ctx,
              () => s.drawSeed,
            );
            expect(draw, isNotNull);
            expect(draw, inInclusiveRange(s.lo, s.hi));

            // exists and excludes are exact boolean complements and never control selection count.
            expect(
              rules.dependentSelectionCount(gExists, ctx, () => s.drawSeed),
              isNull,
            );
            expect(
              rules.dependentSelectionCount(gExcludes, ctx, () => s.drawSeed),
              isNull,
            );
            final existsOk = rules.isGroupEligible(gExists, ctx);
            final excludesOk = rules.isGroupEligible(gExcludes, ctx);
            expect(existsOk, equals(s.sourceCount > 0));
            expect(excludesOk, equals(!existsOk));
          },
        );
      },
    );

    test(
      'ruleTagMatchKey is invariant under weight syntax, case, and space/underscore swaps, '
      'and removeCategory preserves its own triggering tag',
      () {
        const words = ['closed', 'eyes', 'blue', 'hair', 'long', 'skirt', 'hat'];
        checkProperty<List<String>>(
          description: 'ruleTagMatchKey invariance and removeCategory trigger preservation',
          pinnedExamples: const [
            ['closed', 'eyes'],
            ['blue', 'hair'],
          ],
          generate: (rng, size) {
            final len = 1 + rng.nextInt(3);
            return List.generate(len, (_) => words[rng.nextInt(words.length)]);
          },
          runs: 100,
          property: (parts) {
            final plainSpace = parts.join(' ');
            final plainUnder = parts.join('_');
            final expectedKey = ruleTagMatchKey(plainSpace);

            expect(ruleTagMatchKey(expectedKey), equals(expectedKey));
            expect(ruleTagMatchKey(plainUnder), equals(expectedKey));
            expect(ruleTagMatchKey(plainSpace.toUpperCase()), equals(expectedKey));
            expect(ruleTagMatchKey('1.2::$plainUnder::'), equals(expectedKey));
            expect(ruleTagMatchKey('{$plainSpace}'), equals(expectedKey));
            expect(ruleTagMatchKey('[$plainUnder]'), equals(expectedKey));
            expect(ruleTagMatchKey('($plainSpace:1.3)'), equals(expectedKey));

            // removeCategory rule triggered by a tag inside the target category
            // removes sibling category tags while preserving the trigger tag.
            final rule = PostProcessRule(
              id: 'rm_cat',
              name: 'Remove Cat',
              triggerTags: [plainSpace],
              action: PostProcessAction.removeCategory,
              targetCategoryIds: const ['cat_eyes'],
            );
            final triggerWeighted = '1.1::$plainUnder::';
            const siblingTag = 'unrelated_eye_color';
            const outsideTag = 'keep_outside';
            final processed = rule.apply(
              [triggerWeighted, siblingTag, outsideTag],
              {
                'cat_eyes': [triggerWeighted, siblingTag],
              },
            );
            expect(processed, contains(triggerWeighted));
            expect(processed, contains(outsideTag));
            expect(processed, isNot(contains(siblingTag)));
          },
        );
      },
    );
  });
}
