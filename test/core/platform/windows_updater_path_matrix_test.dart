import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/mcp/mcp_cli_path.dart';
import 'package:nai_launcher/core/services/windows_update_script.dart';

typedef _PathCase = ({
  String name,
  String version,
  String appDir,
  String updateDir,
  String exeName,
});

const _pathMatrix = <_PathCase>[
  (
    name: 'ascii_plain',
    version: '1.9.0',
    appDir: r'C:\Apps\NAI_Launcher',
    updateDir: r'C:\Temp\nai_updates',
    exeName: 'nai_launcher.exe',
  ),
  (
    name: 'spaces_in_program_files',
    version: '2.0.1',
    appDir: r'C:\Program Files\Aaalice NAI Launcher',
    updateDir: r'C:\Users\Alice Smith\AppData\Local\Temp\NAI Updates',
    exeName: 'nai_launcher.exe',
  ),
  (
    name: 'short_8_3_progra_1',
    version: '2.1.0+12',
    appDir: r'C:\PROGRA~1\AAALIC~1\NAI_LA~1',
    updateDir: r'C:\USERS\ADMINI~1\APPDATA\LOCAL\TEMP\NAI_UP~1',
    exeName: 'nai_launcher.exe',
  ),
  (
    name: 'trailing_backslash',
    version: '2.2.0',
    appDir: r'D:\Apps\NAI\',
    updateDir: r'C:\PROGRA~1\TempUpdates\',
    exeName: 'nai_launcher.exe',
  ),
  (
    name: 'cjk_gbk_9byte_and_tc_jp',
    version: '4.3.1+46',
    appDir: r'D:\下载\王小明\啟動器\アプリ\NAI',
    updateDir: r'C:\Users\王小明\AppData\Local\Temp\更新缓存',
    exeName: 'nai_launcher.exe',
  ),
  (
    name: 'powershell_metacharacters',
    version: '3.0.0-beta.1+build.7',
    appDir: r'D:\Apps\[NAI] (Test) $env:TEMP `n & ; %TEMP% #1 +!',
    updateDir: r'C:\Temp\$(whoami) [update] {v1}',
    exeName: 'nai_launcher.exe',
  ),
  (
    name: 'all_powershell_single_quote_variants',
    version: "1.8.0'rc1",
    appDir: "D:\\Users\\O'Brien\\‘curly’ ‚low‛ 'ascii'",
    updateDir: "C:\\Temp\\Bob’s ‘NAI’ Updates",
    exeName: 'nai_launcher.exe',
  ),
];

const _codePages = [936, 950, 932, 1252, 65001];

/// Batch PowerShell AST parser that reads every manifest entry with BOM
/// auto-detection across multiple legacy ANSI & UTF-8 Windows code pages.
const _batchAstVerifierScript = r'''
param([string]$ManifestPath, [string]$CodePages, [string]$ReportPath)
$ErrorActionPreference = 'Stop'
$Manifest = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
$Report = [ordered]@{}
foreach ($Entry in $Manifest) {
  $EntryReport = [ordered]@{}
  foreach ($CodePage in $CodePages.Split(',')) {
    $Reader = New-Object System.IO.StreamReader(
      $Entry.scriptPath,
      [System.Text.Encoding]::GetEncoding([int]$CodePage),
      $true
    )
    try {
      $Text = $Reader.ReadToEnd()
    } finally {
      $Reader.Dispose()
    }
    $Tokens = $null
    $ParseErrors = $null
    $Ast = [System.Management.Automation.Language.Parser]::ParseInput(
      $Text,
      [ref]$Tokens,
      [ref]$ParseErrors
    )
    $Values = [ordered]@{}
    foreach ($Statement in $Ast.EndBlock.Statements) {
      if ($Statement -is [System.Management.Automation.Language.AssignmentStatementAst] -and
          $Statement.Right.Expression -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
        $Values[$Statement.Left.VariablePath.UserPath] = $Statement.Right.Expression.Value
      }
    }
    $EntryReport[$CodePage] = [ordered]@{
      errors = @($ParseErrors | ForEach-Object { $_.Message })
      values = $Values
    }
  }
  $Report[$Entry.id] = $EntryReport
}
[System.IO.File]::WriteAllText(
  $ReportPath,
  ($Report | ConvertTo-Json -Depth 6),
  (New-Object System.Text.UTF8Encoding($false))
)
''';

Map<String, String> _windowsPowerShellEnv() => {
  for (final MapEntry(:key, :value) in Platform.environment.entries)
    if (key.toUpperCase() != 'PSMODULEPATH') key: value,
};

String _joinWin(String dir, String child) {
  final trimmed = dir.endsWith(r'\') ? dir.substring(0, dir.length - 1) : dir;
  return '$trimmed\\$child';
}

void main() {
  group('Bucket B5 — Windows updater path, 8.3 short-path & CJK BOM matrix', () {
    test('UTF-8 BOM encoding invariant holds across every matrix case', () {
      for (final c in _pathMatrix) {
        final installer = WindowsUpdateScript.buildInstallerScript(
          appPid: 4242,
          version: c.version,
          installerPath: _joinWin(c.updateDir, 'setup.exe'),
          executablePath: _joinWin(c.appDir, c.exeName),
          resultPath: _joinWin(c.updateDir, 'result.json'),
          pendingMetadataPath: _joinWin(c.updateDir, 'pending.json'),
          startedMarkerPath: _joinWin(c.updateDir, 'started.json'),
          logPath: _joinWin(c.updateDir, 'update.log'),
        );
        final portable = WindowsUpdateScript.buildPortableScript(
          appPid: 4242,
          version: c.version,
          zipPath: _joinWin(c.updateDir, 'portable.zip'),
          appDirectory: c.appDir,
          executableName: c.exeName,
          proxyExecutableName: 'nai_launcher_mcp.exe',
          extractDirectory: _joinWin(c.updateDir, '.nai_update'),
          backupDirectory: _joinWin(c.updateDir, '.nai_backup'),
          resultPath: _joinWin(c.updateDir, 'result.json'),
          pendingMetadataPath: _joinWin(c.updateDir, 'pending.json'),
          startedMarkerPath: _joinWin(c.updateDir, 'started.json'),
          logPath: _joinWin(c.updateDir, 'update.log'),
        );

        for (final (kind, script) in [
          ('installer', installer),
          ('portable', portable),
        ]) {
          final bytes = WindowsUpdateScript.encode(script);
          expect(
            bytes.sublist(0, 3),
            const [0xEF, 0xBB, 0xBF],
            reason: 'Missing UTF-8 BOM for ${c.name} ($kind)',
          );
          // Must not double-emit BOM.
          expect(
            bytes.length >= 6 &&
                bytes[3] == 0xEF &&
                bytes[4] == 0xBB &&
                bytes[5] == 0xBF,
            isFalse,
            reason: 'Double BOM emitted for ${c.name} ($kind)',
          );
          expect(
            utf8.decode(bytes.sublist(3)),
            script,
            reason: 'UTF-8 round-trip mismatch for ${c.name} ($kind)',
          );
          // Safety contracts: -LiteralPath (safe for [brackets]), CWD escape.
          expect(script, contains('Set-SafeWorkingDirectory'), reason: c.name);
          expect(
            script,
            contains('[System.Environment]::CurrentDirectory'),
            reason: c.name,
          );
          expect(
            script,
            contains('Remove-Item -LiteralPath \$ScriptPath'),
            reason: c.name,
          );
        }

        // Portable 8.3 short-path migration safety: relative path recursion,
        // never slicing FullName by $BackupDir.Length.
        expect(
          portable,
          contains('function Get-BackupFiles('),
          reason: c.name,
        );
        expect(
          portable,
          isNot(contains('.Substring(\$BackupDir.Length')),
          reason: 'Unsafe 8.3 short-path substring slice in ${c.name}',
        );
        expect(
          portable,
          contains('Expand-Archive -LiteralPath \$ZipPath'),
          reason: c.name,
        );
        expect(
          portable,
          contains('Move-Item -LiteralPath \$AppDir -Destination \$BackupDir'),
          reason: c.name,
        );
      }
    });

    test('resolveBundledMcpCliPath handles spaces, CJK, 8.3 short paths and trailing slashes', () {
      for (final c in _pathMatrix) {
        final exePath = _joinWin(c.appDir, c.exeName);
        final resolved = resolveBundledMcpCliPath(
          executablePath: exePath,
          isWindows: true,
        );
        expect(
          resolved.endsWith(r'\nai_launcher_mcp.exe'),
          isTrue,
          reason: 'Bad MCP CLI path for ${c.name}: $resolved',
        );
        expect(
          resolved.contains('\\\\'),
          isFalse,
          reason: 'Double backslash leaked for ${c.name}: $resolved',
        );
      }

      // POSIX sibling sanity check (macOS/Linux).
      expect(
        resolveBundledMcpCliPath(
          executablePath: '/Applications/Aaalice NAI/nai_launcher',
          isWindows: false,
        ),
        '/Applications/Aaalice NAI/nai_launcher_mcp',
      );
    });

    test(
      'Windows PowerShell AST preserves every matrix path verbatim across 5 code pages',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'updater_path_matrix_',
        );
        addTearDown(() => tempDir.delete(recursive: true));

        final manifest = <Map<String, Object?>>[];
        final expectedById = <String, Map<String, String>>{};

        for (final c in _pathMatrix) {
          final installerValues = <String, String>{
            'ErrorActionPreference': 'Stop',
            'Version': c.version,
            'InstallerPath': _joinWin(c.updateDir, "setup's [1].exe"),
            'ExePath': _joinWin(c.appDir, c.exeName),
            'ResultPath': _joinWin(c.updateDir, 'result.json'),
            'PendingMetadataPath': _joinWin(c.updateDir, 'pending.json'),
            'StartedPath': _joinWin(c.updateDir, 'started.json'),
            'LogPath': _joinWin(c.updateDir, 'update_${c.version}.log'),
          };
          final installerId = '${c.name}__installer';
          final installerFile = File('${tempDir.path}/$installerId.ps1');
          await installerFile.writeAsBytes(
            WindowsUpdateScript.encode(
              WindowsUpdateScript.buildInstallerScript(
                appPid: 1,
                version: installerValues['Version']!,
                installerPath: installerValues['InstallerPath']!,
                executablePath: installerValues['ExePath']!,
                resultPath: installerValues['ResultPath']!,
                pendingMetadataPath: installerValues['PendingMetadataPath']!,
                startedMarkerPath: installerValues['StartedPath']!,
                logPath: installerValues['LogPath']!,
              ),
            ),
            flush: true,
          );
          manifest.add({'id': installerId, 'scriptPath': installerFile.path});
          expectedById[installerId] = installerValues;

          final portableValues = <String, String>{
            'ErrorActionPreference': 'Stop',
            'Version': c.version,
            'ZipPath': _joinWin(c.updateDir, 'portable_${c.version}.zip'),
            'AppDir': c.appDir,
            'ExeName': c.exeName,
            'ProxyExeName': 'nai_launcher_mcp.exe',
            'ExtractDir': _joinWin(c.updateDir, '.nai_update'),
            'BackupDir': _joinWin(c.updateDir, '.nai_backup'),
            'ResultPath': _joinWin(c.updateDir, 'result.json'),
            'PendingMetadataPath': _joinWin(c.updateDir, 'pending.json'),
            'StartedPath': _joinWin(c.updateDir, 'started.json'),
            'LogPath': _joinWin(c.updateDir, 'update_${c.version}.log'),
          };
          final portableId = '${c.name}__portable';
          final portableFile = File('${tempDir.path}/$portableId.ps1');
          await portableFile.writeAsBytes(
            WindowsUpdateScript.encode(
              WindowsUpdateScript.buildPortableScript(
                appPid: 1,
                version: portableValues['Version']!,
                zipPath: portableValues['ZipPath']!,
                appDirectory: portableValues['AppDir']!,
                executableName: portableValues['ExeName']!,
                proxyExecutableName: portableValues['ProxyExeName']!,
                extractDirectory: portableValues['ExtractDir']!,
                backupDirectory: portableValues['BackupDir']!,
                resultPath: portableValues['ResultPath']!,
                pendingMetadataPath: portableValues['PendingMetadataPath']!,
                startedMarkerPath: portableValues['StartedPath']!,
                logPath: portableValues['LogPath']!,
              ),
            ),
            flush: true,
          );
          manifest.add({'id': portableId, 'scriptPath': portableFile.path});
          expectedById[portableId] = portableValues;
        }

        final manifestFile = File('${tempDir.path}/manifest.json');
        await manifestFile.writeAsString(jsonEncode(manifest));
        final verifierFile = File('${tempDir.path}/verify_ast.ps1');
        await verifierFile.writeAsString(_batchAstVerifierScript);
        final reportFile = File('${tempDir.path}/report.json');

        final result = await Process.run(
          'powershell.exe',
          [
            '-NoProfile',
            '-NonInteractive',
            '-ExecutionPolicy',
            'Bypass',
            '-File',
            verifierFile.path,
            '-ManifestPath',
            manifestFile.path,
            '-CodePages',
            _codePages.join(','),
            '-ReportPath',
            reportFile.path,
          ],
          environment: _windowsPowerShellEnv(),
          includeParentEnvironment: false,
        );
        expect(
          result.exitCode,
          0,
          reason: 'PowerShell AST check failed:\n${result.stdout}\n${result.stderr}',
        );

        final report =
            jsonDecode(await reportFile.readAsString()) as Map<String, dynamic>;
        for (final MapEntry(:key, :value) in expectedById.entries) {
          final caseReport = report[key] as Map<String, dynamic>;
          for (final cp in _codePages) {
            final cpResult = caseReport['$cp'] as Map<String, dynamic>;
            expect(cpResult['errors'], isEmpty, reason: '$key @ cp$cp');
            expect(cpResult['values'], value, reason: '$key @ cp$cp');
          }
        }
      },
      skip: !Platform.isWindows,
    );
  });
}
