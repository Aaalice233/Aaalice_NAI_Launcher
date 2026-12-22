import 'dart:convert';

import '../../constants/community_links.dart';
import '../mcp_server_constants.dart';

/// Setup steps the snippets point a user or an agent at.
const String mcpDocsUrl =
    '${CommunityLinks.github}/blob/main/docs/mcp_server.md';

/// Environment variable Codex reads the bearer token from.
const String mcpTokenEnvironmentVariable = 'NAI_LAUNCHER_MCP_TOKEN';

/// MCP clients the launcher can hand a ready-to-paste configuration to.
enum McpClientKind {
  claudeCode('claude-code'),
  codex('codex'),
  cursor('cursor'),
  cherryStudio('cherry-studio'),
  pi('pi'),
  antigravity('antigravity'),
  claudeDesktop('claude-desktop');

  const McpClientKind(this.cliName);

  /// Name accepted on the command line and shown in the settings UI.
  final String cliName;

  /// Whether the rendered snippet launches the bundled stdio proxy instead of
  /// embedding the HTTP endpoint and bearer token directly.
  bool get usesStdioProxy =>
      this == McpClientKind.antigravity || this == McpClientKind.claudeDesktop;

  static McpClientKind? fromCliName(String name) {
    for (final kind in values) {
      if (kind.cliName == name) {
        return kind;
      }
    }
    return null;
  }
}

const JsonEncoder _prettyJson = JsonEncoder.withIndent('  ');

// The AppImage runtime reuses an extraction directory for the same file.
// Give each proxy its own directory so cleanup cannot remove the GUI's files.
const _appImageMcpCommand = '/bin/sh';
const _appImageMcpScript =
    r'''tmpdir=$(mktemp -d) || exit 1; trap 'rm -rf -- "$tmpdir"' EXIT; TMPDIR="$tmpdir" "$@"''';

List<String> _appImageMcpArgs(String image) => [
  '-c',
  _appImageMcpScript,
  'nai-launcher-mcp',
  image,
  '--appimage-extract-and-run',
  '--mcp',
];

String _shellQuote(String value) => "'${value.replaceAll("'", "'\\''")}'";

/// Clients must outwait the in-app approval window, or they give up before the
/// user can confirm the call.
final Duration _clientCallTimeout = McpServerDefaults.approvalTimeout * 2;

/// Renders the prompt a user hands to an agent so it configures its own host.
///
/// The bundled CLI resolves the endpoint and token from the discovery file, so
/// the prompt carries no credentials into the agent's model context.
String renderMcpAgentSetupPrompt({
  required String cliPath,
  bool viaAppImage = false,
}) {
  final command = viaAppImage
      ? [
          _appImageMcpCommand,
          ..._appImageMcpArgs(cliPath).map(_shellQuote),
        ].join(' ')
      : '"$cliPath"';
  return '''
Configure this agent to use the NAI Launcher MCP server.

1. Run: $command print-config <your client>
   Run it without a client argument to see the supported names.
   It resolves the running launcher's endpoint and token by itself, so no
   credentials are needed in this prompt.
2. Merge the printed snippet into your own MCP configuration file. See
   $mcpDocsUrl if you are unsure where that file lives.
3. Restart, then confirm the "${McpServerDefaults.serverName}" server lists its tools.

If the command fails, the launcher is not running or its MCP server is off.
Report that instead of inventing a configuration.''';
}

/// Renders the snippet a user pastes into [kind] to reach this launcher.
///
/// [cliPath] is the absolute path of the bundled stdio proxy and is used by
/// clients whose recommended setup runs through `nai_launcher_mcp` (for
/// stdio-only hosts or automatic discovery-file lookup and session recovery).
String renderMcpClientConfig(
  McpClientKind kind, {
  required Uri endpoint,
  required String token,
  required String cliPath,
  bool viaAppImage = false,
}) {
  const name = McpServerDefaults.serverName;
  switch (kind) {
    case McpClientKind.claudeCode:
      return 'claude mcp add --transport http $name $endpoint '
          '--header "Authorization: Bearer $token"';
    case McpClientKind.codex:
      return 'codex mcp add $name --url $endpoint '
          '--bearer-token-env-var $mcpTokenEnvironmentVariable\n'
          '$mcpTokenEnvironmentVariable=$token';
    case McpClientKind.cursor:
      return _prettyJson.convert({
        'mcpServers': {
          name: {
            'url': endpoint.toString(),
            'headers': {'Authorization': 'Bearer $token'},
          },
        },
      });
    case McpClientKind.cherryStudio:
      return _prettyJson.convert({
        'mcpServers': {
          name: {
            'name': 'NAI Launcher',
            'type': 'streamableHttp',
            'baseUrl': endpoint.toString(),
            'headers': {'Authorization': 'Bearer $token'},
            'timeout': _clientCallTimeout.inSeconds,
          },
        },
      });
    case McpClientKind.pi:
      // Built-in MCP (Pi 0.99+) skips OAuth discovery when Authorization is set
      // and expects per-request timeout in seconds.
      return _prettyJson.convert({
        'mcpServers': {
          name: {
            'url': endpoint.toString(),
            'headers': {'Authorization': 'Bearer $token'},
            'timeout': _clientCallTimeout.inSeconds,
          },
        },
      });
    case McpClientKind.antigravity:
      return _prettyJson.convert({
        'mcpServers': {
          name: {
            'command': cliPath,
            'timeoutSeconds': _clientCallTimeout.inSeconds,
          },
        },
      });
    case McpClientKind.claudeDesktop:
      return _prettyJson.convert({
        'mcpServers': {
          name: {
            'command': viaAppImage ? _appImageMcpCommand : cliPath,
            if (viaAppImage) 'args': _appImageMcpArgs(cliPath),
          },
        },
      });
  }
}
