import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remotely/features/chat/data/api_service.dart';
import 'package:remotely/features/chat/models/chat_models.dart';
import 'package:remotely/features/chat/signal_r/chat_cubit/chat_cubit.dart';
import 'package:remotely/features/chat/signal_r/chat_cubit/chat_state.dart';
import 'package:remotely/features/chat/signal_r/signal_r_service.dart';

// Examples copied from the Customer Chat API guide (v1.0).
const clientMessageJson = {
  'autoId': 123,
  'conversationId': 42,
  'code': 'app:d7713a1b-130b-4cc1-82d6-980086e30656',
  'clientMessageId': 'd7713a1b-130b-4cc1-82d6-980086e30656',
  'senderId': 7,
  'senderName': 'أحمد محمد',
  'isEmpSender': false,
  'senderType': 'Client',
  'receiverId': 7,
  'isEmpReceiver': true,
  'receiverType': 'Employee',
  'content': 'محتاج مساعدة بخصوص طلبي',
  'createdDate': '2026-10-28T12:00:00',
  'isRead': false,
  'isFile': false,
  'fileId': null,
  'fileName': null,
  'filePath': null,
  'fileType': null,
  'replyToMessageId': null,
  'attachmentUrl': null,
};

const employeeMessageJson = {
  'autoId': 124,
  'conversationId': 42,
  'code': '',
  'clientMessageId': null,
  'senderId': 7,
  'senderName': 'سارة - خدمة العملاء',
  'isEmpSender': true,
  'senderType': 'Employee',
  'receiverId': 7,
  'isEmpReceiver': false,
  'receiverType': 'Client',
  'content': 'أهلًا أحمد، ابعتلي رقم الطلب',
  'createdDate': '2026-10-28T12:01:00',
  'isRead': false,
  'isFile': false,
  'fileId': null,
  'fileName': null,
  'filePath': null,
  'fileType': null,
  'replyToMessageId': null,
  'attachmentUrl': null,
};

const conversationJson = {
  'conversationId': 42,
  'lastMessageTime': '2026-10-28T12:01:00',
  'firstUser': {'id': 7, 'userType': 'Client', 'name': 'أحمد محمد'},
  'secondUser': {'id': 7, 'userType': 'Employee', 'name': 'سارة - خدمة العملاء'},
  'lastMessage': 'أهلًا أحمد، ابعتلي رقم الطلب',
  'unreadCount': 1,
};

class FakeApi extends ChatApiService {
  final List<String> sentIds = [];
  final List<int> readThrough = [];
  final List<bool> typing = [];
  bool failNextSend = false;
  int nextId = 200;
  ChatMessagesPage afterPage = const ChatMessagesPage(messages: [], hasMore: false);

  @override
  Future<ChatUser> getIdentity() async =>
      ChatUser.fromJson({'websiteId': 10, 'id': 7, 'userType': 'Client', 'name': 'أحمد محمد'});

  @override
  Future<ChatConversation> openSupportConversation() async =>
      ChatConversation.fromJson(conversationJson);

  @override
  Future<ChatMessagesPage> getMessages(int conversationId,
      {int take = 50, int? beforeId, int? afterId}) async {
    if (afterId != null) return afterPage;
    return ChatMessagesPage.fromJson({
      'messages': [clientMessageJson, employeeMessageJson],
      'hasMore': false,
      'nextBeforeId': 123,
      'nextAfterId': 124,
    });
  }

  @override
  Future<ChatSendResult> sendText(int conversationId,
      {required String clientMessageId, required String content, int? replyToMessageId}) async {
    sentIds.add(clientMessageId);
    if (failNextSend) {
      failNextSend = false;
      throw const ChatApiException('offline');
    }
    return ChatSendResult(
      message: ChatMessage.fromJson({
        ...clientMessageJson,
        'autoId': nextId++,
        'clientMessageId': clientMessageId,
        'content': content,
        'replyToMessageId': replyToMessageId,
      }),
      isDuplicate: false,
    );
  }

  @override
  Future<int> markRead(int conversationId, int throughMessageId) async {
    readThrough.add(throughMessageId);
    return 1;
  }

  @override
  Future<void> setTyping(int conversationId, bool isTyping) async => typing.add(isTyping);
}

class FakeHub extends ChatHubService {
  @override
  Future<void> connect() async {}
  @override
  Future<void> joinConversation(int conversationId) async {}
  @override
  Future<void> leaveConversation(int conversationId) async {}
  @override
  Future<void> disconnect() async {}
}

void main() {
  group('models', () {
    test('parses a messages page and a send result', () {
      final page = ChatMessagesPage.fromJson({
        'messages': [clientMessageJson, employeeMessageJson],
        'hasMore': false,
        'nextBeforeId': 123,
        'nextAfterId': 124,
      });
      expect(page.messages.map((m) => m.autoId), [123, 124]);
      expect(page.messages.last.senderType, 'Employee');
      expect(page.nextAfterId, 124);

      final result = ChatSendResult.fromJson({'message': clientMessageJson, 'isDuplicate': true});
      expect(result.isDuplicate, isTrue);
      expect(result.message.clientMessageId, 'd7713a1b-130b-4cc1-82d6-980086e30656');
    });

    test('parses attachment and event payloads', () {
      final file = ChatMessage.fromJson({
        ...clientMessageJson,
        'isFile': true,
        'fileName': 'invoice.pdf',
        'fileType': 'application/pdf',
        'attachmentUrl': '/MyPortalStoreAPI/Chat/conversations/42/messages/125/attachment',
      });
      expect(file.isFile, isTrue);
      expect(file.isImage, isFalse);
      expect(ChatApi.absolute(file.attachmentUrl!),
          'https://dev2.newgooobig.com/MyPortalStoreAPI/Chat/conversations/42/messages/125/attachment');

      final read = ChatReadEvent.fromJson({
        'conversationId': 42,
        'readerId': 7,
        'readerType': 'Employee',
        'isEmpReader': true,
        'throughMessageId': 123,
      });
      expect(read.throughMessageId, 123);
      expect(ChatUnreadCount.fromJson({'unreadMessages': 3, 'unreadConversations': 1}).unreadMessages,
          3);
    });

    test('same id with a different user type is a different person', () {
      final me = ChatUser.fromJson({'id': 7, 'userType': 'Client', 'name': 'x'});
      final conversation = ChatConversation.fromJson(conversationJson);
      expect(me.isSame(7, 'Employee'), isFalse);
      expect(conversation.otherThan(me)?.userType, 'Employee');
    });
  });

  group('cubit', () {
    late FakeApi api;
    late FakeHub hub;
    late ChatCubit cubit;

    setUp(() async {
      api = FakeApi();
      hub = FakeHub();
      cubit = ChatCubit(api, hub);
      await cubit.start();
    });

    tearDown(() => cubit.close());

    test('loads history, owns messages by id + type and marks incoming as read', () {
      expect(cubit.state.status, ChatStatus.ready);
      expect(cubit.state.supportUser?.name, 'سارة - خدمة العملاء');
      final messages = cubit.state.messages;
      expect(cubit.state.isMine(messages[0]), isTrue);
      expect(cubit.state.isMine(messages[1]), isFalse);
      expect(api.readThrough, [124]);
    });

    test('a failed send is retried with the same clientMessageId', () async {
      api.failNextSend = true;
      cubit.sendText('رقم الطلب 12345');
      await Future<void>.delayed(Duration.zero);
      final failed = cubit.state.messages.last;
      expect(failed.status, ChatSendStatus.failed);

      cubit.retry(failed);
      await Future<void>.delayed(Duration.zero);
      expect(api.sentIds.length, 2);
      expect(api.sentIds[0], api.sentIds[1]);
      expect(cubit.state.messages.last.status, ChatSendStatus.sent);
      expect(cubit.state.messages.where((m) => m.isPending), isEmpty);
    });

    test('a live echo of my own message does not duplicate it', () async {
      cubit.sendText('أهلًا');
      await Future<void>.delayed(Duration.zero);
      final sent = cubit.state.messages.last;
      hub.onMessage!(sent);
      expect(cubit.state.messages.where((m) => m.content == 'أهلًا').length, 1);
    });

    test('replies carry replyToMessageId', () async {
      cubit.setReplyTo(cubit.state.messages[1]);
      cubit.sendText('رد');
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.messages.last.replyToMessageId, 124);
      expect(cubit.state.replyTo, isNull);
    });

    test('read and typing events from the employee update the state', () {
      hub.onRead!(const ChatReadEvent(
          conversationId: 42, readerId: 7, readerType: 'Employee', throughMessageId: 123));
      expect(cubit.state.messages.first.isRead, isTrue);

      hub.onTyping!(const ChatTypingEvent(
          conversationId: 42, senderId: 7, senderType: 'Employee', isTyping: true));
      expect(cubit.state.otherTyping, isTrue);

      // My own typing echo is ignored.
      hub.onTyping!(const ChatTypingEvent(
          conversationId: 42, senderId: 7, senderType: 'Client', isTyping: false));
      expect(cubit.state.otherTyping, isTrue);
    });

    test('recover pulls messages after the last REST cursor and marks them read', () async {
      api.afterPage = ChatMessagesPage.fromJson({
        'messages': [
          {...employeeMessageJson, 'autoId': 130, 'content': 'فاتتك هذه'},
        ],
        'hasMore': false,
        'nextBeforeId': 130,
        'nextAfterId': 130,
      });
      await cubit.recover();
      expect(cubit.state.messages.last.content, 'فاتتك هذه');
      expect(api.readThrough.last, 130);
    });

    test('rejects files with a disallowed extension', () {
      final file = File('${Directory.systemTemp.path}/chat_test.exe')..writeAsStringSync('x');
      expect(cubit.sendFile(file), 'نوع الملف غير مسموح');
      file.deleteSync();
    });
  });
}
