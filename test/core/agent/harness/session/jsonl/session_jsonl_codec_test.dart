import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/harness/harness_messages.dart';
import 'package:nai_launcher/core/agent/harness/session/jsonl/session_jsonl_codec.dart';

void main() {
  test('round-trips ordered assistant thinking and text blocks', () {
    final message = AssistantMessage(
      content: const [
        AssistantThinkingContent('inspect', signature: 'signed-inspect'),
        AssistantTextContent('answer', signature: 'text-sig'),
        AssistantThinkingContent('verify'),
        ToolCallContent(
          id: 'call-1',
          name: 'tool',
          arguments: {},
          thoughtSignature: 'tool-sig',
        ),
      ],
      stopReason: StopReason.stop,
      provider: 'provider',
      model: 'model',
    );

    final restored = SessionJsonlCodec.decode(
      SessionJsonlCodec.encode(message),
    );

    expect(restored, isA<AssistantMessage>());
    expect((restored as AssistantMessage).content, [
      isA<AssistantThinkingContent>()
          .having((block) => block.thinking, 'thinking', 'inspect')
          .having((block) => block.signature, 'signature', 'signed-inspect'),
      isA<AssistantTextContent>()
          .having((block) => block.text, 'text', 'answer')
          .having((block) => block.signature, 'signature', 'text-sig'),
      isA<AssistantThinkingContent>().having(
        (block) => block.thinking,
        'thinking',
        'verify',
      ),
      isA<ToolCallContent>()
          .having((block) => block.name, 'name', 'tool')
          .having(
            (block) => block.thoughtSignature,
            'thoughtSignature',
            'tool-sig',
          ),
    ]);
    expect(restored.provider, 'provider');
    expect(restored.model, 'model');
  });

  test('round-trips custom resource messages with blocks and details', () {
    const message = HarnessCustomMessage(
      customType: 'agentResourcePrompt',
      display: true,
      blockContent: [
        UserTextContent(
          '<agent-resource-references>{}</agent-resource-references>',
        ),
        UserTextContent('Use this reference'),
        UserImageContent(
          ImageContent(
            source: ImageSource.base64(
              mimeType: 'image/png',
              base64Data: 'AQID',
            ),
          ),
        ),
      ],
      details: {
        'visibleContentOffset': 1,
        'references': [
          {
            'version': 1,
            'kind': 'generatedImage',
            'source': 'generation_history',
            'resourceId': 'image-1',
            'display': {'name': 'Current canvas'},
            'provenance': <String, String>{},
          },
        ],
      },
      timestamp: 123,
    );

    final restored = SessionJsonlCodec.decode(
      SessionJsonlCodec.encode(message),
    );

    expect(restored, isA<HarnessCustomMessage>());
    final custom = restored as HarnessCustomMessage;
    expect(custom.customType, 'agentResourcePrompt');
    expect(custom.display, isTrue);
    expect(custom.timestamp, 123);
    expect(
      custom.content.whereType<UserTextContent>().last.text,
      'Use this reference',
    );
    expect(
      custom.content
          .whereType<UserImageContent>()
          .single
          .image
          .source
          .base64Data,
      'AQID',
    );
    expect((custom.details as Map)['references'], hasLength(1));
  });

  test('round-trips generated image tool results', () {
    final message = ToolResultMessage(
      toolCallId: 'generate-1',
      toolName: 'generate_image',
      content: [
        const ToolResultTextContent('Generated'),
        const ToolResultImageContent(
          ImageContent(
            source: ImageSource.base64(
              mimeType: 'image/png',
              base64Data: 'AQID',
            ),
          ),
        ),
        const ToolResultImageContent(
          ImageContent(source: ImageSource.url(url: 'https://example/image')),
        ),
      ],
    );

    final restored = SessionJsonlCodec.decode(
      SessionJsonlCodec.encode(message),
    );

    expect(restored, isA<ToolResultMessage>());
    final blocks = (restored as ToolResultMessage).content;
    expect(blocks.whereType<ToolResultImageContent>(), hasLength(2));
    expect(
      blocks.whereType<ToolResultImageContent>().first.image.source.base64Data,
      'AQID',
    );
    expect(
      blocks.whereType<ToolResultImageContent>().last.image.source.url,
      'https://example/image',
    );
  });

  test('round-trips UserMessage with URL and base64 images losslessly', () {
    final message = UserMessage(
      content: const [
        UserTextContent('Compare these references'),
        UserImageContent(
          ImageContent(
            source: ImageSource.url(url: 'https://example.com/ref.png'),
          ),
        ),
        UserImageContent(
          ImageContent(
            source: ImageSource.base64(
              mimeType: 'image/png',
              base64Data: 'AQID',
            ),
          ),
        ),
      ],
      timestamp: 456,
    );

    final encoded = SessionJsonlCodec.encode(message);
    final restored = SessionJsonlCodec.decode(encoded);

    expect(restored, isA<UserMessage>());
    final user = restored as UserMessage;
    expect(user.timestamp, 456);
    expect(user.text, 'Compare these references');
    expect(user.images, hasLength(2));
    expect(user.images[0].source.url, 'https://example.com/ref.png');
    expect(user.images[0].source.base64Data, isNull);
    expect(user.images[1].source.mimeType, 'image/png');
    expect(user.images[1].source.base64Data, 'AQID');
    expect(user.images[1].source.url, isNull);
  });

  test(
    'property: round-trips all AgentMessage variants with valid JSON output',
    () {
      final samples = <AgentMessage>[
        UserMessage(content: const [], timestamp: 1),
        UserMessage.text('plain unicode 日本語 🎨', timestamp: 2),
        UserMessage(
          content: const [
            UserImageContent(
              ImageContent(source: ImageSource.url(url: 'https://cdn/1.webp')),
            ),
          ],
          timestamp: 3,
        ),
        UserMessage(
          content: const [
            UserTextContent('dual images'),
            UserImageContent(
              ImageContent(
                source: ImageSource.base64(
                  mimeType: 'image/jpeg',
                  base64Data: '/9j/4AAQ',
                ),
              ),
            ),
            UserImageContent(
              ImageContent(source: ImageSource.url(url: 'https://cdn/2.png')),
            ),
          ],
          timestamp: 4,
        ),
        for (final stopReason in StopReason.values)
          AssistantMessage(
            content: [
              const AssistantThinkingContent('plan', signature: 'sig-t'),
              AssistantTextContent('body-${stopReason.name}', signature: 'sig'),
              ToolCallContent(
                id: 'tc-${stopReason.name}',
                name: 'read',
                arguments: {'path': 'a.txt', 'line': stopReason.index},
                thoughtSignature: 'thought-${stopReason.name}',
              ),
            ],
            stopReason: stopReason,
            errorMessage: stopReason == StopReason.error ? 'boom' : null,
            usage: const Usage(
              input: 10,
              output: 5,
              cacheRead: 2,
              cacheWrite: 1,
              totalTokens: 18,
              cost: Cost(
                input: 0.01,
                output: 0.02,
                cacheRead: 0.001,
                cacheWrite: 0.002,
                total: 0.033,
              ),
            ),
            provider: 'openai',
            model: 'gpt-5',
            thinkingLevel: 'high',
            timestamp: 100 + stopReason.index,
          ),
        ToolResultMessage(
          toolCallId: 'call-url',
          toolName: 'fetch',
          content: const [
            ToolResultTextContent('ok'),
            ToolResultImageContent(
              ImageContent(source: ImageSource.url(url: 'https://cdn/out.png')),
            ),
            ToolResultImageContent(
              ImageContent(
                source: ImageSource.base64(
                  mimeType: 'image/png',
                  base64Data: 'AAAA',
                ),
              ),
            ),
          ],
          details: const {'nested': [1, true, 'x']},
          usage: const Usage(totalTokens: 7),
          addedToolNames: const ['extra_tool'],
          isError: true,
          durationMs: 321,
          timestamp: 200,
        ),
        const HarnessCustomMessage(
          customType: 'promptEnvelope',
          display: true,
          blockContent: [
            UserTextContent('caption'),
            UserImageContent(
              ImageContent(source: ImageSource.url(url: 'https://cdn/c.png')),
            ),
          ],
          details: {'k': 'v'},
          timestamp: 300,
        ),
        const HarnessCustomMessage(
          customType: 'statusNote',
          display: false,
          textContent: 'compact note',
          timestamp: 301,
        ),
      ];

      for (final original in samples) {
        final encoded = SessionJsonlCodec.encode(original);
        final restored = SessionJsonlCodec.decode(encoded);
        expect(restored, isNotNull);
        expect(restored!.role, original.role);
        expect(restored.timestamp, original.timestamp);
        // Re-encoding a decoded message must be idempotent.
        expect(SessionJsonlCodec.encode(restored), equals(encoded));
      }
    },
  );
}
