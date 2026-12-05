import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models.dart';

/// A source of AI responses. Implement this to plug in any backend.
///
/// ```dart
/// class MyProvider extends ChatProvider {
///   @override
///   String get name => 'My backend';
///   @override
///   List<String> get models => ['default'];
///   @override
///   Stream<String> streamReply(List<ChatMessage> history,
///       {required String model, String? systemPrompt}) async* {
///     yield 'Hello!';
///   }
/// }
/// ```
abstract class ChatProvider {
  /// Display name, e.g. `OpenAI`.
  String get name;

  /// Models the user can pick from. The first one is the default.
  List<String> get models;

  /// Streams the assistant reply to [history] as text chunks.
  ///
  /// The last message in [history] is the user's newest message.
  Stream<String> streamReply(
    List<ChatMessage> history, {
    required String model,
    String? systemPrompt,
  });
}

/// Describes [a] as plain text: the contents of a text file, or a short note
/// for files a provider can't read (or whose bytes are no longer in memory).
/// Built-in providers use this for anything that isn't an image or PDF.
String attachmentAsText(ChatAttachment a) {
  if (a.bytes == null) return '[Earlier attachment: ${a.name}]';
  if (a.isText) return 'File: ${a.name}\n```${a.extension}\n${a.text}\n```';
  return '[Attached file: ${a.name} (${a.mimeType}) - this model cannot read it]';
}

/// Thrown when a provider's API returns an error.
class ChatProviderException implements Exception {
  /// Creates an exception with a human-readable [message].
  ChatProviderException(this.message, {this.statusCode});

  /// Human-readable description.
  final String message;

  /// HTTP status code, when available.
  final int? statusCode;

  @override
  String toString() => message;
}

/// Sends [request] and yields the `data:` payloads of a Server-Sent Events
/// response. Shared by the built-in providers.
Stream<String> sseData(http.Client client, http.Request request) async* {
  final response = await client.send(request);
  if (response.statusCode >= 400) {
    final body = await response.stream.bytesToString();
    throw ChatProviderException(
      _errorMessage(body, response.statusCode),
      statusCode: response.statusCode,
    );
  }
  yield* parseSse(response.stream.transform(utf8.decoder));
}

/// Extracts `data:` payloads from a stream of SSE text, skipping `[DONE]`.
Stream<String> parseSse(Stream<String> text) async* {
  var buffer = '';
  await for (final chunk in text) {
    buffer += chunk;
    final lines = buffer.split('\n');
    buffer = lines.removeLast();
    for (final line in lines) {
      final data = _data(line);
      if (data != null) yield data;
    }
  }
  final data = _data(buffer);
  if (data != null) yield data;
}

String? _data(String line) {
  final l = line.trimRight();
  if (!l.startsWith('data:')) return null;
  final payload = l.substring(5).trim();
  return payload.isEmpty || payload == '[DONE]' ? null : payload;
}

String _errorMessage(String body, int status) {
  try {
    final json = jsonDecode(body);
    final error = json is Map ? json['error'] : null;
    final message = error is Map ? error['message'] : error;
    if (message != null) return '$message ($status)';
  } on FormatException {
    // Fall through to the raw body.
  }
  return body.isEmpty ? 'Request failed ($status)' : '$body ($status)';
}
