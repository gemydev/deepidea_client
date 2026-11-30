import 'dart:async';
import 'dart:developer';
import 'dart:io';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../data/api_service.dart';
import '../../models/chat_models.dart';
import '../signal_r_service.dart';
import 'chat_state.dart';

/// Support chat for the logged-in client, following the Customer Chat API flow:
/// identity → hub connect → open support conversation → join group → load history.
class ChatCubit extends Cubit<ChatState> {
  final ChatApiService api;
  final ChatHubService hub;

  ChatCubit(this.api, this.hub) : super(const ChatState());

  static const _uuid = Uuid();

  /// Saved messages by `autoId`; HTTP results and SignalR events are merged here.
  final Map<int, ChatMessage> _saved = {};

  /// Unsaved messages by `clientMessageId`. A retry reuses the same id so the server de-duplicates it.
  final Map<String, ChatMessage> _pending = {};

  int _localId = 0;
  int? _beforeCursor;

  /// Last confirmed `nextAfterId` from the messages endpoint; live events never advance it.
  int? _afterCursor;
  int _lastMarkedRead = 0;
  bool _visible = true;
  bool _recovering = false;

  bool _typingSent = false;
  DateTime _lastTypingSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _typingIdleTimer;
  Timer? _otherTypingTimer;

  int? get _conversationId => state.conversation?.conversationId;

  Future<void> start() async {
    emit(const ChatState(status: ChatStatus.loading));
    try {
      final me = await api.getIdentity();

      hub
        ..onMessage = _onLiveMessage
        ..onRead = _onRead
        ..onTyping = _onTyping
        ..onMessageUpdated = _onMessageUpdated
        ..onReconnected = recover;
      try {
        await hub.connect();
      } catch (e) {
        // History and sending still work over HTTP; live events resume on the next open.
        log('[CHAT] hub connect failed: $e');
      }

      final ChatConversation conversation;
      try {
        conversation = await api.openSupportConversation();
      } on ChatApiException catch (e) {
        throw e.statusCode == 409
            ? const ChatApiException('لا يوجد موظف دعم متاح حاليًا، حاول لاحقًا', statusCode: 409)
            : e;
      }
      await hub.joinConversation(conversation.conversationId);

      final page = await api.getMessages(conversation.conversationId);
      _saved.clear();
      for (final m in page.messages) {
        _saved[m.autoId] = m;
      }
      _beforeCursor = page.nextBeforeId;
      _afterCursor = page.nextAfterId ?? (page.messages.isEmpty ? 0 : page.messages.last.autoId);

      emit(state.copyWith(
        status: ChatStatus.ready,
        me: me,
        conversation: conversation,
        messages: _merged(),
        hasOlder: page.hasMore,
      ));
      _markReadLatest();
    } on ChatApiException catch (e) {
      emit(ChatState(status: ChatStatus.error, error: e.message));
    } catch (e) {
      log('[CHAT] start failed: $e');
      emit(const ChatState(status: ChatStatus.error, error: 'تعذر فتح المحادثة'));
    }
  }

  // ---------------------------------------------------------------- history

  Future<void> loadOlder() async {
    final id = _conversationId;
    if (id == null || !state.hasOlder || state.loadingOlder || _beforeCursor == null) return;
    emit(state.copyWith(loadingOlder: true));
    try {
      final page = await api.getMessages(id, beforeId: _beforeCursor);
      for (final m in page.messages) {
        _saved[m.autoId] = m;
      }
      _beforeCursor = page.nextBeforeId ?? _beforeCursor;
      emit(state.copyWith(messages: _merged(), hasOlder: page.hasMore, loadingOlder: false));
    } catch (e) {
      log('[CHAT] load older failed: $e');
      emit(state.copyWith(loadingOlder: false));
    }
  }

  /// Fetches messages missed while disconnected or in the background.
  Future<void> recover() async {
    final id = _conversationId;
    if (id == null || _recovering) return;
    _recovering = true;
    try {
      var hasMore = true;
      while (hasMore) {
        final page = await api.getMessages(id, afterId: _afterCursor ?? 0, take: 100);
        for (final m in page.messages) {
          _saved[m.autoId] = m;
          _resolvePending(m);
        }
        final next = page.nextAfterId;
        hasMore = page.hasMore && next != null && next != _afterCursor;
        if (next != null) _afterCursor = next;
      }
      await _resyncLatestWindow(id);
      if (!isClosed) emit(state.copyWith(messages: _merged()));
      _markReadLatest();
    } catch (e) {
      log('[CHAT] recover failed: $e');
    } finally {
      _recovering = false;
    }
  }

  /// `afterId` only returns new messages, so edits and deletes of messages already on
  /// screen are picked up by reloading the latest page and dropping what is gone.
  Future<void> _resyncLatestWindow(int conversationId) async {
    final page = await api.getMessages(conversationId);
    if (page.messages.isEmpty) {
      _saved.clear();
      return;
    }
    final oldest = page.messages.first.autoId;
    final fresh = {for (final m in page.messages) m.autoId};
    // Without older pages, the latest page is the whole conversation.
    _saved.removeWhere((id, _) => (!page.hasMore || id >= oldest) && !fresh.contains(id));
    for (final m in page.messages) {
      _saved[m.autoId] = m;
    }
  }

  // ---------------------------------------------------------------- sending

  /// Returns an error message to show, or null when the message was queued.
  String? sendText(String text) {
    final content = text.trim();
    if (content.isEmpty) return null;
    if (content.length > ChatApi.maxContentLength) {
      return 'الرسالة أطول من ${ChatApi.maxContentLength} حرف';
    }
    _queue(content: content);
    return null;
  }

  /// Returns an error message to show, or null when the file was queued.
  String? sendFile(File file, {String? caption}) {
    final name = file.uri.pathSegments.last;
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    if (!ChatApi.allowedExtensions.contains(ext)) return 'نوع الملف غير مسموح';
    final size = file.lengthSync();
    if (size == 0) return 'الملف فارغ';
    if (size > ChatApi.maxAttachmentBytes) return 'الملف أكبر من 25 ميجابايت';
    _queue(content: caption?.trim() ?? '', file: file);
    return null;
  }

  void _queue({required String content, File? file}) {
    final id = _conversationId;
    final me = state.me;
    if (id == null || me == null) return;
    final support = state.supportUser;
    final message = ChatMessage(
      autoId: --_localId,
      conversationId: id,
      clientMessageId: _uuid.v4(),
      senderId: me.id,
      senderName: me.name,
      senderType: me.userType,
      receiverId: support?.id ?? 0,
      receiverType: support?.userType ?? 'Employee',
      content: content,
      createdDate: DateTime.now(),
      isFile: file != null,
      fileName: file?.uri.pathSegments.last,
      replyToMessageId: state.replyTo?.autoId,
      status: ChatSendStatus.sending,
      localFilePath: file?.path,
    );
    _pending[message.clientMessageId!] = message;
    emit(state.copyWith(messages: _merged(), clearReply: true));
    _stopTyping();
    _deliver(message);
  }

  /// Re-sends a failed message with the same `clientMessageId`.
  void retry(ChatMessage message) {
    final key = message.clientMessageId;
    if (key == null || !_pending.containsKey(key)) return;
    _deliver(_pending[key]!);
  }

  void discard(ChatMessage message) {
    if (_pending.remove(message.clientMessageId) != null) {
      emit(state.copyWith(messages: _merged()));
    }
  }

  Future<void> _deliver(ChatMessage message) async {
    final key = message.clientMessageId!;
    _pending[key] = message.copyWith(status: ChatSendStatus.sending);
    emit(state.copyWith(messages: _merged()));
    try {
      final result = message.localFilePath != null
          ? await api.sendAttachment(
              message.conversationId,
              clientMessageId: key,
              file: File(message.localFilePath!),
              content: message.content,
              replyToMessageId: message.replyToMessageId,
            )
          : await api.sendText(
              message.conversationId,
              clientMessageId: key,
              content: message.content,
              replyToMessageId: message.replyToMessageId,
            );
      _pending.remove(key);
      _saved[result.message.autoId] = result.message;
    } catch (e) {
      log('[CHAT] send failed: $e');
      if (_pending.containsKey(key)) {
        _pending[key] = message.copyWith(status: ChatSendStatus.failed);
      }
    }
    if (!isClosed) emit(state.copyWith(messages: _merged()));
  }

  void setReplyTo(ChatMessage message) {
    if (message.isPending) return;
    emit(state.copyWith(replyTo: message));
  }

  void clearReply() => emit(state.copyWith(clearReply: true));

  Future<List<int>> attachmentBytes(ChatMessage message) =>
      api.getAttachmentBytes(message.conversationId, message.autoId);

  // ---------------------------------------------------------------- typing & read

  /// Call on every text change; sends `Typing` at most once a second and `false` after 3s idle.
  void onTextChanged(String text) {
    final id = _conversationId;
    if (id == null) return;
    if (text.trim().isEmpty) {
      _stopTyping();
      return;
    }
    final now = DateTime.now();
    if (!_typingSent || now.difference(_lastTypingSentAt) > const Duration(seconds: 1)) {
      _typingSent = true;
      _lastTypingSentAt = now;
      api.setTyping(id, true).catchError((_) {});
    }
    _typingIdleTimer?.cancel();
    _typingIdleTimer = Timer(const Duration(seconds: 3), _stopTyping);
  }

  void _stopTyping() {
    _typingIdleTimer?.cancel();
    final id = _conversationId;
    if (!_typingSent || id == null) return;
    _typingSent = false;
    api.setTyping(id, false).catchError((_) {});
  }

  /// Read receipts are sent only while the chat is on screen.
  void setVisible(bool visible) {
    _visible = visible;
    if (visible) {
      recover();
    } else {
      _stopTyping();
    }
  }

  void _markReadLatest() {
    final id = _conversationId;
    if (id == null || !_visible) return;
    var latestIncoming = 0;
    for (final m in _saved.values) {
      if (!state.isMine(m) && m.autoId > latestIncoming) latestIncoming = m.autoId;
    }
    if (latestIncoming <= _lastMarkedRead) return;
    _lastMarkedRead = latestIncoming;
    api.markRead(id, latestIncoming).catchError((e) {
      _lastMarkedRead = 0;
      return 0;
    });
  }

  // ---------------------------------------------------------------- live events

  void _onLiveMessage(ChatMessage message) {
    if (isClosed || message.conversationId != _conversationId) return;
    _saved[message.autoId] = message;
    _resolvePending(message);
    final fromOther = !state.isMine(message);
    emit(state.copyWith(messages: _merged(), otherTyping: fromOther ? false : null));
    if (fromOther) _markReadLatest();
  }

  void _onRead(ChatReadEvent event) {
    final me = state.me;
    if (isClosed || me == null || event.conversationId != _conversationId) return;
    if (me.isSame(event.readerId, event.readerType)) return;
    var changed = false;
    _saved.updateAll((id, m) {
      if (id <= event.throughMessageId && !m.isRead && state.isMine(m)) {
        changed = true;
        return m.copyWith(isRead: true);
      }
      return m;
    });
    if (changed) emit(state.copyWith(messages: _merged()));
  }

  void _onTyping(ChatTypingEvent event) {
    final me = state.me;
    if (isClosed || me == null || event.conversationId != _conversationId) return;
    if (me.isSame(event.senderId, event.senderType)) return;
    _otherTypingTimer?.cancel();
    if (event.isTyping) {
      _otherTypingTimer = Timer(const Duration(seconds: 6), () {
        if (!isClosed) emit(state.copyWith(otherTyping: false));
      });
    }
    emit(state.copyWith(otherTyping: event.isTyping));
  }

  Future<void> _onMessageUpdated(ChatMessageUpdatedEvent event) async {
    final id = _conversationId;
    if (isClosed || id == null || event.conversationId != id) return;
    if (event.isTrash) {
      _saved.remove(event.messageId);
    } else {
      try {
        _saved[event.messageId] = await api.getMessage(id, event.messageId);
      } on ChatApiException catch (e) {
        if (e.isNotFound) _saved.remove(event.messageId);
      } catch (_) {}
    }
    if (!isClosed) emit(state.copyWith(messages: _merged()));
  }

  // ---------------------------------------------------------------- helpers

  void _resolvePending(ChatMessage saved) {
    final key = saved.clientMessageId;
    if (key != null) _pending.remove(key);
  }

  List<ChatMessage> _merged() {
    final saved = _saved.values.toList()..sort((a, b) => a.autoId.compareTo(b.autoId));
    final pending = _pending.values.toList()..sort((a, b) => b.autoId.compareTo(a.autoId));
    return [...saved, ...pending];
  }

  @override
  Future<void> close() async {
    _typingIdleTimer?.cancel();
    _otherTypingTimer?.cancel();
    _stopTyping();
    final id = _conversationId;
    if (id != null) await hub.leaveConversation(id);
    await hub.disconnect();
    return super.close();
  }
}
