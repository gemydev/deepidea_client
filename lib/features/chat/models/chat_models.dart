/// Models for the Customer Chat API (`MyPortalStoreAPI/Chat`) and its SignalR events.
library;

import '../../../core/utils/formatter/date_format.dart';

int _int(dynamic v) => v is int ? v : int.tryParse('${v ?? ''}') ?? 0;

int? _intOrNull(dynamic v) => v == null ? null : (v is int ? v : int.tryParse('$v'));

String? _str(dynamic v) => v?.toString();

bool _bool(dynamic v) => v == true || v?.toString().toLowerCase() == 'true';

/// `createdDate` comes in the site's server time without an offset, so it is parsed as local time.
DateTime _date(dynamic v) => parseServerDate('${v ?? ''}') ?? DateTime.now();

/// A chat participant. Ownership must be checked with [id] and [userType] together,
/// because a client id can equal an employee id.
class ChatUser {
  final int id;
  final String userType;
  final String name;
  final int? websiteId;

  const ChatUser({required this.id, required this.userType, required this.name, this.websiteId});

  factory ChatUser.fromJson(Map<String, dynamic> json) => ChatUser(
        id: _int(json['id']),
        userType: _str(json['userType']) ?? '',
        name: _str(json['name']) ?? '',
        websiteId: _intOrNull(json['websiteId']),
      );

  bool isSame(int otherId, String? otherType) =>
      id == otherId && userType.toLowerCase() == (otherType ?? '').toLowerCase();
}

class ChatConversation {
  final int conversationId;
  final DateTime? lastMessageTime;
  final ChatUser? firstUser;
  final ChatUser? secondUser;
  final String? lastMessage;
  final int unreadCount;

  const ChatConversation({
    required this.conversationId,
    this.lastMessageTime,
    this.firstUser,
    this.secondUser,
    this.lastMessage,
    this.unreadCount = 0,
  });

  factory ChatConversation.fromJson(Map<String, dynamic> json) => ChatConversation(
        conversationId: _int(json['conversationId']),
        lastMessageTime:
            json['lastMessageTime'] == null ? null : parseServerDate('${json['lastMessageTime']}'),
        firstUser: json['firstUser'] is Map
            ? ChatUser.fromJson(Map<String, dynamic>.from(json['firstUser']))
            : null,
        secondUser: json['secondUser'] is Map
            ? ChatUser.fromJson(Map<String, dynamic>.from(json['secondUser']))
            : null,
        lastMessage: _str(json['lastMessage']),
        unreadCount: _int(json['unreadCount']),
      );

  /// The participant that is not [me] (the support employee for a client).
  ChatUser? otherThan(ChatUser me) {
    if (firstUser != null && !firstUser!.isSame(me.id, me.userType)) return firstUser;
    return secondUser;
  }
}

/// Local delivery state of a message shown in the app.
enum ChatSendStatus { sent, sending, failed }

class ChatMessage {
  /// Server id. Local messages that are not saved yet use a negative id.
  final int autoId;
  final int conversationId;
  final String? clientMessageId;
  final int senderId;
  final String senderName;
  final String senderType;
  final int receiverId;
  final String receiverType;
  final String content;
  final DateTime createdDate;
  final bool isRead;
  final bool isFile;
  final int? fileId;
  final String? fileName;
  final String? fileType;
  final int? replyToMessageId;
  final String? attachmentUrl;
  final ChatSendStatus status;

  /// Path of a picked file that still has to be uploaded (pending attachments only).
  final String? localFilePath;

  const ChatMessage({
    required this.autoId,
    required this.conversationId,
    this.clientMessageId,
    required this.senderId,
    required this.senderName,
    required this.senderType,
    required this.receiverId,
    required this.receiverType,
    required this.content,
    required this.createdDate,
    this.isRead = false,
    this.isFile = false,
    this.fileId,
    this.fileName,
    this.fileType,
    this.replyToMessageId,
    this.attachmentUrl,
    this.status = ChatSendStatus.sent,
    this.localFilePath,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        autoId: _int(json['autoId']),
        conversationId: _int(json['conversationId']),
        clientMessageId: _str(json['clientMessageId']),
        senderId: _int(json['senderId']),
        senderName: _str(json['senderName']) ?? '',
        senderType: _str(json['senderType']) ?? (_bool(json['isEmpSender']) ? 'Employee' : 'Client'),
        receiverId: _int(json['receiverId']),
        receiverType:
            _str(json['receiverType']) ?? (_bool(json['isEmpReceiver']) ? 'Employee' : 'Client'),
        content: _str(json['content']) ?? '',
        createdDate: _date(json['createdDate']),
        isRead: _bool(json['isRead']),
        isFile: _bool(json['isFile']),
        fileId: _intOrNull(json['fileId']),
        fileName: _str(json['fileName']),
        fileType: _str(json['fileType']),
        replyToMessageId: _intOrNull(json['replyToMessageId']),
        attachmentUrl: _str(json['attachmentUrl']),
      );

  bool get isPending => status != ChatSendStatus.sent;

  bool get isImage {
    final type = (fileType ?? '').toLowerCase();
    final name = (fileName ?? localFilePath ?? '').toLowerCase();
    return type.startsWith('image/') ||
        ['.jpg', '.jpeg', '.png', '.gif', '.webp'].any(name.endsWith);
  }

  ChatMessage copyWith({ChatSendStatus? status, bool? isRead, String? content}) => ChatMessage(
        autoId: autoId,
        conversationId: conversationId,
        clientMessageId: clientMessageId,
        senderId: senderId,
        senderName: senderName,
        senderType: senderType,
        receiverId: receiverId,
        receiverType: receiverType,
        content: content ?? this.content,
        createdDate: createdDate,
        isRead: isRead ?? this.isRead,
        isFile: isFile,
        fileId: fileId,
        fileName: fileName,
        fileType: fileType,
        replyToMessageId: replyToMessageId,
        attachmentUrl: attachmentUrl,
        status: status ?? this.status,
        localFilePath: localFilePath,
      );
}

class ChatMessagesPage {
  final List<ChatMessage> messages;
  final bool hasMore;
  final int? nextBeforeId;
  final int? nextAfterId;

  const ChatMessagesPage({
    required this.messages,
    required this.hasMore,
    this.nextBeforeId,
    this.nextAfterId,
  });

  factory ChatMessagesPage.fromJson(Map<String, dynamic> json) => ChatMessagesPage(
        messages: (json['messages'] as List? ?? [])
            .whereType<Map>()
            .map((m) => ChatMessage.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        hasMore: _bool(json['hasMore']),
        nextBeforeId: _intOrNull(json['nextBeforeId']),
        nextAfterId: _intOrNull(json['nextAfterId']),
      );
}

class ChatSendResult {
  final ChatMessage message;
  final bool isDuplicate;

  const ChatSendResult({required this.message, required this.isDuplicate});

  factory ChatSendResult.fromJson(Map<String, dynamic> json) => ChatSendResult(
        message: ChatMessage.fromJson(Map<String, dynamic>.from(json['message'] as Map)),
        isDuplicate: _bool(json['isDuplicate']),
      );
}

class ChatUnreadCount {
  final int unreadMessages;
  final int unreadConversations;

  const ChatUnreadCount({required this.unreadMessages, required this.unreadConversations});

  factory ChatUnreadCount.fromJson(Map<String, dynamic> json) => ChatUnreadCount(
        unreadMessages: _int(json['unreadMessages']),
        unreadConversations: _int(json['unreadConversations']),
      );
}

/// SignalR `MessagesRead`: the other side read messages up to [throughMessageId].
class ChatReadEvent {
  final int conversationId;
  final int readerId;
  final String readerType;
  final int throughMessageId;

  const ChatReadEvent({
    required this.conversationId,
    required this.readerId,
    required this.readerType,
    required this.throughMessageId,
  });

  factory ChatReadEvent.fromJson(Map<String, dynamic> json) => ChatReadEvent(
        conversationId: _int(json['conversationId']),
        readerId: _int(json['readerId']),
        readerType: _str(json['readerType']) ?? (_bool(json['isEmpReader']) ? 'Employee' : 'Client'),
        throughMessageId: _int(json['throughMessageId']),
      );
}

/// SignalR `Typing`.
class ChatTypingEvent {
  final int conversationId;
  final int senderId;
  final String senderType;
  final bool isTyping;

  const ChatTypingEvent({
    required this.conversationId,
    required this.senderId,
    required this.senderType,
    required this.isTyping,
  });

  factory ChatTypingEvent.fromJson(Map<String, dynamic> json) => ChatTypingEvent(
        conversationId: _int(json['conversationId']),
        senderId: _int(json['senderId']),
        senderType: _str(json['senderType']) ?? (_bool(json['isEmpSender']) ? 'Employee' : 'Client'),
        isTyping: _bool(json['isTyping']),
      );
}

/// SignalR `MessageUpdated`: a message was edited or deleted in the internal chat.
class ChatMessageUpdatedEvent {
  final int conversationId;
  final int messageId;
  final bool isTrash;

  const ChatMessageUpdatedEvent({
    required this.conversationId,
    required this.messageId,
    required this.isTrash,
  });

  factory ChatMessageUpdatedEvent.fromJson(Map<String, dynamic> json) => ChatMessageUpdatedEvent(
        conversationId: _int(json['conversationId']),
        messageId: _int(json['messageId'] ?? json['autoId']),
        isTrash: _bool(json['isTrash']),
      );
}
