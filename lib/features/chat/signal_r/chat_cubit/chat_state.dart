import '../../models/chat_models.dart';

enum ChatStatus { loading, ready, error }

class ChatState {
  final ChatStatus status;
  final String? error;
  final ChatUser? me;
  final ChatConversation? conversation;

  /// Saved messages sorted by `autoId`, followed by local pending/failed messages.
  final List<ChatMessage> messages;
  final bool hasOlder;
  final bool loadingOlder;
  final bool otherTyping;
  final ChatMessage? replyTo;

  const ChatState({
    this.status = ChatStatus.loading,
    this.error,
    this.me,
    this.conversation,
    this.messages = const [],
    this.hasOlder = false,
    this.loadingOlder = false,
    this.otherTyping = false,
    this.replyTo,
  });

  ChatUser? get supportUser => me == null ? null : conversation?.otherThan(me!);

  bool isMine(ChatMessage message) =>
      me != null && (message.isPending || me!.isSame(message.senderId, message.senderType));

  ChatMessage? messageById(int? autoId) {
    if (autoId == null) return null;
    for (final m in messages) {
      if (m.autoId == autoId) return m;
    }
    return null;
  }

  ChatState copyWith({
    ChatStatus? status,
    String? error,
    ChatUser? me,
    ChatConversation? conversation,
    List<ChatMessage>? messages,
    bool? hasOlder,
    bool? loadingOlder,
    bool? otherTyping,
    ChatMessage? replyTo,
    bool clearReply = false,
  }) =>
      ChatState(
        status: status ?? this.status,
        error: error ?? this.error,
        me: me ?? this.me,
        conversation: conversation ?? this.conversation,
        messages: messages ?? this.messages,
        hasOlder: hasOlder ?? this.hasOlder,
        loadingOlder: loadingOlder ?? this.loadingOlder,
        otherTyping: otherTyping ?? this.otherTyping,
        replyTo: clearReply ? null : (replyTo ?? this.replyTo),
      );
}
