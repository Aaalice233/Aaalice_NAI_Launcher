import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comfyui/comfyui.dart';
import 'package:nai_launcher/core/services/auth_error_service.dart';
import 'package:nai_launcher/core/services/update_check_service.dart';
import 'package:nai_launcher/core/services/update_installer_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/bulk_operation_provider.dart';
import 'package:nai_launcher/presentation/providers/category_operation_error.dart';
import 'package:nai_launcher/presentation/providers/comfyui/comfyui_provider.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/providers/update_provider.dart';
import 'package:nai_launcher/presentation/utils/generation_error_l10n.dart';
import 'package:nai_launcher/presentation/widgets/common/update_error_text.dart';

/// All 4 shipped ARB locales (note: Traditional Chinese uses BCP-47 `zh_Hant`).
const _arbLocales = <String, String>{
  'en': 'lib/l10n/app_en.arb',
  'zh': 'lib/l10n/app_zh.arb',
  'zh_Hant': 'lib/l10n/app_zh_Hant.arb',
  'ja': 'lib/l10n/app_ja.arb',
};

final _flutterLocales = <String, Locale>{
  'en': const Locale('en'),
  'zh': const Locale('zh'),
  'zh_Hant': const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  'ja': const Locale('ja'),
};

final _unexpandedPlaceholderPattern = RegExp(r'\{[A-Za-z_][A-Za-z0-9_]*\}');

void main() {
  group('Bucket B3 — 4-locale ARB structural & ICU placeholder matrix', () {
    late Map<String, Map<String, dynamic>> arbs;

    setUpAll(() {
      arbs = {
        for (final MapEntry(:key, :value) in _arbLocales.entries)
          key: _readArb(value),
      };
    });

    test('all 4 ARB files exist, declare matching @@locale, and are registered', () {
      for (final MapEntry(:key, :value) in _arbLocales.entries) {
        expect(File(value).existsSync(), isTrue, reason: 'Missing $value');
        expect(arbs[key]!['@@locale'], key, reason: 'Wrong @@locale in $value');
        final locale = _flutterLocales[key]!;
        expect(
          AppLocalizations.supportedLocales.any(
            (supported) =>
                supported.languageCode == locale.languageCode &&
                supported.scriptCode == locale.scriptCode,
          ),
          isTrue,
          reason: '$key not registered in AppLocalizations.supportedLocales',
        );
      }
    });

    test('all 4 ARB files have zero duplicate top-level keys', () {
      for (final MapEntry(:key, :value) in _arbLocales.entries) {
        final seen = <String>{};
        final duplicates = <String>{};
        for (final topKey in _topLevelKeys(value)) {
          if (!seen.add(topKey)) {
            duplicates.add(topKey);
          }
        }
        expect(
          duplicates,
          isEmpty,
          reason: 'Duplicate keys in $value ($key): $duplicates',
        );
      }
    });

    test('all 4 ARB files have identical message key sets and metadata key sets', () {
      final enMessages = _messageKeys(arbs['en']!);
      final enMetadata = _metadataKeys(arbs['en']!);
      expect(enMessages, isNotEmpty);

      for (final locale in const ['zh', 'zh_Hant', 'ja']) {
        final localized = arbs[locale]!;
        final msgKeys = _messageKeys(localized);
        final metaKeys = _metadataKeys(localized);

        expect(
          msgKeys.difference(enMessages),
          isEmpty,
          reason: 'Extra keys in $locale not in en',
        );
        expect(
          enMessages.difference(msgKeys),
          isEmpty,
          reason: 'Missing keys in $locale compared to en',
        );
        expect(
          metaKeys.difference(enMetadata),
          isEmpty,
          reason: 'Extra @metadata keys in $locale not in en',
        );
        expect(
          enMetadata.difference(metaKeys),
          isEmpty,
          reason: 'Missing @metadata keys in $locale compared to en',
        );
      }
    });

    test(
      'every translation across all 4 locales is non-empty, brace-balanced, '
      'and matches en ICU placeholders',
      () {
        final english = arbs['en']!;
        final enKeys = _messageKeys(english).toList()..sort();

        for (final key in enKeys) {
          final enRaw = english[key];
          expect(
            enRaw,
            isA<String>(),
            reason: 'Non-string value for $key in en',
          );
          final enText = enRaw as String;
          expect(
            enText.trim(),
            isNotEmpty,
            reason: 'Empty translation for $key in en',
          );
          expect(
            _hasBalancedBraces(enText),
            isTrue,
            reason: 'Unbalanced braces for $key in en: $enText',
          );

          final enPlaceholders = _extractIcuPlaceholders(enText);
          final enDeclared = _declaredPlaceholderNames(english['@$key']);

          for (final locale in const ['zh', 'zh_Hant', 'ja']) {
            final raw = arbs[locale]![key];
            expect(
              raw,
              isA<String>(),
              reason: 'Non-string value for $key in $locale',
            );
            final text = raw as String;
            expect(
              text.trim(),
              isNotEmpty,
              reason: 'Empty translation for $key in $locale',
            );
            expect(
              _hasBalancedBraces(text),
              isTrue,
              reason: 'Unbalanced braces for $key in $locale: $text',
            );
            expect(
              _extractIcuPlaceholders(text),
              enPlaceholders,
              reason:
                  'ICU placeholder mismatch for $key in $locale: '
                  'got ${_extractIcuPlaceholders(text)}, expected $enPlaceholders',
            );
            expect(
              _declaredPlaceholderNames(arbs[locale]!['@$key']),
              enDeclared,
              reason: '@$key metadata placeholders mismatch in $locale',
            );
          }
        }
      },
    );
  });

  group('Bucket B3 — Exhaustive ErrorCode enum × 4-locale matrix', () {
    final localizations = <String, AppLocalizations>{
      for (final MapEntry(:key, :value) in _flutterLocales.entries)
        key: lookupAppLocalizations(value),
    };

    test('LocalGalleryErrorCode.values × 4 locales produce valid strings', () {
      for (final code in LocalGalleryErrorCode.values) {
        for (final MapEntry(key: locale, value: l10n)
            in localizations.entries) {
          for (final details in const [null, 'sentinel_gallery_detail']) {
            final msg = LocalGalleryError(code, details: details).localized(l10n);
            expect(
              msg.trim(),
              isNotEmpty,
              reason: 'Empty LocalGalleryError($code) in $locale',
            );
            expect(
              _unexpandedPlaceholderPattern.hasMatch(msg),
              isFalse,
              reason: 'Unexpanded placeholder in $code ($locale): $msg',
            );
          }
        }
      }
    });

    test('BulkOperationErrorCode.values × 4 locales produce valid strings', () {
      for (final code in BulkOperationErrorCode.values) {
        for (final MapEntry(key: locale, value: l10n)
            in localizations.entries) {
          for (final details in const [null, 'sentinel_bulk_detail']) {
            final msg = BulkOperationError(
              code,
              details: details,
            ).localized(l10n);
            expect(
              msg.trim(),
              isNotEmpty,
              reason: 'Empty BulkOperationError($code) in $locale',
            );
            expect(
              _unexpandedPlaceholderPattern.hasMatch(msg),
              isFalse,
              reason: 'Unexpanded placeholder in $code ($locale): $msg',
            );
          }
        }
      }
    });

    test(
      'CategoryOperationErrorCode.values × 4 locales produce valid strings',
      () {
        for (final code in CategoryOperationErrorCode.values) {
          for (final MapEntry(key: locale, value: l10n)
              in localizations.entries) {
            for (final details in const [null, 'sentinel_category_detail']) {
              final msg = CategoryOperationError(
                code,
                details: details,
              ).localized(l10n);
              expect(
                msg.trim(),
                isNotEmpty,
                reason: 'Empty CategoryOperationError($code) in $locale',
              );
              expect(
                _unexpandedPlaceholderPattern.hasMatch(msg),
                isFalse,
                reason: 'Unexpanded placeholder in $code ($locale): $msg',
              );
            }
          }
        }
      },
    );

    test('ComfyUITaskErrorCode.values × 4 locales produce valid strings', () {
      for (final code in ComfyUITaskErrorCode.values) {
        for (final MapEntry(key: locale, value: l10n)
            in localizations.entries) {
          for (final details in const [null, 'sentinel_comfy_detail']) {
            final state = ComfyUITaskState(
              status: ComfyUITaskStatus.failed,
              errorCode: code,
              errorDetails: details,
            );
            final msg = state.localizedError(l10n);
            expect(
              msg,
              isNotNull,
              reason: 'Null ComfyUITaskErrorCode($code) in $locale',
            );
            expect(
              msg!.trim(),
              isNotEmpty,
              reason: 'Empty ComfyUITaskErrorCode($code) in $locale',
            );
            expect(
              _unexpandedPlaceholderPattern.hasMatch(msg),
              isFalse,
              reason: 'Unexpanded placeholder in $code ($locale): $msg',
            );
          }
        }
      }
    });

    test('AuthErrorCode.values × HTTP statuses × 4 locales produce valid strings', () {
      final service = AuthErrorService();
      for (final code in AuthErrorCode.values) {
        for (final status in const <int?>[null, 401, 500, 503]) {
          for (final MapEntry(key: locale, value: l10n)
              in localizations.entries) {
            final msg = service.getErrorMessage(l10n, code, status);
            expect(
              msg.errorText.trim(),
              isNotEmpty,
              reason: 'Empty AuthErrorCode($code, $status) in $locale',
            );
            expect(
              _unexpandedPlaceholderPattern.hasMatch(msg.errorText),
              isFalse,
              reason: 'Unexpanded placeholder in AuthError($code, $locale)',
            );
            if (msg.recoveryHint != null) {
              expect(
                msg.recoveryHint!.trim(),
                isNotEmpty,
                reason: 'Empty recoveryHint for $code ($status) in $locale',
              );
              expect(
                _unexpandedPlaceholderPattern.hasMatch(msg.recoveryHint!),
                isFalse,
                reason: 'Unexpanded placeholder in recoveryHint ($code, $locale)',
              );
            }
          }
        }
      }
    });

    testWidgets(
      'UpdateInstallFailure, UpdateCheckFailureType, and generation error codes × 4 locales',
      (tester) async {
        const generationCodes = <String>[
          'GENERATION_INTERNAL_ERROR',
          'AUTH_REQUIRED',
          'Cancelled',
          'API_ERROR_400|bad request',
          'API_ERROR_401',
          'API_ERROR_402',
          'API_ERROR_429',
          'API_ERROR_500',
          'API_ERROR_503',
          'API_ERROR_TIMEOUT',
          'API_ERROR_NETWORK',
          'API_ERROR_HTTP_502|bad gateway',
          'NAI_INVALID_RESOLUTION|100|100|128|128',
        ];

        for (final MapEntry(key: localeKey, value: locale)
            in _flutterLocales.entries) {
          late BuildContext capturedContext;
          await tester.pumpWidget(
            MaterialApp(
              locale: locale,
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Builder(
                builder: (context) {
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          );
          await tester.pump();

          for (final failure in UpdateInstallFailure.values) {
            final msg = describeUpdateError(
              capturedContext,
              UpdateState(
                installFailure: failure,
                errorLogPath: r'C:\Temp\update.log',
              ),
            );
            expect(
              msg.trim(),
              isNotEmpty,
              reason: 'Empty UpdateInstallFailure($failure) in $localeKey',
            );
            expect(
              msg,
              contains(r'C:\Temp\update.log'),
              reason: 'Log path dropped for $failure in $localeKey',
            );
            expect(
              _unexpandedPlaceholderPattern.hasMatch(msg),
              isFalse,
              reason: 'Unexpanded placeholder in $failure ($localeKey): $msg',
            );
          }

          for (final checkFailure in UpdateCheckFailureType.values) {
            final msg = describeUpdateError(
              capturedContext,
              UpdateState(checkFailureType: checkFailure),
            );
            expect(
              msg.trim(),
              isNotEmpty,
              reason:
                  'Empty UpdateCheckFailureType($checkFailure) in $localeKey',
            );
            expect(
              _unexpandedPlaceholderPattern.hasMatch(msg),
              isFalse,
              reason:
                  'Unexpanded placeholder in $checkFailure ($localeKey): $msg',
            );
          }

          for (final code in generationCodes) {
            final (title, hint) = describeGenerationError(
              capturedContext,
              code,
            );
            expect(
              title.trim(),
              isNotEmpty,
              reason: 'Empty generation title for $code in $localeKey',
            );
            expect(
              _unexpandedPlaceholderPattern.hasMatch(title),
              isFalse,
              reason: 'Unexpanded placeholder in title ($code, $localeKey)',
            );
            if (hint != null) {
              expect(
                _unexpandedPlaceholderPattern.hasMatch(hint),
                isFalse,
                reason: 'Unexpanded placeholder in hint ($code, $localeKey)',
              );
            }
          }
        }
      },
    );
  });
}

Map<String, dynamic> _readArb(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

List<String> _topLevelKeys(String path) {
  final keyPattern = RegExp(r'^ {0,2}"([^"]+)"\s*:');
  return File(path)
      .readAsLinesSync()
      .map(keyPattern.firstMatch)
      .whereType<RegExpMatch>()
      .map((match) => match.group(1)!)
      .toList();
}

Set<String> _messageKeys(Map<String, dynamic> arb) =>
    arb.keys.where((key) => !key.startsWith('@')).toSet();

Set<String> _metadataKeys(Map<String, dynamic> arb) =>
    arb.keys.where((key) => key.startsWith('@') && key != '@@locale').toSet();

Set<String> _declaredPlaceholderNames(Object? metaEntry) {
  if (metaEntry is! Map<String, dynamic>) return const <String>{};
  final placeholders = metaEntry['placeholders'];
  if (placeholders is! Map<String, dynamic>) return const <String>{};
  return placeholders.keys.toSet();
}

/// Extracts both simple `{arg}` and ICU compound `{arg, plural|select|selectordinal, ...}`
/// placeholder names. Note: `l10n.yaml` does not enable `use-escaping: true`,
/// so ASCII apostrophes in contractions such as `Can't ... can't` are literal.
Set<String> _extractIcuPlaceholders(String message) {
  final simpleAndCompound = RegExp(
    r'\{([A-Za-z_][A-Za-z0-9_]*)\s*(?:\}|,\s*(?:plural|select|selectordinal|number|date|time)\b)',
  );
  return {
    for (final match in simpleAndCompound.allMatches(message)) match.group(1)!,
  };
}

bool _hasBalancedBraces(String message) {
  var depth = 0;
  for (var i = 0; i < message.length; i++) {
    final ch = message[i];
    if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth < 0) return false;
    }
  }
  return depth == 0;
}
