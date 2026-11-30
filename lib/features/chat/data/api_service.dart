import 'dart:io';

import 'package:dio/dio.dart';

import '../../../core/data/network/api.dart';
import '../../../core/helpers/preferences_manager.dart';
import '../models/chat_models.dart';

/// Customer Chat API routes. The sender and website come from the `auth-key`,
/// so no identity fields are sent in requests.
class ChatApi {
  /// The Chat API runs on StoreApi (`dev2-huge`), not on [Api.baseUrl]:
  /// `dev2.newgooobig.com` is Starterkit and answers `/MyPortalStoreAPI/Chat/*` with HTML.
  static const String host = 'https://dev2-huge.newgooobig.com';

  static const String baseUrl = '$host/MyPortalStoreAPI/Chat/';

  /// SignalR hub (`HOST/chathub`), authenticated with the same `auth-key`.
  static const String hubUrl = '$host/chathub';

  static const String me = 'me';
  static const String unread = 'unread';
  static const String supportConversation = 'conversations/support';
  static const String conversations = 'conversations';

  static String conversation(int id) => 'conversations/$id';
  static String messages(int conversationId) => 'conversations/$conversationId/messages';
  static String message(int conversationId, int messageId) =>
      'conversations/$conversationId/messages/$messageId';
  static String attachments(int conversationId) => 'conversations/$conversationId/attachments';
  static String attachment(int conversationId, int messageId) =>
      'conversations/$conversationId/messages/$messageId/attachment';
  static String read(int conversationId) => 'conversations/$conversationId/read';
  static String typing(int conversationId) => 'conversations/$conversationId/typing';

  /// `attachmentUrl` is relative to the host, e.g. `/MyPortalStoreAPI/Chat/...`.
  static String absolute(String path) =>
      path.startsWith('http') ? path : '$host${path.startsWith('/') ? '' : '/'}$path';

  static const int maxContentLength = 4000;
  static const int maxAttachmentBytes = 25 * 1024 * 1024;
  static const List<String> allowedExtensions = [
    'jpg', 'jpeg', 'png', 'gif', 'webp', 'pdf', 'txt', 'mp3', 'wav', 'ogg', 'm4a', 'webm', //
    'mp4', 'mov', 'zip', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx',
  ];
}

class ChatApiException implements Exception {
  final int? statusCode;
  final String message;

  const ChatApiException(this.message, {this.statusCode});

  bool get isNotFound => statusCode == 404;

  @override
  String toString() => 'ChatApiException($statusCode): $message';
}

class ChatApiService {
  final Dio _dio;

  ChatApiService([Dio? dio])
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: ChatApi.baseUrl,
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 60),
            )) {
    _dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      options.headers['auth-key'] = authKey;
      handler.next(options);
    }));
  }

  static String get authKey =>
      TpPreferencesManager.retrieveString(TpPreferencesManager.authKey) ?? '';

  Future<ChatUser> getIdentity() async => ChatUser.fromJson(await _send(() => _dio.get(ChatApi.me)));

  Future<ChatUnreadCount> getUnreadCount() async =>
      ChatUnreadCount.fromJson(await _send(() => _dio.get(ChatApi.unread)));

  /// Opens the client's support conversation, or returns the existing one.
  Future<ChatConversation> openSupportConversation() async =>
      ChatConversation.fromJson(await _send(() => _dio.post(ChatApi.supportConversation)));

  Future<List<ChatConversation>> getConversations({int skip = 0, int take = 50}) async {
    final data = await _send(
      () => _dio.get(ChatApi.conversations, queryParameters: {'skip': skip, 'take': take}),
    );
    return (data as List? ?? [])
        .whereType<Map>()
        .map((c) => ChatConversation.fromJson(Map<String, dynamic>.from(c)))
        .toList();
  }

  Future<ChatConversation> getConversation(int conversationId) async =>
      ChatConversation.fromJson(await _send(() => _dio.get(ChatApi.conversation(conversationId))));

  /// Latest page by default; pass either [beforeId] (older) or [afterId] (missed), never both.
  Future<ChatMessagesPage> getMessages(
    int conversationId, {
    int take = 50,
    int? beforeId,
    int? afterId,
  }) async {
    assert(beforeId == null || afterId == null);
    final data = await _send(() => _dio.get(
          ChatApi.messages(conversationId),
          queryParameters: {
            'take': take,
            if (beforeId != null) 'beforeId': beforeId,
            if (afterId != null) 'afterId': afterId,
          },
        ));
    return ChatMessagesPage.fromJson(Map<String, dynamic>.from(data));
  }

  /// Reuse the same [clientMessageId] when retrying; the server then returns `isDuplicate: true`.
  Future<ChatSendResult> sendText(
    int conversationId, {
    required String clientMessageId,
    required String content,
    int? replyToMessageId,
  }) async {
    final data = await _send(() => _dio.post(
          ChatApi.messages(conversationId),
          data: {
            'clientMessageId': clientMessageId,
            'content': content,
            'replyToMessageId': replyToMessageId,
          },
        ));
    return ChatSendResult.fromJson(Map<String, dynamic>.from(data));
  }

  Future<ChatMessage> getMessage(int conversationId, int messageId) async => ChatMessage.fromJson(
        await _send(() => _dio.get(ChatApi.message(conversationId, messageId))),
      );

  Future<ChatSendResult> sendAttachment(
    int conversationId, {
    required String clientMessageId,
    required File file,
    String? content,
    int? replyToMessageId,
  }) async {
    final form = FormData.fromMap({
      'clientMessageId': clientMessageId,
      'file': await MultipartFile.fromFile(file.path, filename: file.uri.pathSegments.last),
      if (content != null && content.isNotEmpty) 'content': content,
      if (replyToMessageId != null) 'replyToMessageId': replyToMessageId,
    });
    final data = await _send(() => _dio.post(
          ChatApi.attachments(conversationId),
          data: form,
          options: Options(sendTimeout: const Duration(minutes: 5)),
        ));
    return ChatSendResult.fromJson(Map<String, dynamic>.from(data));
  }

  /// Downloads an attachment (it needs the `auth-key`, so it can't be opened as a plain URL).
  Future<List<int>> getAttachmentBytes(int conversationId, int messageId) async {
    final data = await _send(() => _dio.get<List<int>>(
          ChatApi.attachment(conversationId, messageId),
          queryParameters: {'download': false},
          options: Options(responseType: ResponseType.bytes),
        ));
    return data as List<int>;
  }

  /// Marks incoming messages as read up to [throughMessageId]; returns how many changed.
  Future<int> markRead(int conversationId, int throughMessageId) async {
    final data = await _send(() => _dio.post(
          ChatApi.read(conversationId),
          data: {'throughMessageId': throughMessageId},
        ));
    return (data is Map ? data['updated'] as int? : null) ?? 0;
  }

  Future<void> setTyping(int conversationId, bool isTyping) async {
    await _send(() => _dio.post(ChatApi.typing(conversationId), data: {'isTyping': isTyping}));
  }

  Future<dynamic> _send(Future<Response> Function() request) async {
    try {
      final response = await request();
      final data = response.data;
      // A misrouted request can come back as an HTML page with status 200.
      if (data is String && data.trimLeft().startsWith('<')) {
        throw ChatApiException('خدمة المحادثة غير متاحة حاليًا', statusCode: response.statusCode);
      }
      return data;
    } on DioException catch (e) {
      throw ChatApiException(_errorMessage(e), statusCode: e.response?.statusCode);
    }
  }

  /// Known statuses get an Arabic message; otherwise the server's message is used.
  /// Errors can be `{"message"}`, ValidationProblemDetails, or plain text/HTML from a proxy.
  String _errorMessage(DioException e) {
    final body = e.response?.data;
    // Once routing is fixed, a missing Chat API returns 404 "API endpoint not found." instead of HTML.
    if (e.response?.statusCode == 404 &&
        body is Map &&
        '${body['message']}'.toLowerCase().contains('endpoint not found')) {
      return 'خدمة المحادثة غير متاحة حاليًا';
    }
    switch (e.response?.statusCode) {
      case 401:
      case 403:
        return 'انتهت الجلسة، أعد تسجيل الدخول';
      case 404:
        return 'المحادثة أو الرسالة غير متاحة';
      case 413:
        return 'الملف أكبر من 25 ميجابايت';
      case 415:
        return 'نوع الملف غير مسموح';
    }
    final data = e.response?.data;
    if (data is Map) {
      if (data['message'] != null) return '${data['message']}';
      final errors = data['errors'];
      if (errors is Map && errors.isNotEmpty) {
        final first = errors.values.first;
        return first is List && first.isNotEmpty ? '${first.first}' : '$first';
      }
    }
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.error is SocketException) {
      return 'تحقق من الاتصال وحاول مرة أخرى';
    }
    return 'حدث خطأ غير متوقع';
  }
}
