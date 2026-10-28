import 'dart:convert';
import 'dart:developer';

import 'package:signalr_netcore/signalr_client.dart';

import '../data/api_service.dart';
import '../models/chat_models.dart';

/// SignalR connection to the chat hub (`/chathub`), authenticated with the client's `auth-key`.
///
/// Messages are sent over HTTP ([ChatApiService]); the hub is used for live events only.
class ChatHubService {
  HubConnection? _connection;
  final Set<int> _joined = {};

  void Function(ChatMessage message)? onMessage;
  void Function(ChatReadEvent event)? onRead;
  void Function(ChatTypingEvent event)? onTyping;
  void Function(ChatMessageUpdatedEvent event)? onMessageUpdated;
  void Function(Map<String, dynamic> notification)? onNotification;

  /// Called after an automatic reconnect, once the conversation groups are re-joined,
  /// so missed messages can be recovered over HTTP.
  void Function()? onReconnected;

  bool get isConnected => _connection?.state == HubConnectionState.Connected;

  Future<void> connect() async {
    if (_connection != null) return;

    final connection = HubConnectionBuilder()
        .withUrl(
          ChatApi.hubUrl,
          options: HttpConnectionOptions(
            accessTokenFactory: () async => ChatApiService.authKey,
          ),
        )
        .withAutomaticReconnect(retryDelays: [0, 2000, 5000, 10000, 20000, 30000])
        .build();

    connection.on('ReceiveMessage', (args) {
      final json = _payload(args);
      if (json != null) onMessage?.call(ChatMessage.fromJson(json));
    });
    connection.on('MessagesRead', (args) {
      final json = _payload(args);
      if (json != null) onRead?.call(ChatReadEvent.fromJson(json));
    });
    connection.on('Typing', (args) {
      final json = _payload(args);
      if (json != null) onTyping?.call(ChatTypingEvent.fromJson(json));
    });
    connection.on('MessageUpdated', (args) {
      final json = _payload(args);
      if (json != null) onMessageUpdated?.call(ChatMessageUpdatedEvent.fromJson(json));
    });
    connection.on('ChatNotification', (args) {
      final json = _payload(args);
      if (json != null) onNotification?.call(json);
    });

    connection.onreconnecting(({error}) => log('[CHAT] reconnecting: $error'));
    connection.onreconnected(({connectionId}) async {
      log('[CHAT] reconnected');
      for (final id in _joined.toList()) {
        await _invoke('JoinConversationGroup', [id]);
      }
      onReconnected?.call();
    });
    connection.onclose(({error}) => log('[CHAT] closed: $error'));

    _connection = connection;
    await connection.start();
    log('[CHAT] connected');
  }

  /// Join before loading the first page so no live message is missed.
  Future<void> joinConversation(int conversationId) async {
    _joined.add(conversationId);
    await _invoke('JoinConversationGroup', [conversationId]);
  }

  Future<void> leaveConversation(int conversationId) async {
    _joined.remove(conversationId);
    await _invoke('LeaveConversationGroup', [conversationId]);
  }

  Future<void> disconnect() async {
    final connection = _connection;
    _connection = null;
    _joined.clear();
    try {
      await connection?.stop();
    } catch (e) {
      log('[CHAT] stop failed: $e');
    }
  }

  Future<void> _invoke(String method, List<Object> args) async {
    if (!isConnected) return;
    try {
      await _connection!.invoke(method, args: args);
    } catch (e) {
      log('[CHAT] $method failed: $e');
    }
  }

  static Map<String, dynamic>? _payload(List<Object?>? args) {
    final first = (args == null || args.isEmpty) ? null : args.first;
    if (first is Map) return Map<String, dynamic>.from(first);
    if (first is String) {
      try {
        final decoded = jsonDecode(first);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }
}
