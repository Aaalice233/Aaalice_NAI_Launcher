import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/agent/harness/session/session.dart';
import '../../../core/agent/harness/session/session_jsonl.dart';

/// Read-only integrity classification for a Launcher JSONL session file.
enum AgentSessionIntegrityStatus {
  /// The session passes strict Harness replay without recovery.
  valid,

  /// Legacy Launcher session containing malformed middle junk line(s) strictly
  /// between otherwise consecutive valid `seq` mutations (`1..N` with zero
  /// gaps and no ambiguous suffix). Eligible for explicit verified-copy
  /// recovery while keeping the original file untouched.
  recoverableLegacyMiddleJunk,

  /// Real `seq` gap, invalid/unknown mutation, missing/invalid header, or
  /// ambiguous leading/trailing corruption. Append remains blocked and
  /// automated copy recovery is refused.
  unrecoverable,
}

class AgentSessionLineIssue {
  const AgentSessionLineIssue({
    required this.lineNumber,
    required this.reason,
    required this.excerpt,
  });

  final int lineNumber;
  final String reason;
  final String excerpt;
}

class AgentSessionRecoveryDiagnostic {
  const AgentSessionRecoveryDiagnostic({
    required this.sourcePath,
    required this.header,
    required this.status,
    required this.hadIncompleteCrashTail,
    required this.validMutationCount,
    required this.skippedJunkLines,
    required this.blockingIssues,
    required this.previewName,
    required this.previewMessageCount,
    required this.summaryMessage,
  });

  final String sourcePath;
  final SessionMetadata? header;
  final AgentSessionIntegrityStatus status;
  final bool hadIncompleteCrashTail;
  final int validMutationCount;
  final List<AgentSessionLineIssue> skippedJunkLines;
  final List<AgentSessionLineIssue> blockingIssues;
  final String? previewName;
  final int previewMessageCount;
  final String summaryMessage;

  bool get canCreateVerifiedCopy =>
      status == AgentSessionIntegrityStatus.recoverableLegacyMiddleJunk;
}

class AgentSessionRecoveredCopy {
  const AgentSessionRecoveredCopy({
    required this.sourcePath,
    required this.recoveredPath,
    required this.metadata,
    required this.diagnostic,
  });

  final String sourcePath;
  final String recoveredPath;
  final SessionMetadata metadata;
  final AgentSessionRecoveryDiagnostic diagnostic;
}

/// Outside-Harness read-only inspector and explicit verified-copy recovery for
/// legacy Launcher JSONL sessions (OD-2).
///
/// The Pi Harness (`lib/core/agent/harness/`) strictly rejects corrupt middle
/// lines, sequence gaps, invalid mutations, and ambiguous suffixes without
/// modifying disk state. This presentation-layer service inspects a damaged
/// session read-only and, ONLY when malformed junk lines sit strictly between
/// otherwise consecutive valid `seq`s, can write a separate verified copy
/// while preserving the original file byte-for-byte intact.
abstract final class AgentSessionRecoveryService {
  static const int _maxExcerptLength = 120;

  static File sessionFileForId(JsonlSessionRepo repository, String sessionId) =>
      File(
        p.join(repository.baseDir.path, 'agent_chat', 'sessions', '$sessionId.jsonl'),
      );

  static AgentSessionRecoveryDiagnostic inspectSession(
    JsonlSessionRepo repository,
    String sessionId,
  ) => inspectFile(sessionFileForId(repository, sessionId));

  /// Inspects [file] strictly read-only. Never writes or truncates [file].
  static AgentSessionRecoveryDiagnostic inspectFile(File file) =>
      _analyzeFile(file).diagnostic;

  /// Creates a separate verified copy in [repository] for a legacy session
  /// classified as [AgentSessionIntegrityStatus.recoverableLegacyMiddleJunk].
  ///
  /// Preserves the original file byte-for-byte untouched.
  static Future<AgentSessionRecoveredCopy> createVerifiedCopyInRepo(
    JsonlSessionRepo repository,
    String sourceSessionId, {
    String? recoveredSessionId,
  }) async {
    final sourceFile = sessionFileForId(repository, sourceSessionId);
    final candidateId =
        recoveredSessionId ?? _allocateRecoveredSessionId(repository, sourceSessionId);
    _validateSessionId(candidateId);
    final targetFile = sessionFileForId(repository, candidateId);
    return createVerifiedCopy(
      sourceFile,
      targetFile: targetFile,
      recoveredSessionId: candidateId,
    );
  }

  /// Creates a separate verified copy at [targetFile] from [sourceFile].
  ///
  /// Refuses any session that is not [AgentSessionIntegrityStatus.recoverableLegacyMiddleJunk],
  /// verifies the staged copy with strict [JsonlSessionStorage] replay before
  /// atomic publication, and preserves [sourceFile] untouched.
  static Future<AgentSessionRecoveredCopy> createVerifiedCopy(
    File sourceFile, {
    required File targetFile,
    required String recoveredSessionId,
  }) async {
    _validateSessionId(recoveredSessionId);
    if (p.equals(p.normalize(sourceFile.absolute.path), p.normalize(targetFile.absolute.path))) {
      throw SessionError(
        SessionErrorCode.invalidPayload,
        'Recovered copy path must be distinct from source session file',
      );
    }
    if (targetFile.existsSync()) {
      throw SessionError(
        SessionErrorCode.alreadyExists,
        'Recovered session file already exists: ${targetFile.path}',
      );
    }

    final analysis = _analyzeFile(sourceFile);
    final diagnostic = analysis.diagnostic;
    final header = diagnostic.header;
    if (!diagnostic.canCreateVerifiedCopy || header == null) {
      throw SessionError(
        SessionErrorCode.invalidEntry,
        'Session is not eligible for legacy verified-copy recovery: '
        '${diagnostic.summaryMessage}',
      );
    }

    final recoveredMetadata = SessionMetadata(
      id: recoveredSessionId,
      createdAt: header.createdAt,
      parentSessionId: header.id,
    );
    await targetFile.parent.create(recursive: true);
    final tempFile = File('${targetFile.path}.tmp');
    try {
      final buffer = StringBuffer()
        ..writeln(jsonEncode(SessionJsonlProtocol.encodeHeader(recoveredMetadata)));
      for (final rawLine in analysis.validRawMutationLines) {
        buffer.writeln(rawLine);
      }
      await tempFile.writeAsString(buffer.toString(), flush: true);

      // Gate publication on strict Harness replay verification.
      final verified = JsonlSessionStorage(tempFile, recoveredMetadata);
      final verifiedLog = await verified.getLog();
      if (verifiedLog.length != diagnostic.validMutationCount) {
        throw SessionError(
          SessionErrorCode.storage,
          'Verified copy replay count mismatch: expected '
          '${diagnostic.validMutationCount}, got ${verifiedLog.length}',
        );
      }

      await tempFile.rename(targetFile.path);
    } catch (_) {
      if (tempFile.existsSync()) {
        try {
          tempFile.deleteSync();
        } catch (_) {
          // Best-effort cleanup; preserve original failure.
        }
      }
      rethrow;
    }

    return AgentSessionRecoveredCopy(
      sourcePath: sourceFile.path,
      recoveredPath: targetFile.path,
      metadata: recoveredMetadata,
      diagnostic: diagnostic,
    );
  }

  static _SessionAnalysis _analyzeFile(File file) {
    if (!file.existsSync()) {
      return _SessionAnalysis(
        diagnostic: AgentSessionRecoveryDiagnostic(
          sourcePath: file.path,
          header: null,
          status: AgentSessionIntegrityStatus.unrecoverable,
          hadIncompleteCrashTail: false,
          validMutationCount: 0,
          skippedJunkLines: const [],
          blockingIssues: const [
            AgentSessionLineIssue(
              lineNumber: 1,
              reason: 'Session file does not exist',
              excerpt: '',
            ),
          ],
          previewName: null,
          previewMessageCount: 0,
          summaryMessage: 'Session file not found: ${file.path}',
        ),
        validRawMutationLines: const [],
      );
    }

    final scan = SessionJsonlLineStorage(file).scanCompleteLinesSync();
    final lines = scan.lines;
    if (lines.isEmpty) {
      return _SessionAnalysis(
        diagnostic: AgentSessionRecoveryDiagnostic(
          sourcePath: file.path,
          header: null,
          status: AgentSessionIntegrityStatus.unrecoverable,
          hadIncompleteCrashTail: scan.droppedIncompleteTail,
          validMutationCount: 0,
          skippedJunkLines: const [],
          blockingIssues: [
            const AgentSessionLineIssue(
              lineNumber: 1,
              reason: 'Missing session header',
              excerpt: '',
            ),
          ],
          previewName: null,
          previewMessageCount: 0,
          summaryMessage:
              'Session file is read-only and cannot be opened: line 1 is missing a valid header.',
        ),
        validRawMutationLines: const [],
      );
    }

    final SessionMetadata header;
    try {
      header = JsonlSessionStorage.validateHeaderLine(
        lines.first,
        path: file.path,
        lineNumber: 1,
      );
    } on SessionError catch (error) {
      return _SessionAnalysis(
        diagnostic: AgentSessionRecoveryDiagnostic(
          sourcePath: file.path,
          header: null,
          status: AgentSessionIntegrityStatus.unrecoverable,
          hadIncompleteCrashTail: scan.droppedIncompleteTail,
          validMutationCount: 0,
          skippedJunkLines: const [],
          blockingIssues: [
            AgentSessionLineIssue(
              lineNumber: 1,
              reason: error.message,
              excerpt: _excerpt(lines.first),
            ),
          ],
          previewName: null,
          previewMessageCount: 0,
          summaryMessage:
              'Session file is read-only and cannot be opened: invalid header on line 1.',
        ),
        validRawMutationLines: const [],
      );
    }

    final previewState = SessionState();
    final validRawLines = <String>[];
    final junkLines = <AgentSessionLineIssue>[];
    final blockingIssues = <AgentSessionLineIssue>[];
    var firstValidIndex = -1;
    var lastValidIndex = -1;
    var firstJunkIndex = -1;
    var lastJunkIndex = -1;

    for (var index = 1; index < lines.length; index++) {
      final lineNumber = index + 1;
      final rawLine = lines[index];
      final mutationIndex = index - 1;
      try {
        final mutation = JsonlSessionStorage.parseMutationLine(
          rawLine,
          path: file.path,
          lineNumber: lineNumber,
        );
        previewState.applyMutation(mutation);
        validRawLines.add(rawLine);
        if (firstValidIndex < 0) {
          firstValidIndex = mutationIndex;
        }
        lastValidIndex = mutationIndex;
      } on SessionError catch (error) {
        if (_isStructuredMutationEnvelope(rawLine)) {
          blockingIssues.add(
            AgentSessionLineIssue(
              lineNumber: lineNumber,
              reason: error.message,
              excerpt: _excerpt(rawLine),
            ),
          );
          break;
        }
        junkLines.add(
          AgentSessionLineIssue(
            lineNumber: lineNumber,
            reason: error.message,
            excerpt: _excerpt(rawLine),
          ),
        );
        if (firstJunkIndex < 0) {
          firstJunkIndex = mutationIndex;
        }
        lastJunkIndex = mutationIndex;
      }
    }

    if (blockingIssues.isEmpty && junkLines.isNotEmpty) {
      final strictlyBetweenValidSeqs =
          firstValidIndex >= 0 &&
          firstJunkIndex > firstValidIndex &&
          lastJunkIndex < lastValidIndex;
      if (!strictlyBetweenValidSeqs) {
        final issue = firstJunkIndex <= firstValidIndex
            ? junkLines.first
            : junkLines.last;
        blockingIssues.add(
          AgentSessionLineIssue(
            lineNumber: issue.lineNumber,
            reason:
                'Ambiguous leading or trailing corruption outside consecutive valid sequences',
            excerpt: issue.excerpt,
          ),
        );
      }
    }

    final AgentSessionIntegrityStatus status;
    final String summaryMessage;
    if (blockingIssues.isNotEmpty) {
      status = AgentSessionIntegrityStatus.unrecoverable;
      final first = blockingIssues.first;
      summaryMessage =
          'Session ${header.id} cannot be opened safely (line ${first.lineNumber}: '
          '${first.reason}). Original file preserved read-only.';
    } else if (junkLines.isNotEmpty) {
      status = AgentSessionIntegrityStatus.recoverableLegacyMiddleJunk;
      final lineList = junkLines.map((issue) => issue.lineNumber).join(', ');
      summaryMessage =
          'Legacy session ${header.id} contains ${junkLines.length} damaged '
          'middle line(s) (line $lineList) between ${validRawLines.length} '
          'consecutive valid records. Original file preserved read-only; '
          'save a verified copy to continue.';
    } else {
      status = AgentSessionIntegrityStatus.valid;
      summaryMessage = 'Session ${header.id} is valid (${validRawLines.length} records).';
    }

    return _SessionAnalysis(
      diagnostic: AgentSessionRecoveryDiagnostic(
        sourcePath: file.path,
        header: header,
        status: status,
        hadIncompleteCrashTail: scan.droppedIncompleteTail,
        validMutationCount: validRawLines.length,
        skippedJunkLines: List.unmodifiable(junkLines),
        blockingIssues: List.unmodifiable(blockingIssues),
        previewName: previewState.getName(),
        previewMessageCount: previewState.getStats().messageCount,
        summaryMessage: summaryMessage,
      ),
      validRawMutationLines: validRawLines,
    );
  }

  /// Returns true when [rawLine] parses as a JSON object carrying a mutation
  /// envelope (`op` or `seq`), meaning a failure represents an invalid/unknown
  /// mutation or real `seq` gap rather than unparseable legacy junk text.
  static bool _isStructuredMutationEnvelope(String rawLine) {
    try {
      final decoded = jsonDecode(rawLine);
      return decoded is Map<String, dynamic> &&
          (decoded.containsKey('op') || decoded.containsKey('seq'));
    } on FormatException {
      return false;
    }
  }

  static String _excerpt(String line) {
    final normalized = line.trim();
    if (normalized.length <= _maxExcerptLength) {
      return normalized;
    }
    return '${normalized.substring(0, _maxExcerptLength)}…';
  }

  static String _allocateRecoveredSessionId(
    JsonlSessionRepo repository,
    String sourceSessionId,
  ) {
    final stamp = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    var candidate = '$sourceSessionId-recovered-$stamp';
    var suffix = 1;
    while (sessionFileForId(repository, candidate).existsSync()) {
      candidate = '$sourceSessionId-recovered-$stamp-$suffix';
      suffix++;
    }
    return candidate;
  }

  static void _validateSessionId(String id) {
    if (id.trim().isEmpty ||
        id.contains('/') ||
        id.contains('\\') ||
        id.contains('..')) {
      throw SessionError(
        SessionErrorCode.invalidPayload,
        'Invalid recovered session id: $id',
      );
    }
  }
}

class _SessionAnalysis {
  const _SessionAnalysis({
    required this.diagnostic,
    required this.validRawMutationLines,
  });

  final AgentSessionRecoveryDiagnostic diagnostic;
  final List<String> validRawMutationLines;
}
