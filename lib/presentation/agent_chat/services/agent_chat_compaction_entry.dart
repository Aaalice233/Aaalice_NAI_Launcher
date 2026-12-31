import '../../../core/agent/harness/compaction/compaction.dart';
import '../../../core/agent/harness/session/session.dart';
import '../../../core/agent/harness/session/session_context.dart';

/// 把压缩结果写成主分支上的条目；[summarizedEntries] 是取快照时的分支长度。
Future<CompactionEntry> appendChatCompaction(
  Session session,
  CompactResult result, {
  required int summarizedEntries,
}) async {
  final branch = await session.findEntriesOnBranch(
    const EntryQuery(order: EntryOrder.oldestFirst),
  );
  // 生成摘要期间写入的消息既不在摘要里也不在保留尾部，不补上模型就看不到。
  final late = buildSessionContext(branch.sublist(summarizedEntries)).messages;
  final entry = CompactionEntry(
    id: session.idGenerator(),
    summary: result.summary,
    retainedTail: [...result.retainedTail, ...late],
    tokensBefore: result.tokensBefore,
    details: result.details,
    usage: result.usage,
  );
  return await session.appendEntry(entry, 'main') as CompactionEntry;
}
