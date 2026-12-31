import 'dart:async';
import 'dart:convert';

import '../../abort_signal.dart';
import '../harness_types.dart';
import 'truncate.dart';


int utf8ByteLengthOf(String text) => utf8.encode(text).length;

String utf8DecodeAllowMalformed(List<int> bytes) =>
    utf8.decode(bytes, allowMalformed: true);

class ShellCaptureProgress {
  const ShellCaptureProgress({
    required this.output,
    required this.truncation,
    required this.fullOutputPath,
    required this.lastLineBytes,
    this.fullOutputError,
  });

  final String output;
  final TruncationResult truncation;
  final String? fullOutputPath;
  final int lastLineBytes;

  /// 全文临时文件写入失败的原因；失败后不再报告 [fullOutputPath]。
  final String? fullOutputError;
}

class ShellCaptureOptions {
  const ShellCaptureOptions({
    this.cwd,
    this.env,
    this.inheritEnv,
    this.timeout,
    this.abortSignal,
    this.onChunk,
    this.returnExecutionErrors,
  });

  final String? cwd;
  final Map<String, String>? env;
  final bool? inheritEnv;
  final int? timeout;
  final AbortSignal? abortSignal;
  final void Function(String chunk, ShellCaptureProgress Function() getProgress)?
  onChunk;

  /// shell 执行失败时携带已捕获输出返回，而不是失败 Result。
  final bool? returnExecutionErrors;
}

class ShellCaptureResult {
  const ShellCaptureResult({
    required this.output,
    required this.truncation,
    required this.fullOutputPath,
    required this.lastLineBytes,
    required this.exitCode,
    required this.cancelled,
    required this.truncated,
    this.executionError,
    this.fullOutputError,
  });

  final String output;
  final TruncationResult truncation;
  final String? fullOutputPath;
  final int lastLineBytes;
  final int? exitCode;
  final bool cancelled;
  final bool truncated;
  final ExecutionError? executionError;

  /// 输出被截断、但全文临时文件没能保存时的原因（对齐 Pi 1.10.0 #10585）。
  final String? fullOutputError;
}

ExecutionError _toExecutionError(Object error) {
  if (error is ExecutionError) {
    return error;
  }
  return ExecutionError(ExecutionErrorCode.unknown, error.toString());
}

String _failureText(Object error) => switch (error) {
  FileError(:final message) || ExecutionError(:final message) => message,
  _ => error.toString(),
};

/// 过滤二进制控制字符（保留 \t \n \r）。
String sanitizeBinaryOutput(String str) {
  final buffer = StringBuffer();
  for (final rune in str.runes) {
    if (rune == 0x09 || rune == 0x0a || rune == 0x0d) {
      buffer.writeCharCode(rune);
      continue;
    }
    if (rune <= 0x1f) {
      continue;
    }
    if (rune >= 0xfff9 && rune <= 0xfffb) {
      continue;
    }
    buffer.writeCharCode(rune);
  }
  return buffer.toString();
}

/// 执行 shell 命令并捕获尾部截断的输出。
Future<HarnessResult<ShellCaptureResult, ExecutionError>>
executeShellWithCapture(
  ExecutionEnv env,
  String command, [
  ShellCaptureOptions? options,
]) async {
  var tailOutput = '';
  var tailStartsAtLineBoundary = true;
  const maxOutputBytes = defaultMaxBytes * 2;

  var totalBytes = 0;
  var completedLines = 0;
  var hasOpenLine = false;
  var currentLineBytes = 0;
  String? fullOutputPath;
  String? fullOutputError;
  var fullOutputRequested = false;
  var acceptingOutput = true;
  var writeChain = Future<HarnessResult<void, ExecutionError>>.value(
    ok(null),
  );
  ExecutionError? captureError;

  // 全文文件写失败不让命令失败：放弃该文件并记下原因，残缺文件会被当成
  // 完整输出，所以删掉（对齐 Pi 1.10.0 #10585）。
  Future<HarnessResult<void, ExecutionError>> failFullOutput(
    Object error,
  ) async {
    fullOutputError ??= _failureText(error);
    final path = fullOutputPath;
    fullOutputPath = null;
    if (path != null) {
      await env.remove(path, force: true);
    }
    return err(_toExecutionError(error));
  }

  void appendFullOutput(String text) {
    if (!fullOutputRequested ||
        captureError != null ||
        fullOutputError != null) {
      return;
    }
    writeChain = writeChain.then((previous) async {
      if (previous is HarnessErr) {
        return previous;
      }
      if (fullOutputPath == null) {
        return failFullOutput(
          ExecutionError(
            ExecutionErrorCode.unknown,
            'Full output path was not created',
          ),
        );
      }
      final appendResult = await env.appendFile(fullOutputPath!, text);
      return appendResult is HarnessOk
          ? ok(null)
          : failFullOutput(appendResult.errorOrNull!);
    });
  }

  void ensureFullOutputFile(String initialContent) {
    if (fullOutputRequested || captureError != null) {
      return;
    }
    fullOutputRequested = true;
    writeChain = writeChain.then((previous) async {
      if (previous is HarnessErr) {
        return previous;
      }
      final tempFile = await env.createTempFile(
        prefix: 'bash-',
        suffix: '.log',
      );
      final path = tempFile.valueOrNull;
      if (path == null) {
        return failFullOutput(tempFile.errorOrNull!);
      }
      fullOutputPath = path;
      final appendResult = await env.appendFile(path, initialContent);
      return appendResult is HarnessOk
          ? ok(null)
          : failFullOutput(appendResult.errorOrNull!);
    });
  }

  String getSnapshotText() {
    if (tailStartsAtLineBoundary) {
      return tailOutput;
    }
    final firstNewline = tailOutput.indexOf('\n');
    return firstNewline == -1 ? tailOutput : tailOutput.substring(firstNewline + 1);
  }

  ShellCaptureProgress createProgress() {
    // 裁剪首条不完整行后若只剩空白（整个滚动尾部是单条超长行的末尾，其后
    // 可能还有空行），保留 tailOutput 本身 (#12092、#12350)。
    final clipped = getSnapshotText();
    final snapshotText = clipped.trim().isEmpty ? tailOutput : clipped;
    final tailTruncation = truncateTail(snapshotText);
    final totalLines = completedLines + (hasOpenLine ? 1 : 0);
    final truncated = totalLines > defaultMaxLines || totalBytes > defaultMaxBytes;
    final truncation = TruncationResult(
      content: tailTruncation.content,
      truncated: truncated,
      truncatedBy: truncated
          ? (tailTruncation.truncatedBy ??
                (totalBytes > defaultMaxBytes
                    ? TruncatedBy.bytes
                    : TruncatedBy.lines))
          : null,
      totalLines: totalLines,
      totalBytes: totalBytes,
      outputLines: tailTruncation.outputLines,
      outputBytes: tailTruncation.outputBytes,
      lastLinePartial: tailTruncation.lastLinePartial,
      firstLineExceedsLimit: tailTruncation.firstLineExceedsLimit,
      maxLines: tailTruncation.maxLines,
      maxBytes: tailTruncation.maxBytes,
    );
    return ShellCaptureProgress(
      output: truncated ? truncation.content : tailOutput,
      truncation: truncation,
      fullOutputPath: fullOutputPath,
      lastLineBytes: currentLineBytes,
      fullOutputError: fullOutputError,
    );
  }

  void onChunk(String chunk) {
    if (!acceptingOutput) {
      return;
    }
    try {
      final text = sanitizeBinaryOutput(chunk).replaceAll('\r', '');
      final textBytes = utf8ByteLengthOf(text);
      totalBytes += textBytes;
      final newlineCount = '\n'.allMatches(text).length;
      completedLines += newlineCount;
      final lastNewline = text.lastIndexOf('\n');
      if (lastNewline >= 0) {
        final trailingText = text.substring(lastNewline + 1);
        currentLineBytes = utf8ByteLengthOf(trailingText);
        hasOpenLine = trailingText.isNotEmpty;
      } else if (text.isNotEmpty) {
        currentLineBytes += textBytes;
        hasOpenLine = true;
      }

      tailOutput += text;
      final totalLines = completedLines + (hasOpenLine ? 1 : 0);
      if ((totalBytes > defaultMaxBytes || totalLines > defaultMaxLines) &&
          !fullOutputRequested) {
        ensureFullOutputFile(tailOutput);
      } else if (fullOutputRequested) {
        appendFullOutput(text);
      }
      final trimmed = _trimToLastUtf8Bytes(
        tailOutput,
        maxOutputBytes,
        tailStartsAtLineBoundary,
      );
      tailOutput = trimmed.text;
      tailStartsAtLineBoundary = trimmed.startsAtLineBoundary;
      options?.onChunk?.call(text, createProgress);
    } catch (error) {
      captureError = _toExecutionError(error);
    }
  }

  try {
    final result = await env.exec(
      command,
      ShellExecOptions(
        cwd: options?.cwd,
        env: options?.env,
        inheritEnv: options?.inheritEnv ?? true,
        timeout: options?.timeout,
        abortSignal: options?.abortSignal,
        onStdout: onChunk,
        onStderr: onChunk,
      ),
    );
    acceptingOutput = false;
    var progress = createProgress();
    if (progress.truncation.truncated && !fullOutputRequested) {
      ensureFullOutputFile(tailOutput);
    }
    // 全文文件写失败已记入 fullOutputError，命令结果照常返回。
    await writeChain;
    if (captureError != null) {
      return err(captureError!);
    }
    progress = createProgress();

    final value = result.valueOrNull;
    if (value == null) {
      final error = result.errorOrNull!;
      if (error.code == ExecutionErrorCode.aborted ||
          options?.abortSignal?.aborted == true) {
        return ok(
          ShellCaptureResult(
            output: progress.output,
            truncation: progress.truncation,
            fullOutputPath: progress.fullOutputPath,
            lastLineBytes: progress.lastLineBytes,
            exitCode: null,
            cancelled: true,
            truncated: progress.truncation.truncated,
            fullOutputError: progress.fullOutputError,
          ),
        );
      }
      if (options?.returnExecutionErrors == true) {
        return ok(
          ShellCaptureResult(
            output: progress.output,
            truncation: progress.truncation,
            fullOutputPath: progress.fullOutputPath,
            lastLineBytes: progress.lastLineBytes,
            exitCode: null,
            cancelled: false,
            truncated: progress.truncation.truncated,
            executionError: error,
            fullOutputError: progress.fullOutputError,
          ),
        );
      }
      return err(error);
    }
    final cancelled = options?.abortSignal?.aborted ?? false;
    return ok(
      ShellCaptureResult(
        output: progress.output,
        truncation: progress.truncation,
        fullOutputPath: progress.fullOutputPath,
        lastLineBytes: progress.lastLineBytes,
        exitCode: cancelled ? null : value.exitCode,
        cancelled: cancelled,
        truncated: progress.truncation.truncated,
        fullOutputError: progress.fullOutputError,
      ),
    );
  } catch (error) {
    acceptingOutput = false;
    return err(_toExecutionError(error));
  }
}

({String text, bool startsAtLineBoundary}) _trimToLastUtf8Bytes(
  String text,
  int maxBytes,
  bool currentStartsAtLineBoundary,
) {
  final bytes = utf8.encode(text);
  if (bytes.length <= maxBytes) {
    return (text: text, startsAtLineBoundary: currentStartsAtLineBoundary);
  }
  var start = bytes.length - maxBytes;
  while (start < bytes.length && (bytes[start] & 0xc0) == 0x80) {
    start++;
  }
  final startsAtLineBoundary = start == 0
      ? currentStartsAtLineBoundary
      : bytes[start - 1] == 0x0a;
  return (
    text: utf8DecodeAllowMalformed(bytes.sublist(start)),
    startsAtLineBoundary: startsAtLineBoundary,
  );
}
