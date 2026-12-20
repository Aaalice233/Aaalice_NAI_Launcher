import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:nai_png_codec/nai_png_codec.dart';

import '../../../core/utils/exif_container.dart';
import '../../../core/utils/portable_logger.dart';
import 'exif_metadata_extractor.dart';
import 'image_metadata_container_codec.dart';
import 'metadata_error_summary.dart';
import 'metadata_file_repository.dart';
import 'metadata_parse_result.dart';
import 'metadata_text_decoder.dart';

/// Coordinates container decoding, text interpretation, files and stats.
class ImageMetadataParserService {
  ImageMetadataParserService({
    MetadataTextDecoder? textDecoder,
    MetadataFileRepository? fileRepository,
  }) : _textDecoder = textDecoder ?? MetadataTextDecoder(),
       _fileRepository = fileRepository ?? const MetadataFileRepository();

  static const String _tag = 'UnifiedMetadataParser';
  static const String _pngExifParser = 'PNG EXIF';
  static const String _webpExifParser = 'WebP EXIF';
  static const String _jpegExifParser = 'JPEG EXIF';
  static const String _stealthParser = 'NovelAI stealth_pngcomp';
  static const int _maxSingleMetadataChunkBytes = 32 * 1024 * 1024;
  static const int _maxStealthDecodePixels = 0x1000000;
  static const List<int> _stealthMagicBytes = <int>[
    0x73, 0x74, 0x65, 0x61, 0x6C, 0x74, 0x68, 0x5F, // stealth_
    0x70, 0x6E, 0x67, 0x63, 0x6F, 0x6D, 0x70, // pngcomp
  ];

  final MetadataTextDecoder _textDecoder;
  final MetadataFileRepository _fileRepository;
  final ParseStatistics statistics = ParseStatistics();

  MetadataParseResult parseFromFile(
    String filePath, {
    int? maxBytes,
    bool useGradualRead = true,
    bool rethrowFileSystemErrors = false,
  }) {
    final stopwatch = Stopwatch()..start();
    statistics.totalAttempts++;
    try {
      if (maxBytes == null && useGradualRead) {
        final pngResult = _tryParsePngFileByChunkSeek(filePath, stopwatch);
        if (pngResult != null) {
          _updateStatistics(pngResult, stopwatch.elapsed);
          return pngResult;
        }
      }

      final file = File(filePath);
      if (!file.existsSync()) {
        if (rethrowFileSystemErrors) {
          throw PathNotFoundException(
            filePath,
            const OSError('No such file or directory', 2),
          );
        }
        return MetadataParseResult.failed(
          const [],
          'File not found: $filePath',
          parseTime: stopwatch.elapsed,
        );
      }
      final fileSize = file.lengthSync();
      if (fileSize < 8) {
        return MetadataParseResult.failed(
          const [],
          'File too small: $fileSize bytes',
          parseTime: stopwatch.elapsed,
        );
      }

      final result = _fileRepository.parse(
        filePath,
        maxBytes: maxBytes,
        useGradualRead: useGradualRead,
        statistics: statistics,
        parseBytes: (bytes, path) =>
            parseFromImage(bytes, filePathForLog: path),
      );
      _updateStatistics(result, stopwatch.elapsed);
      return result;
    } on PathNotFoundException {
      if (rethrowFileSystemErrors) rethrow;
      return MetadataParseResult.failed(
        const [],
        'File not found: $filePath',
        parseTime: stopwatch.elapsed,
      );
    } on FileSystemException catch (error) {
      if (rethrowFileSystemErrors) rethrow;
      return MetadataParseResult.failed(
        const [],
        'File system error: ${error.message}',
        parseTime: stopwatch.elapsed,
      );
    } catch (error, stackTrace) {
      final summary = metadataErrorSummary(error);
      PortableLogger.e('Unexpected error: $summary', null, stackTrace, _tag);
      return MetadataParseResult.failed(
        const [],
        'Unexpected error: $summary',
        parseTime: stopwatch.elapsed,
      );
    }
  }

  MetadataParseResult parseFromImage(
    Uint8List bytes, {
    String? filePathForLog,
  }) {
    if (ImageMetadataContainerCodec.isPngHeader(bytes)) {
      return parseFromPng(bytes, filePathForLog: filePathForLog);
    }
    if (ExifContainer.isWebp(bytes)) {
      return parseFromWebp(bytes, filePathForLog: filePathForLog);
    }
    if (ExifContainer.isJpeg(bytes)) {
      return parseFromJpeg(bytes, filePathForLog: filePathForLog);
    }

    final stopwatch = Stopwatch()..start();
    statistics.totalAttempts++;
    final fileInfo = filePathForLog != null ? 'file=$filePathForLog, ' : '';
    final result = MetadataParseResult.failed(
      const [],
      'Unsupported image container, ${fileInfo}bytes length=${bytes.length}',
      parseTime: stopwatch.elapsed,
      bytesRead: bytes.length,
      prefixVerdict: MetadataPrefixVerdict.conclusive,
    );
    _updateStatistics(result, stopwatch.elapsed);
    return result;
  }

  MetadataParseResult parseFromPng(Uint8List bytes, {String? filePathForLog}) {
    final stopwatch = Stopwatch()..start();
    statistics.totalAttempts++;
    final result = _parsePng(
      bytes,
      stopwatch,
      filePathForLog: filePathForLog,
      includeStealth: true,
    )!;
    _updateStatistics(result, stopwatch.elapsed);
    return result;
  }

  /// Containers whose [parseFromImage] result already settles the stealth
  /// payload, so callers need no separate pixel decode for them. JPEG has no
  /// alpha channel and therefore never carries one.
  static bool readsStealthPayload(Uint8List bytes) =>
      ImageMetadataContainerCodec.isPngHeader(bytes) ||
      ExifContainer.isWebp(bytes) ||
      ExifContainer.isJpeg(bytes);

  /// Returns the same result as [parseFromImage] without any pixel decode, or
  /// null when that result depends on the stealth payload in the pixels.
  MetadataParseResult? parseFromImageWithoutPixelDecode(Uint8List bytes) {
    if (ImageMetadataContainerCodec.isPngHeader(bytes)) {
      return parseFromPngWithoutPixelDecode(bytes);
    }
    if (ExifContainer.isWebp(bytes)) {
      return _parseFromWebpWithoutPixelDecode(bytes);
    }
    return parseFromImage(bytes);
  }

  /// PNG-only counterpart of [parseFromImageWithoutPixelDecode].
  MetadataParseResult? parseFromPngWithoutPixelDecode(Uint8List bytes) {
    final stopwatch = Stopwatch()..start();
    return _recordDeferrable(
      _parsePng(bytes, stopwatch, includeStealth: false),
      stopwatch,
    );
  }

  MetadataParseResult? _parseFromWebpWithoutPixelDecode(Uint8List bytes) {
    final stopwatch = Stopwatch()..start();
    return _recordDeferrable(
      _parseWebp(bytes, stopwatch, includeStealth: false),
      stopwatch,
    );
  }

  /// A deferred (null) result is recorded later by the full parse instead.
  MetadataParseResult? _recordDeferrable(
    MetadataParseResult? result,
    Stopwatch stopwatch,
  ) {
    if (result != null) {
      statistics.totalAttempts++;
      _updateStatistics(result, stopwatch.elapsed);
    }
    return result;
  }

  /// Text chunks, then the eXIf UserComment, then the stealth payload. Text
  /// chunks without generation data do not stop the search, and neither chunk
  /// source needs the image structure to be complete; the pixels do.
  MetadataParseResult? _parsePng(
    Uint8List bytes,
    Stopwatch stopwatch, {
    String? filePathForLog,
    required bool includeStealth,
  }) {
    final fileInfo = filePathForLog != null ? 'file=$filePathForLog, ' : '';
    return _guarded(
      'PNG',
      bytes,
      stopwatch,
      filePathForLog: filePathForLog,
      parse: () {
        if (!ImageMetadataContainerCodec.isPngHeader(bytes)) {
          return MetadataParseResult.failed(
            const [],
            'Not a valid PNG file header, ${fileInfo}bytes length=${bytes.length}',
            parseTime: stopwatch.elapsed,
            bytesRead: bytes.length,
          );
        }

        final structure = _inspectPngBytes(bytes);
        final text = _parseTextData(
          ImageMetadataContainerCodec.extractPngTextData(
            bytes,
            decoderTextData: const {},
          ),
        );
        if (text.success) return text;
        final exif = _parseExif(
          ExifMetadataExtractor.fromPng(bytes),
          bytes,
          stopwatch,
          parser: _pngExifParser,
          container: 'PNG',
          incompleteVerdict: MetadataPrefixVerdict.needsMoreBytes,
        );
        if (exif.success) return exif;
        final triedParsers = [...text.triedParsers, ...exif.triedParsers];
        // The text diagnosis stays: callers tell a damaged Comment from none by it
        if (!structure.isCompleteContainer) {
          return MetadataParseResult.failed(
            triedParsers,
            text.errorMessage!,
            parseTime: stopwatch.elapsed,
            bytesRead: bytes.length,
            // Every chunk before the image data has been read by now; what is
            // left lives after it or in the pixels
            prefixVerdict: structure.hasIdat
                ? MetadataPrefixVerdict.needsCompleteFile
                : MetadataPrefixVerdict.needsMoreBytes,
          );
        }
        if (!structure.canCarryStealthAlpha) {
          return MetadataParseResult.failed(
            triedParsers,
            text.errorMessage!,
            parseTime: stopwatch.elapsed,
            bytesRead: bytes.length,
            prefixVerdict: MetadataPrefixVerdict.conclusive,
          );
        }
        if (!includeStealth) return null;
        return _preferStealth(
          bytes,
          stopwatch,
          fallback: MetadataParseResult.failed(
            triedParsers,
            text.errorMessage!,
            parseTime: stopwatch.elapsed,
            bytesRead: bytes.length,
          ),
        );
      },
    );
  }

  /// Seeks over PNG `IDAT` and non-metadata chunks via [RandomAccessFile] so
  /// pre- and post-`IDAT` text/EXIF chunks and opaque PNGs never pull multi-MB
  /// pixel streams into memory. Falls back to reading the complete file only
  /// when chunks yield no metadata AND pixel alpha (RGBA / GA / `tRNS`) may
  /// carry a NovelAI stealth payload.
  MetadataParseResult? _tryParsePngFileByChunkSeek(
    String filePath,
    Stopwatch stopwatch,
  ) {
    final raf = File(filePath).openSync();
    try {
      final fileSize = raf.lengthSync();
      if (fileSize < 8) {
        return null;
      }

      final signature = _readExactSync(raf, 8);
      if (signature.length < 8 ||
          !ImageMetadataContainerCodec.isPngHeader(signature)) {
        return null;
      }

      statistics.gradualReadAttempts++;

      final synthetic = BytesBuilder(copy: false)..add(signature);
      final headerBuf = Uint8List(8);
      final headerView = ByteData.sublistView(headerBuf);
      var offset = 8;
      var bytesRead = 8;
      var hasValidIhdr = false;
      int? colorType;
      var hasIdat = false;
      var hasTrns = false;
      var reachedEnd = false;

      while (offset + 8 <= fileSize) {
        final headerRead = _readIntoExactSync(raf, headerBuf);
        bytesRead += headerRead;
        if (headerRead < 8) break;

        final chunkLength = headerView.getUint32(0);
        final nextOffset = offset + 12 + chunkLength;
        final isIdat = _matchesChunkType(headerBuf, 4, 0x49, 0x44, 0x41, 0x54);
        if (isIdat) hasIdat = true;

        if (nextOffset > fileSize) break;

        final isIhdr = _matchesChunkType(headerBuf, 4, 0x49, 0x48, 0x44, 0x52);
        final isTrns = _matchesChunkType(headerBuf, 4, 0x74, 0x52, 0x4E, 0x53);
        final isIend = _matchesChunkType(headerBuf, 4, 0x49, 0x45, 0x4E, 0x44);
        final isMetadataChunk =
            _matchesChunkType(headerBuf, 4, 0x74, 0x45, 0x58, 0x74) || // tEXt
            _matchesChunkType(headerBuf, 4, 0x69, 0x54, 0x58, 0x74) || // iTXt
            _matchesChunkType(headerBuf, 4, 0x7A, 0x54, 0x58, 0x74) || // zTXt
            _matchesChunkType(headerBuf, 4, 0x65, 0x58, 0x49, 0x66); // eXIf

        if (isIhdr && offset == 8 && chunkLength == 13) {
          final payloadAndCrc = _readExactSync(raf, chunkLength + 4);
          bytesRead += payloadAndCrc.length;
          if (payloadAndCrc.length < chunkLength + 4) break;
          if (_isValidIhdrPayload(payloadAndCrc, 0, chunkLength)) {
            hasValidIhdr = true;
            colorType = payloadAndCrc[9];
          }
          synthetic
            ..add(Uint8List.fromList(headerBuf))
            ..add(payloadAndCrc);
        } else if (isMetadataChunk &&
            chunkLength <= _maxSingleMetadataChunkBytes) {
          final payloadAndCrc = _readExactSync(raf, chunkLength + 4);
          bytesRead += payloadAndCrc.length;
          if (payloadAndCrc.length < chunkLength + 4) break;
          synthetic
            ..add(Uint8List.fromList(headerBuf))
            ..add(payloadAndCrc);
        } else if (isIend) {
          final tailLen = chunkLength == 0 ? 4 : 0;
          if (tailLen > 0) {
            final crcBytes = _readExactSync(raf, 4);
            bytesRead += crcBytes.length;
            if (crcBytes.length < 4) break;
            synthetic
              ..add(Uint8List.fromList(headerBuf))
              ..add(crcBytes);
            reachedEnd = true;
          }
          offset = nextOffset;
          break;
        } else {
          if (isTrns) hasTrns = true;
          raf.setPositionSync(nextOffset);
        }

        offset = nextOffset;
      }

      final metadataOnlyBytes = synthetic.takeBytes();
      final structure = _PngStructureInfo(
        hasValidIhdr: hasValidIhdr,
        colorType: colorType,
        hasIdat: hasIdat,
        hasTrns: hasTrns,
        reachedEnd: reachedEnd,
      );

      return _guarded(
        'PNG',
        metadataOnlyBytes,
        stopwatch,
        filePathForLog: filePath,
        reportedBytesRead: bytesRead,
        parse: () {
          final text = _parseTextData(
            ImageMetadataContainerCodec.extractPngTextData(
              metadataOnlyBytes,
              decoderTextData: const {},
            ),
          );
          if (text.success) {
            statistics.gradualReadSuccesses++;
            return _withBytesRead(text, bytesRead, stopwatch.elapsed);
          }

          final exif = _parseExif(
            ExifMetadataExtractor.fromPng(metadataOnlyBytes),
            metadataOnlyBytes,
            stopwatch,
            parser: _pngExifParser,
            container: 'PNG',
            incompleteVerdict: MetadataPrefixVerdict.needsMoreBytes,
            reportedBytesRead: bytesRead,
          );
          if (exif.success) {
            statistics.gradualReadSuccesses++;
            return exif;
          }

          final triedParsers = [...text.triedParsers, ...exif.triedParsers];
          if (!structure.isCompleteContainer) {
            return MetadataParseResult.failed(
              triedParsers,
              text.errorMessage!,
              parseTime: stopwatch.elapsed,
              bytesRead: bytesRead,
              prefixVerdict: structure.hasIdat
                  ? MetadataPrefixVerdict.needsCompleteFile
                  : MetadataPrefixVerdict.needsMoreBytes,
            );
          }

          if (!structure.canCarryStealthAlpha) {
            return MetadataParseResult.failed(
              triedParsers,
              text.errorMessage!,
              parseTime: stopwatch.elapsed,
              bytesRead: bytesRead,
              prefixVerdict: MetadataPrefixVerdict.conclusive,
            );
          }

          // Only transparent PNGs (RGBA, grayscale+alpha, or `tRNS`) can hold
          // a stealth alpha payload; read the complete file now for fallback.
          raf.setPositionSync(0);
          final fullBytes = _readExactSync(raf, fileSize);
          return _preferStealth(
            fullBytes,
            stopwatch,
            fallback: MetadataParseResult.failed(
              triedParsers,
              text.errorMessage!,
              parseTime: stopwatch.elapsed,
              bytesRead: fullBytes.length,
            ),
          );
        },
      );
    } finally {
      raf.closeSync();
    }
  }

  static _PngStructureInfo _inspectPngBytes(Uint8List bytes) {
    final view = ByteData.sublistView(bytes);
    var offset = 8;
    var hasValidIhdr = false;
    int? colorType;
    var hasIdat = false;
    var hasTrns = false;
    var reachedEnd = false;

    while (offset + 8 <= bytes.length) {
      final chunkLength = view.getUint32(offset);
      final isIdat = _matchesChunkType(bytes, offset + 4, 0x49, 0x44, 0x41, 0x54);
      if (isIdat) hasIdat = true;

      final nextOffset = offset + 12 + chunkLength;
      if (nextOffset > bytes.length) break;

      if (offset == 8 &&
          _matchesChunkType(bytes, offset + 4, 0x49, 0x48, 0x44, 0x52) &&
          _isValidIhdrPayload(bytes, offset + 8, chunkLength)) {
        hasValidIhdr = true;
        colorType = bytes[offset + 8 + 9];
      } else if (_matchesChunkType(bytes, offset + 4, 0x74, 0x52, 0x4E, 0x53)) {
        hasTrns = true;
      } else if (_matchesChunkType(bytes, offset + 4, 0x49, 0x45, 0x4E, 0x44)) {
        if (chunkLength == 0) reachedEnd = true;
        break;
      }

      offset = nextOffset;
    }

    return _PngStructureInfo(
      hasValidIhdr: hasValidIhdr,
      colorType: colorType,
      hasIdat: hasIdat,
      hasTrns: hasTrns,
      reachedEnd: reachedEnd,
    );
  }

  static bool _matchesChunkType(
    Uint8List bytes,
    int offset,
    int b0,
    int b1,
    int b2,
    int b3,
  ) =>
      bytes[offset] == b0 &&
      bytes[offset + 1] == b1 &&
      bytes[offset + 2] == b2 &&
      bytes[offset + 3] == b3;

  static bool _isValidIhdrPayload(Uint8List bytes, int offset, int length) {
    if (length != 13 || offset + 13 > bytes.length) return false;
    final view = ByteData.sublistView(bytes, offset, offset + 13);
    final width = view.getUint32(0);
    final height = view.getUint32(4);
    if (width <= 0 || height <= 0) return false;
    final bitDepth = bytes[offset + 8];
    final colorType = bytes[offset + 9];
    final compression = bytes[offset + 10];
    final filter = bytes[offset + 11];
    final interlace = bytes[offset + 12];
    if (compression != 0 || filter != 0 || (interlace != 0 && interlace != 1)) {
      return false;
    }
    return switch (colorType) {
      0 => bitDepth == 1 || bitDepth == 2 || bitDepth == 4 || bitDepth == 8 || bitDepth == 16,
      2 => bitDepth == 8 || bitDepth == 16,
      3 => bitDepth == 1 || bitDepth == 2 || bitDepth == 4 || bitDepth == 8,
      4 => bitDepth == 8 || bitDepth == 16,
      6 => bitDepth == 8 || bitDepth == 16,
      _ => false,
    };
  }

  static int _readIntoExactSync(RandomAccessFile raf, Uint8List target) {
    var total = 0;
    while (total < target.length) {
      final read = raf.readIntoSync(target, total, target.length);
      if (read <= 0) break;
      total += read;
    }
    return total;
  }

  static Uint8List _readExactSync(RandomAccessFile raf, int length) {
    if (length <= 0) return Uint8List(0);
    final buffer = Uint8List(length);
    final read = _readIntoExactSync(raf, buffer);
    return read == length ? buffer : Uint8List.sublistView(buffer, 0, read);
  }

  static MetadataParseResult _withBytesRead(
    MetadataParseResult result,
    int bytesRead,
    Duration parseTime,
  ) {
    if (!result.success || result.metadata == null) {
      return MetadataParseResult.failed(
        result.triedParsers,
        result.errorMessage ?? 'Metadata parse failed',
        parseTime: parseTime,
        bytesRead: bytesRead,
        prefixVerdict: result.prefixVerdict,
      );
    }
    return MetadataParseResult.success(
      result.metadata!,
      result.sourceFormat ?? '',
      result.rawData ?? '',
      result.triedParsers,
      parseTime: parseTime,
      bytesRead: bytesRead,
    );
  }

  MetadataParseResult parseFromWebp(Uint8List bytes, {String? filePathForLog}) {
    final stopwatch = Stopwatch()..start();
    statistics.totalAttempts++;
    final result = _parseWebp(
      bytes,
      stopwatch,
      filePathForLog: filePathForLog,
      includeStealth: true,
    )!;
    _updateStatistics(result, stopwatch.elapsed);
    return result;
  }

  /// Follows NovelAI's web reader: EXIF UserComment first, then the stealth
  /// payload. A damaged container stops before the pixel decode.
  MetadataParseResult? _parseWebp(
    Uint8List bytes,
    Stopwatch stopwatch, {
    String? filePathForLog,
    required bool includeStealth,
  }) => _guarded(
    'WebP',
    bytes,
    stopwatch,
    filePathForLog: filePathForLog,
    triedParsers: const [_webpExifParser],
    parse: () {
      final extraction = ExifMetadataExtractor.fromWebp(bytes);
      final result = _parseExif(
        extraction,
        bytes,
        stopwatch,
        parser: _webpExifParser,
        container: 'WebP',
        // The EXIF chunk sits at the end and the stealth payload needs every
        // pixel, so no shorter prefix of a truncated container can answer
        incompleteVerdict: MetadataPrefixVerdict.needsCompleteFile,
      );
      if (result.success || extraction.containerDamaged) return result;
      if (!includeStealth) return null;
      return _preferStealth(bytes, stopwatch, fallback: result);
    },
  );

  MetadataParseResult parseFromJpeg(Uint8List bytes, {String? filePathForLog}) {
    final stopwatch = Stopwatch()..start();
    statistics.totalAttempts++;
    final result = _guarded(
      'JPEG',
      bytes,
      stopwatch,
      filePathForLog: filePathForLog,
      triedParsers: const [_jpegExifParser],
      // Without an alpha channel the web reader's stealth step always fails,
      // so the EXIF answer is final and needs no pixel decode.
      parse: () => _parseExif(
        ExifMetadataExtractor.fromJpeg(bytes),
        bytes,
        stopwatch,
        parser: _jpegExifParser,
        container: 'JPEG',
        incompleteVerdict: MetadataPrefixVerdict.needsMoreBytes,
      ),
    )!;
    _updateStatistics(result, stopwatch.elapsed);
    return result;
  }

  /// [incompleteVerdict] is how a gradual reader should go on when the bytes
  /// end before every place [container] may keep EXIF.
  MetadataParseResult _parseExif(
    ExifMetadataExtraction extraction,
    Uint8List bytes,
    Stopwatch stopwatch, {
    required String parser,
    required String container,
    required MetadataPrefixVerdict incompleteVerdict,
    int? reportedBytesRead,
  }) {
    final effectiveBytesRead = reportedBytesRead ?? bytes.length;
    final prefixVerdict = extraction.complete
        ? MetadataPrefixVerdict.conclusive
        : incompleteVerdict;
    if (extraction.errorMessage != null || !extraction.hasMetadata) {
      return MetadataParseResult.failed(
        [parser],
        extraction.errorMessage ??
            'No EXIF UserComment metadata found in $container',
        parseTime: stopwatch.elapsed,
        bytesRead: effectiveBytesRead,
        prefixVerdict: prefixVerdict,
      );
    }

    final parsed = _parseTextData(extraction.textData);
    return parsed.success && parsed.metadata != null
        ? MetadataParseResult.success(
            parsed.metadata!,
            '${parsed.sourceFormat} $parser',
            extraction.textData['Comment']!,
            [parser, ...parsed.triedParsers],
            parseTime: stopwatch.elapsed,
            bytesRead: effectiveBytesRead,
          )
        : MetadataParseResult.failed(
            [parser, ...parsed.triedParsers],
            parsed.errorMessage ?? 'Invalid $container EXIF metadata',
            parseTime: stopwatch.elapsed,
            bytesRead: effectiveBytesRead,
            prefixVerdict: prefixVerdict,
          );
  }

  /// Turns an unexpected throw while reading [container] into a failed result.
  MetadataParseResult? _guarded(
    String container,
    Uint8List bytes,
    Stopwatch stopwatch, {
    String? filePathForLog,
    List<String> triedParsers = const [],
    int? reportedBytesRead,
    required MetadataParseResult? Function() parse,
  }) {
    final effectiveBytesRead = reportedBytesRead ?? bytes.length;
    try {
      return parse();
    } catch (error, stackTrace) {
      final fileInfo = filePathForLog != null ? 'file=$filePathForLog, ' : '';
      final summary = metadataErrorSummary(error);
      final message =
          'Error parsing metadata from $container (${fileInfo}bytes=$effectiveBytesRead): $summary';
      PortableLogger.e(message, null, stackTrace, _tag);
      return MetadataParseResult.failed(
        triedParsers,
        message,
        parseTime: stopwatch.elapsed,
        bytesRead: effectiveBytesRead,
      );
    }
  }

  MetadataParseResult parseFromTextData(Map<String, String> textData) {
    final result = _parseTextData(textData);
    _updateStatistics(result, result.parseTime ?? Duration.zero);
    return result;
  }

  MetadataParseResult _parseTextData(Map<String, String> textData) {
    final result = _textDecoder.decode(textData, statistics: statistics);
    for (final parserName in result.triedParsers) {
      if (parserName == result.sourceFormat) {
        statistics.parserSuccessCounts[parserName] =
            (statistics.parserSuccessCounts[parserName] ?? 0) + 1;
      }
    }
    return result;
  }

  MetadataParseResult parseStealthFromImageBytes(Uint8List bytes) {
    final stopwatch = Stopwatch()..start();
    statistics.totalAttempts++;
    final result = _parseStealth(bytes, stopwatch);
    _updateStatistics(result, stopwatch.elapsed);
    return result;
  }

  /// The stealth result when it yields metadata, otherwise [fallback] so the
  /// container-level diagnosis is what callers see.
  MetadataParseResult _preferStealth(
    Uint8List bytes,
    Stopwatch stopwatch, {
    required MetadataParseResult fallback,
  }) {
    final stealth = _parseStealth(
      bytes,
      stopwatch,
      precedingParsers: fallback.triedParsers,
    );
    return stealth.success ? stealth : fallback;
  }

  MetadataParseResult _parseStealth(
    Uint8List bytes,
    Stopwatch stopwatch, {
    List<String> precedingParsers = const [],
  }) {
    final stealthText = _extractStealthMetadataText(bytes);
    if (stealthText == null) {
      return MetadataParseResult.failed(
        [...precedingParsers, _stealthParser],
        'No NovelAI stealth_pngcomp metadata found',
        parseTime: stopwatch.elapsed,
        bytesRead: bytes.length,
      );
    }

    final parsed = _parseTextData({'Comment': stealthText});
    final triedParsers = [
      ...precedingParsers,
      ...parsed.triedParsers,
      _stealthParser,
    ];
    if (!parsed.success || parsed.metadata == null) {
      return MetadataParseResult.failed(
        triedParsers,
        parsed.errorMessage ?? 'Failed to parse NovelAI stealth metadata',
        parseTime: stopwatch.elapsed,
        bytesRead: bytes.length,
      );
    }
    return MetadataParseResult.success(
      parsed.metadata!,
      _stealthParser,
      stealthText,
      triedParsers,
      parseTime: stopwatch.elapsed,
      bytesRead: bytes.length,
    );
  }

  void resetStatistics() => statistics.reset();

  /// Single-consumer native `libspng` RGBA8 decode pilot for PNG stealth LSB
  /// metadata extraction. Falls back cleanly to pure-Dart `package:image` for
  /// WebP/non-PNG, 16-bit/sub-8-bit PNGs, APNGs, or when native FFI is absent.
  static String? _extractStealthMetadataText(Uint8List bytes) {
    if (!ImageMetadataContainerCodec.isPngHeader(bytes)) {
      return ImageMetadataContainerCodec.extractStealthMetadataText(bytes);
    }
    try {
      return decodePngRgbaWith<String?>(
        bytes,
        maxPixels: _maxStealthDecodePixels,
        onDecoded: (width, height, rgba) =>
            _extractStealthTextFromRgba(rgba, width, height),
        onFallback: () =>
            ImageMetadataContainerCodec.extractStealthMetadataText(bytes),
      );
    } on FormatException catch (e) {
      PortableLogger.d('Native PNG stealth decode rejected input: $e', _tag);
      return null;
    } catch (e) {
      PortableLogger.d('Failed to extract stealth_pngcomp metadata: $e', _tag);
      return null;
    }
  }

  static String? _extractStealthTextFromRgba(
    Uint8List rgba,
    int width,
    int height,
  ) {
    if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
      return null;
    }
    final headerBytes = _readRgbaAlphaLsbBytes(
      rgba,
      width,
      height,
      _stealthMagicBytes.length + 4,
    );
    if (headerBytes == null ||
        headerBytes.length < _stealthMagicBytes.length + 4) {
      return null;
    }

    for (var i = 0; i < _stealthMagicBytes.length; i++) {
      if (headerBytes[i] != _stealthMagicBytes[i]) {
        return null;
      }
    }

    final bitLength = ByteData.sublistView(
      headerBytes,
      _stealthMagicBytes.length,
      _stealthMagicBytes.length + 4,
    ).getInt32(0);
    if (bitLength <= 0) return null;

    final byteLength = (bitLength + 7) ~/ 8;
    final payload = _readRgbaAlphaLsbBytes(
      rgba,
      width,
      height,
      byteLength,
      bitOffset: (_stealthMagicBytes.length + 4) * 8,
    );
    if (payload == null) return null;

    final decoded = GZipCodec().decode(payload);
    return utf8.decode(decoded);
  }

  static Uint8List? _readRgbaAlphaLsbBytes(
    Uint8List rgba,
    int width,
    int height,
    int byteCount, {
    int bitOffset = 0,
  }) {
    final totalBits = byteCount * 8;
    final capacityBits = width * height;
    if (bitOffset < 0 || byteCount < 0 || bitOffset + totalBits > capacityBits) {
      return null;
    }

    final output = Uint8List(byteCount);
    final stride = width << 2;
    var x = bitOffset ~/ height;
    var y = bitOffset % height;
    for (var byteIdx = 0; byteIdx < byteCount; byteIdx++) {
      var value = 0;
      for (var bitInByte = 7; bitInByte >= 0; bitInByte--) {
        if (x >= width) return null;
        final bit = rgba[(y * stride) + (x << 2) + 3] & 1;
        value |= bit << bitInByte;
        y++;
        if (y == height) {
          y = 0;
          x++;
        }
      }
      output[byteIdx] = value;
    }
    return output;
  }

  void _updateStatistics(MetadataParseResult result, Duration elapsed) {
    statistics.totalParseTime += elapsed;
    if (result.success) {
      statistics.successfulParses++;
    } else {
      statistics.failedParses++;
    }
  }
}

final class _PngStructureInfo {
  const _PngStructureInfo({
    required this.hasValidIhdr,
    required this.colorType,
    required this.hasIdat,
    required this.hasTrns,
    required this.reachedEnd,
  });

  final bool hasValidIhdr;
  final int? colorType;
  final bool hasIdat;
  final bool hasTrns;
  final bool reachedEnd;

  bool get isCompleteContainer => hasValidIhdr && reachedEnd;

  /// Grayscale (0), RGB (2), and indexed (3) PNGs can carry transparency via
  /// `tRNS`, so alpha-channel stealth decoding is only skipped when IHDR has no
  /// alpha channel AND no `tRNS` chunk was present in the complete stream.
  bool get canCarryStealthAlpha =>
      hasValidIhdr &&
      hasIdat &&
      reachedEnd &&
      (colorType == 4 || colorType == 6 || hasTrns);
}
