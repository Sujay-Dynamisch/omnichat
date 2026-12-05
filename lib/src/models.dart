import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

const _mimeByExt = {
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'heic': 'image/heic',
  'pdf': 'application/pdf',
  'json': 'application/json',
  'csv': 'text/csv',
  'md': 'text/markdown',
  'html': 'text/html',
};

const _textExts = {
  'txt',
  'md',
  'csv',
  'json',
  'yaml',
  'yml',
  'xml',
  'html',
  'css',
  'js',
  'ts',
  'dart',
  'py',
  'java',
  'kt',
  'swift',
  'go',
  'rs',
  'c',
  'cpp',
  'h',
  'cs',
  'rb',
  'php',
  'sh',
  'sql',
  'log',
  'ini',
  'toml',
  'env',
  'gradle',
  'tsx',
  'jsx',
};

/// A file attached to a message: an image, PDF or text file.
class ChatAttachment {
  /// Creates an attachment. [mimeType] is guessed from [name] when omitted.
  ChatAttachment({required this.name, required this.bytes, String? mimeType})
    : mimeType = mimeType ?? guessMimeType(name);

  /// File name, e.g. `receipt.png`.
  final String name;

  /// MIME type, e.g. `image/png`.
  final String mimeType;

  /// File contents. Not saved with the conversation history.
  final Uint8List? bytes;

  /// Lower-case extension without the dot.
  String get extension =>
      name.contains('.') ? name.split('.').last.toLowerCase() : '';

  /// Whether this is an image models can look at.
  bool get isImage => mimeType.startsWith('image/');

  /// Whether this is a PDF.
  bool get isPdf => mimeType == 'application/pdf';

  /// Whether the contents are plain text (code, markdown, CSV, ...).
  bool get isText =>
      mimeType.startsWith('text/') ||
      mimeType == 'application/json' ||
      _textExts.contains(extension);

  /// Base64 of [bytes], for APIs that take inline data.
  String get base64Data => base64Encode(bytes ?? Uint8List(0));

  /// [bytes] decoded as UTF-8 text (invalid bytes are replaced).
  String get text => utf8.decode(bytes ?? Uint8List(0), allowMalformed: true);

  /// Guesses a MIME type from a file name.
  static String guessMimeType(String name) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    return _mimeByExt[ext] ??
        (_textExts.contains(ext) ? 'text/plain' : 'application/octet-stream');
  }

  /// Serializes the name and type only; file bytes are not persisted.
  Map<String, dynamic> toJson() => {'name': name, 'mimeType': mimeType};

  /// Deserializes from [toJson] output (without bytes).
  factory ChatAttachment.fromJson(Map<String, dynamic> json) => ChatAttachment(
    name: json['name'] as String,
    mimeType: json['mimeType'] as String?,
    bytes: null,
  );
}

/// Who wrote a message.
enum ChatRole {
  /// The person using the app.
  user,

  /// The AI model.
  assistant,
}

/// The lifecycle of a message.
enum MessageStatus {
  /// The assistant is still streaming this message.
  streaming,

  /// The message is complete.
  done,

  /// Generation failed; [ChatMessage.error] says why.
  error,

  /// The user stopped generation early.
  stopped,
}

final _random = Random();

/// Creates a short unique id.
String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
    '${_random.nextInt(1 << 20).toRadixString(36)}';

/// A single chat message.
class ChatMessage {
  /// Creates a message. [id] and [createdAt] default to fresh values.
  ChatMessage({
    required this.role,
    this.content = '',
    this.status = MessageStatus.done,
    this.error,
    this.attachments = const [],
    String? id,
    DateTime? createdAt,
  }) : id = id ?? newId(),
       createdAt = createdAt ?? DateTime.now();

  /// Files the user attached to this message.
  final List<ChatAttachment> attachments;

  /// Unique id.
  final String id;

  /// Who wrote it.
  final ChatRole role;

  /// Markdown text. Grows while [status] is [MessageStatus.streaming].
  String content;

  /// Current status.
  MessageStatus status;

  /// Error description when [status] is [MessageStatus.error].
  String? error;

  /// When the message was created.
  final DateTime createdAt;

  /// Serializes to JSON.
  Map<String, dynamic> toJson() => {
    'id': id,
    'role': role.name,
    'content': content,
    'status': status == MessageStatus.streaming ? 'stopped' : status.name,
    'error': ?error,
    if (attachments.isNotEmpty)
      'attachments': [for (final a in attachments) a.toJson()],
    'createdAt': createdAt.toIso8601String(),
  };

  /// Deserializes from [toJson] output.
  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id'] as String,
    role: ChatRole.values.byName(json['role'] as String),
    content: json['content'] as String? ?? '',
    status: MessageStatus.values.byName(json['status'] as String? ?? 'done'),
    error: json['error'] as String?,
    attachments: [
      for (final a in json['attachments'] as List? ?? const [])
        ChatAttachment.fromJson((a as Map).cast<String, dynamic>()),
    ],
    createdAt: DateTime.parse(json['createdAt'] as String),
  );
}

/// A conversation: an ordered list of messages with a title.
class Conversation {
  /// Creates a conversation.
  Conversation({
    String? id,
    this.title = 'New chat',
    List<ChatMessage>? messages,
    DateTime? updatedAt,
  }) : id = id ?? newId(),
       messages = messages ?? [],
       updatedAt = updatedAt ?? DateTime.now();

  /// Unique id.
  final String id;

  /// Title shown in the sidebar.
  String title;

  /// Messages, oldest first.
  final List<ChatMessage> messages;

  /// Last time this conversation changed.
  DateTime updatedAt;

  /// Serializes to JSON.
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'updatedAt': updatedAt.toIso8601String(),
    'messages': [for (final m in messages) m.toJson()],
  };

  /// Deserializes from [toJson] output.
  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
    id: json['id'] as String,
    title: json['title'] as String? ?? 'New chat',
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    messages: [
      for (final m in json['messages'] as List? ?? const [])
        ChatMessage.fromJson((m as Map).cast<String, dynamic>()),
    ],
  );
}
