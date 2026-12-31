import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_usage_snapshot.dart';
import 'package:nai_launcher/data/services/fixed_tag/fixed_tag_usage_record_store.dart';

/// What is recorded for a saved image. Two in a row share their fixed tags.
({FixedTagUsageRecord record, FixedTagUsageSnapshot snapshot}) savedImage(
  int index,
) {
  final snapshot = FixedTagUsageSnapshot(
    entries: [
      FixedTagUsageEntry(
        fixedTagId: 'fixed-${index ~/ 2}',
        name: 'Fixed tag',
        content: 'content',
        weight: 1,
        renderedContent: 'content',
        position: FixedTagPosition.prefix,
        promptType: FixedTagPromptType.positive,
        order: 0,
      ),
    ],
  );
  return (
    record: FixedTagUsageRecord(
      contentHash: '${sha256.convert(utf8.encode('image $index'))}',
      fingerprint: snapshot.fingerprint,
      recordedAt: DateTime.utc(2026, 1, 1, 0, index),
    ),
    snapshot: snapshot,
  );
}
