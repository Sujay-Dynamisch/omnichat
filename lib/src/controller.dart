import 'dart:async';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'providers/chat_provider.dart';
import 'store.dart';

/// Holds chat state and talks to the [ChatProvider].
///
/// [OmniChat] creates one automatically. Create your own to drive the chat
/// from outside the widget (e.g. send a prompt from a button elsewhere):
///
/// ```dart
/// final controller = OmniChatController(provider: DemoProvider());
/// OmniChat(controller: controller);
/// controller.send('Summarize this page');
/// ```
class OmniChatController extends ChangeNotifier {
  /// Creates a controller. Saved conversations load from [store] right away.
  OmniChatController({
    required ChatProvider provider,
    ChatStore? store,
    this.systemPrompt,
    String? model,
  }) : _provider = provider,
       store = store ?? LocalChatStore(),
       _model = model ?? provider.models.first {
    _ready = _load();
  }

  /// Where conversations are saved.
  final ChatStore store;

  /// Instructions sent to the model with every request.
  String? systemPrompt;

  ChatProvider _provider;
  String _model;
  final List<Conversation> _conversations = [];
  Conversation? _current;
  StreamSubscription<String>? _sub;
  late final Future<void> _ready;
  bool _disposed = false;

  /// Completes when saved conversations have loaded.
  Future<void> get ready => _ready;

  /// The active provider.
  ChatProvider get provider => _provider;

  /// Switches provider (and resets the model to its default).
  set provider(ChatProvider value) {
    _provider = value;
    _model = value.models.first;
    _notify();
  }

  /// The selected model.
  String get model => _model;

  /// Selects a model.
  set model(String value) {
    _model = value;
    _notify();
  }

  /// All conversations, most recently updated first.
  List<Conversation> get conversations => List.unmodifiable(
    [..._conversations]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
  );

  /// The open conversation, or null for a fresh, empty chat.
  Conversation? get current => _current;

  /// Messages of the open conversation.
  List<ChatMessage> get messages => _current?.messages ?? const [];

  /// Whether a reply is streaming.
  bool get isGenerating => _sub != null;

  Future<void> _load() async {
    _conversations.addAll(await store.load());
    _notify();
  }

  /// Sends [text] (and any [attachments]) as the user and streams the
  /// assistant's reply.
  Future<void> send(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) async {
    final prompt = text.trim();
    if ((prompt.isEmpty && attachments.isEmpty) || isGenerating) return;
    await _ready;
    final convo = _current ??= Conversation(
      title: _titleFrom(prompt.isNotEmpty ? prompt : attachments.first.name),
    );
    if (!_conversations.contains(convo)) _conversations.add(convo);
    convo.messages.add(
      ChatMessage(
        role: ChatRole.user,
        content: prompt,
        attachments: List.of(attachments),
      ),
    );
    _generate(convo);
  }

  /// Regenerates the last assistant reply.
  void regenerate() {
    final convo = _current;
    if (convo == null || isGenerating) return;
    if (convo.messages.isNotEmpty &&
        convo.messages.last.role == ChatRole.assistant) {
      convo.messages.removeLast();
    }
    if (convo.messages.isEmpty) return;
    _generate(convo);
  }

  /// Replaces the user message [messageId] with [newText], drops everything
  /// after it, and asks again.
  void editAndResend(String messageId, String newText) {
    final convo = _current;
    if (convo == null || isGenerating || newText.trim().isEmpty) return;
    final i = convo.messages.indexWhere((m) => m.id == messageId);
    if (i < 0 || convo.messages[i].role != ChatRole.user) return;
    final attachments = convo.messages[i].attachments;
    convo.messages
      ..removeRange(i, convo.messages.length)
      ..add(
        ChatMessage(
          role: ChatRole.user,
          content: newText.trim(),
          attachments: attachments,
        ),
      );
    _generate(convo);
  }

  /// Stops the streaming reply, keeping what arrived so far.
  void stop() {
    _sub?.cancel();
    _sub = null;
    final last = messages.isEmpty ? null : messages.last;
    if (last?.status == MessageStatus.streaming) {
      last!.status = MessageStatus.stopped;
    }
    _persist();
  }

  /// Opens a fresh, empty chat.
  void newChat() {
    if (isGenerating) stop();
    _current = null;
    _notify();
  }

  /// Opens the conversation with [id].
  void select(String id) {
    if (isGenerating) stop();
    _current = _conversations.firstWhere((c) => c.id == id);
    _notify();
  }

  /// Renames the conversation with [id].
  void rename(String id, String title) {
    if (title.trim().isEmpty) return;
    _conversations.firstWhere((c) => c.id == id).title = title.trim();
    _persist();
  }

  /// Deletes the conversation with [id].
  void delete(String id) {
    if (_current?.id == id) newChat();
    _conversations.removeWhere((c) => c.id == id);
    _persist();
  }

  void _generate(Conversation convo) {
    final history = List<ChatMessage>.of(convo.messages);
    final reply = ChatMessage(
      role: ChatRole.assistant,
      status: MessageStatus.streaming,
    );
    convo
      ..messages.add(reply)
      ..updatedAt = DateTime.now();

    Stream<String> stream;
    try {
      stream = _provider.streamReply(
        history,
        model: _model,
        systemPrompt: systemPrompt,
      );
    } on Object catch (e) {
      stream = Stream.error(e);
    }
    _sub = stream.listen(
      (chunk) {
        reply.content += chunk;
        _notify();
      },
      onError: (Object e) {
        reply
          ..status = MessageStatus.error
          ..error = '$e';
        _sub = null;
        _persist();
      },
      onDone: () {
        if (reply.status == MessageStatus.streaming) {
          reply.status = MessageStatus.done;
        }
        _sub = null;
        _persist();
      },
      cancelOnError: true,
    );
    // Notify only after subscribing, so listeners already see isGenerating.
    _notify();
  }

  static String _titleFrom(String prompt) {
    final line = prompt.split('\n').first.trim();
    return line.length <= 40 ? line : '${line.substring(0, 40).trim()}...';
  }

  void _persist() {
    _notify();
    store.save(_conversations);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    super.dispose();
  }
}
