import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/mcp/cli/mcp_client_config_printer.dart';
import 'package:nai_launcher/core/mcp/mcp_server_constants.dart';

void main() {
  final endpoint = Uri.parse('http://127.0.0.1:20624/mcp');
  const token = 'tok_abcdef0123456789';
  const windowsCliPath =
      r'C:\Users\alice\AppData\Local\Programs\Aaalice NAI Launcher'
      r'\nai_launcher_mcp.exe';

  String render(McpClientKind kind, {String cliPath = windowsCliPath}) =>
      renderMcpClientConfig(
        kind,
        endpoint: endpoint,
        token: token,
        cliPath: cliPath,
      );

  group('McpClientKind', () {
    test('maps every CLI name back to its kind', () {
      expect(McpClientKind.values.map((kind) => kind.cliName), [
        'claude-code',
        'codex',
        'cursor',
        'cherry-studio',
        'pi',
        'antigravity',
        'claude-desktop',
      ]);
      for (final kind in McpClientKind.values) {
        expect(McpClientKind.fromCliName(kind.cliName), kind);
      }
    });

    test('returns null for an unknown CLI name', () {
      expect(McpClientKind.fromCliName('claude'), isNull);
      expect(McpClientKind.fromCliName(''), isNull);
    });

    test('identifies clients routed through the bundled stdio proxy', () {
      expect(McpClientKind.antigravity.usesStdioProxy, isTrue);
      expect(McpClientKind.claudeDesktop.usesStdioProxy, isTrue);
      for (final kind in const [
        McpClientKind.claudeCode,
        McpClientKind.codex,
        McpClientKind.cursor,
        McpClientKind.cherryStudio,
        McpClientKind.pi,
      ]) {
        expect(kind.usesStdioProxy, isFalse, reason: kind.cliName);
      }
    });
  });

  group('renderMcpAgentSetupPrompt', () {
    test('points the agent at the bundled CLI and the docs', () {
      final prompt = renderMcpAgentSetupPrompt(cliPath: windowsCliPath);

      expect(prompt, contains('"$windowsCliPath" print-config <your client>'));
      expect(prompt, contains(mcpDocsUrl));
      expect(prompt, contains(McpServerDefaults.serverName));
    });

    test('names no client, leaving the list to the CLI', () {
      final prompt = renderMcpAgentSetupPrompt(cliPath: windowsCliPath);

      for (final kind in McpClientKind.values) {
        expect(prompt, isNot(contains(kind.cliName)));
      }
      expect(prompt, contains('without a client argument'));
    });

    test('carries no credentials into the agent context', () {
      final prompt = renderMcpAgentSetupPrompt(cliPath: windowsCliPath);

      expect(prompt, isNot(contains(token)));
      expect(prompt, isNot(contains('Bearer')));
      expect(prompt, isNot(contains(mcpTokenEnvironmentVariable)));
    });
  });

  group('renderMcpClientConfig', () {
    test('claude-code prints an http transport add command', () {
      expect(
        render(McpClientKind.claudeCode),
        'claude mcp add --transport http nai-launcher '
        'http://127.0.0.1:20624/mcp '
        '--header "Authorization: Bearer tok_abcdef0123456789"',
      );
    });

    test('codex prints the add command plus the token variable', () {
      expect(
        render(McpClientKind.codex),
        'codex mcp add nai-launcher --url http://127.0.0.1:20624/mcp '
        '--bearer-token-env-var NAI_LAUNCHER_MCP_TOKEN\n'
        'NAI_LAUNCHER_MCP_TOKEN=tok_abcdef0123456789',
      );
    });

    test('cursor prints pretty mcpServers JSON with the bearer header', () {
      expect(render(McpClientKind.cursor), '''
{
  "mcpServers": {
    "nai-launcher": {
      "url": "http://127.0.0.1:20624/mcp",
      "headers": {
        "Authorization": "Bearer tok_abcdef0123456789"
      }
    }
  }
}''');
    });

    test('cherry-studio prints an importable streamableHttp entry', () {
      expect(render(McpClientKind.cherryStudio), '''
{
  "mcpServers": {
    "nai-launcher": {
      "name": "NAI Launcher",
      "type": "streamableHttp",
      "baseUrl": "http://127.0.0.1:20624/mcp",
      "headers": {
        "Authorization": "Bearer tok_abcdef0123456789"
      },
      "timeout": 600
    }
  }
}''');
    });

    test('pi prints a built-in mcpServers entry with Authorization header', () {
      expect(render(McpClientKind.pi), '''
{
  "mcpServers": {
    "nai-launcher": {
      "url": "http://127.0.0.1:20624/mcp",
      "headers": {
        "Authorization": "Bearer tok_abcdef0123456789"
      },
      "timeout": 600
    }
  }
}''');
    });

    test('antigravity prints the bundled stdio proxy entry with timeout', () {
      expect(render(McpClientKind.antigravity), '''
{
  "mcpServers": {
    "nai-launcher": {
      "command": "C:\\\\Users\\\\alice\\\\AppData\\\\Local\\\\Programs\\\\Aaalice NAI Launcher\\\\nai_launcher_mcp.exe",
      "timeoutSeconds": 600
    }
  }
}''');
    });

    test('antigravity keeps POSIX paths unescaped and does not leak token', () {
      final rendered = render(
        McpClientKind.antigravity,
        cliPath:
            '/Applications/Aaalice NAI Launcher.app/Contents/MacOS/'
            'nai_launcher_mcp',
      );
      expect(rendered, '''
{
  "mcpServers": {
    "nai-launcher": {
      "command": "/Applications/Aaalice NAI Launcher.app/Contents/MacOS/nai_launcher_mcp",
      "timeoutSeconds": 600
    }
  }
}''');
      expect(rendered, isNot(contains(token)));
    });

    Map<String, dynamic> serverEntry(McpClientKind kind) {
      final servers =
          (jsonDecode(render(kind)) as Map<String, dynamic>)['mcpServers']
              as Map<String, dynamic>;
      return servers[McpServerDefaults.serverName] as Map<String, dynamic>;
    }

    test('http clients outwait the in-app approval window', () {
      const approval = McpServerDefaults.approvalTimeout;

      expect(
        serverEntry(McpClientKind.cherryStudio)['timeout'] as int,
        greaterThan(approval.inSeconds),
      );
      expect(
        serverEntry(McpClientKind.pi)['timeout'] as int,
        greaterThan(approval.inSeconds),
      );
      expect(
        serverEntry(McpClientKind.antigravity)['timeoutSeconds'] as int,
        greaterThan(approval.inSeconds),
      );
    });

    test('pi omits legacy pi-mcp-adapter fields', () {
      final entry = serverEntry(McpClientKind.pi);

      expect(entry.containsKey('auth'), isFalse);
      expect(entry.containsKey('bearerToken'), isFalse);
      expect(entry.containsKey('requestTimeoutMs'), isFalse);
    });

    test('claude-desktop prints the stdio command with escaped separators', () {
      expect(render(McpClientKind.claudeDesktop), '''
{
  "mcpServers": {
    "nai-launcher": {
      "command": "C:\\\\Users\\\\alice\\\\AppData\\\\Local\\\\Programs\\\\Aaalice NAI Launcher\\\\nai_launcher_mcp.exe"
    }
  }
}''');
    });

    test('claude-desktop keeps POSIX paths unescaped', () {
      expect(
        render(
          McpClientKind.claudeDesktop,
          cliPath:
              '/Applications/Aaalice NAI Launcher.app/Contents/MacOS/'
              'nai_launcher_mcp',
        ),
        '''
{
  "mcpServers": {
    "nai-launcher": {
      "command": "/Applications/Aaalice NAI Launcher.app/Contents/MacOS/nai_launcher_mcp"
    }
  }
}''',
      );
    });

    test('claude-desktop does not leak the token', () {
      expect(render(McpClientKind.claudeDesktop), isNot(contains(token)));
    });

    test('AppImage configurations route to the same stdio proxy', () {
      const image = '/opt/Aaalice NAI Launcher.AppImage';
      final config =
          jsonDecode(
                renderMcpClientConfig(
                  McpClientKind.claudeDesktop,
                  endpoint: endpoint,
                  token: token,
                  cliPath: image,
                  viaAppImage: true,
                ),
              )
              as Map<String, dynamic>;
      final entry =
          config['mcpServers']['nai-launcher'] as Map<String, dynamic>;
      final args = entry['args'] as List<dynamic>;
      expect(entry['command'], '/bin/sh');
      expect(args.first, '-c');
      expect(args[1], contains('mktemp -d'));
      expect(args.sublist(3), [image, '--appimage-extract-and-run', '--mcp']);
      final antigravity = jsonDecode(
        renderMcpClientConfig(
          McpClientKind.antigravity,
          endpoint: endpoint,
          token: token,
          cliPath: image,
          viaAppImage: true,
        ),
      );
      expect(antigravity['mcpServers']['nai-launcher'], {
        ...entry,
        'timeoutSeconds': serverEntry(
          McpClientKind.antigravity,
        )['timeoutSeconds'],
      });
      expect(
        renderMcpAgentSetupPrompt(cliPath: image, viaAppImage: true),
        contains("'$image' '--appimage-extract-and-run' '--mcp' print-config"),
      );
    });
  });
}
