import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'chat_provider.dart';

/// OpenAI Chat Completions, and any OpenAI-compatible API: OpenRouter, Groq,
/// Together, Ollama (`http://localhost:11434/v1`), LM Studio, or your own proxy.
///
/// For production apps, point [baseUrl] at your own backend and leave
/// [apiKey] null, so the key never ships inside the app.
class OpenAIProvider extends ChatProvider {
  /// Creates an OpenAI-compatible provider.
  OpenAIProvider({
    this.apiKey,
    this.baseUrl = 'https://api.openai.com/v1',
    this.models = const ['gpt-4o-mini', 'gpt-4o'],
    this.name = 'OpenAI',
    this.headers = const {},
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// API key sent as a bearer token. Leave null when using a proxy.
  final String? apiKey;

  /// Base URL of the API, without the trailing `/chat/completions`.
  final String baseUrl;

  @override
  final List<String> models;

  @override
  final String name;

  /// Extra headers sent with every request.
  final Map<String, String> headers;

  final http.Client _client;

  @override
  Stream<String> streamReply(
    List<ChatMessage> history, {
    required String model,
    String? systemPrompt,
  }) async* {
    final request = http.Request('POST', Uri.parse('$baseUrl/chat/completions'))
      ..headers.addAll({
        'content-type': 'application/json',
        if (apiKey != null) 'authorization': 'Bearer $apiKey',
        ...headers,
      })
      ..body = jsonEncode({
        'model': model,
        'stream': true,
        'messages': [
          if (systemPrompt != null) {'role': 'system', 'content': systemPrompt},
          for (final m in history)
            {'role': m.role.name, 'content': _content(m)},
        ],
      });
    await for (final data in sseData(_client, request)) {
      final choices = (jsonDecode(data) as Map)['choices'] as List?;
      final delta = choices?.isNotEmpty == true
          ? ((choices!.first as Map)['delta'] as Map?)
          : null;
      final text = delta?['content'];
      if (text is String && text.isNotEmpty) yield text;
    }
  }

  static Object _content(ChatMessage m) {
    if (m.attachments.isEmpty) return m.content;
    return [
      for (final a in m.attachments)
        if (a.bytes != null && a.isImage)
          {
            'type': 'image_url',
            'image_url': {'url': 'data:${a.mimeType};base64,${a.base64Data}'},
          }
        else if (a.bytes != null && a.isPdf)
          {
            'type': 'file',
            'file': {
              'filename': a.name,
              'file_data': 'data:application/pdf;base64,${a.base64Data}',
            },
          }
        else
          {'type': 'text', 'text': attachmentAsText(a)},
      if (m.content.isNotEmpty) {'type': 'text', 'text': m.content},
    ];
  }
}

/// Anthropic Messages API (Claude models).
class AnthropicProvider extends ChatProvider {
  /// Creates an Anthropic provider.
  AnthropicProvider({
    this.apiKey,
    this.baseUrl = 'https://api.anthropic.com/v1',
    this.models = const [
      'claude-sonnet-5-5',
      'claude-haiku-5-5',
      'claude-opus-5-5',
    ],
    this.maxTokens = 4096,
    this.headers = const {},
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// API key. Leave null when [baseUrl] points at your own proxy.
  final String? apiKey;

  /// Base URL of the API, without the trailing `/messages`.
  final String baseUrl;

  @override
  final List<String> models;

  @override
  String get name => 'Anthropic';

  /// Maximum tokens per reply.
  final int maxTokens;

  /// Extra headers sent with every request.
  final Map<String, String> headers;

  final http.Client _client;

  @override
  Stream<String> streamReply(
    List<ChatMessage> history, {
    required String model,
    String? systemPrompt,
  }) async* {
    final request = http.Request('POST', Uri.parse('$baseUrl/messages'))
      ..headers.addAll({
        'content-type': 'application/json',
        'anthropic-version': '2023-06-01',
        if (apiKey != null) ...{
          'x-api-key': apiKey!,
          // Required by Anthropic for direct calls from a browser (Flutter web).
          'anthropic-dangerous-direct-browser-access': 'true',
        },
        ...headers,
      })
      ..body = jsonEncode({
        'model': model,
        'max_tokens': maxTokens,
        'stream': true,
        'system': ?systemPrompt,
        'messages': [
          for (final m in history)
            {'role': m.role.name, 'content': _content(m)},
        ],
      });
    await for (final data in sseData(_client, request)) {
      final event = jsonDecode(data) as Map;
      if (event['type'] == 'error') {
        throw ChatProviderException('${(event['error'] as Map?)?['message']}');
      }
      final delta = event['delta'];
      if (event['type'] == 'content_block_delta' &&
          delta is Map &&
          delta['text'] is String) {
        yield delta['text'] as String;
      }
    }
  }

  static Object _content(ChatMessage m) {
    if (m.attachments.isEmpty) return m.content;
    Map<String, dynamic> source(ChatAttachment a) => {
      'type': 'base64',
      'media_type': a.mimeType,
      'data': a.base64Data,
    };
    return [
      for (final a in m.attachments)
        if (a.bytes != null && a.isImage)
          {'type': 'image', 'source': source(a)}
        else if (a.bytes != null && a.isPdf)
          {'type': 'document', 'source': source(a)}
        else
          {'type': 'text', 'text': attachmentAsText(a)},
      if (m.content.isNotEmpty) {'type': 'text', 'text': m.content},
    ];
  }
}

/// Google Gemini API.
class GeminiProvider extends ChatProvider {
  /// Creates a Gemini provider.
  GeminiProvider({
    this.apiKey,
    this.baseUrl = 'https://generativelanguage.googleapis.com/v1beta',
    this.models = const ['gemini-2.5-flash', 'gemini-2.5-pro'],
    this.headers = const {},
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// API key. Leave null when [baseUrl] points at your own proxy.
  final String? apiKey;

  /// Base URL of the API.
  final String baseUrl;

  @override
  final List<String> models;

  @override
  String get name => 'Gemini';

  /// Extra headers sent with every request.
  final Map<String, String> headers;

  final http.Client _client;

  @override
  Stream<String> streamReply(
    List<ChatMessage> history, {
    required String model,
    String? systemPrompt,
  }) async* {
    final uri = Uri.parse(
      '$baseUrl/models/$model:streamGenerateContent?alt=sse',
    );
    final request = http.Request('POST', uri)
      ..headers.addAll({
        'content-type': 'application/json',
        'x-goog-api-key': ?apiKey,
        ...headers,
      })
      ..body = jsonEncode({
        if (systemPrompt != null)
          'systemInstruction': {
            'parts': [
              {'text': systemPrompt},
            ],
          },
        'contents': [
          for (final m in history)
            {
              'role': m.role == ChatRole.user ? 'user' : 'model',
              'parts': [
                for (final a in m.attachments)
                  if (a.bytes != null && (a.isImage || a.isPdf))
                    {
                      'inline_data': {
                        'mime_type': a.mimeType,
                        'data': a.base64Data,
                      },
                    }
                  else
                    {'text': attachmentAsText(a)},
                if (m.content.isNotEmpty || m.attachments.isEmpty)
                  {'text': m.content},
              ],
            },
        ],
      });
    await for (final data in sseData(_client, request)) {
      final candidates = (jsonDecode(data) as Map)['candidates'] as List?;
      final parts = candidates?.isNotEmpty == true
          ? (((candidates!.first as Map)['content'] as Map?)?['parts'] as List?)
          : null;
      for (final p in parts ?? const []) {
        final text = (p as Map)['text'];
        if (text is String && text.isNotEmpty) yield text;
      }
    }
  }
}

/// A provider that needs no API key: it streams canned markdown replies.
/// Useful for demos, screenshots, widget tests and offline development.
class DemoProvider extends ChatProvider {
  /// Creates a demo provider. [delay] is the pause between streamed words.
  DemoProvider({this.delay = const Duration(milliseconds: 25)});

  /// Pause between streamed words.
  final Duration delay;

  @override
  String get name => 'Demo';

  @override
  List<String> get models => const ['demo-fast', 'demo-smart'];

  @override
  Stream<String> streamReply(
    List<ChatMessage> history, {
    required String model,
    String? systemPrompt,
  }) async* {
    final last = history.last;
    final prompt = last.content.trim();
    final shown = prompt.length > 80 ? '${prompt.substring(0, 80)}...' : prompt;
    final files = last.attachments.isEmpty
        ? ''
        : '\nYou attached ${last.attachments.map((a) => '`${a.name}`').join(', ')}. '
              'Real providers receive images and PDFs as files, and text files as text.\n';
    final reply =
        '''
You asked: **${shown.isEmpty ? '(no text)' : shown}**
$files
This is a demo reply from `$model`, streamed word by word, so you can try the UI without an API key. Markdown renders out of the box:

- **Bold**, *italic* and `inline code`
- Lists and tables
- Code blocks with a copy button

```dart
OmniChat(provider: OpenAIProvider(baseUrl: 'https://your-proxy.dev/v1'));
```

Swap `DemoProvider` for `OpenAIProvider`, `AnthropicProvider` or `GeminiProvider` to talk to a real model.''';
    for (final word in reply.split(RegExp(r'(?<= )'))) {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      yield word;
    }
  }
}
