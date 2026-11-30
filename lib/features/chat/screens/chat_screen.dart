import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/helpers/snakbar_manager.dart';
import '../../../core/utils/formatter/date_format.dart';
import '../../../core/utils/color_manager/color_manager.dart';
import '../../../core/widgets/custom_text.dart';
import '../data/api_service.dart';
import '../models/chat_models.dart';
import '../signal_r/chat_cubit/chat_cubit.dart';
import '../signal_r/chat_cubit/chat_state.dart';
import '../signal_r/signal_r_service.dart';
import '../widgets/chat_attachment_preview.dart';
import '../../../core/widgets/app_shimmer.dart';

final _attachmentCache = <int, Future<Uint8List>>{};

/// Support chat with the client's assigned support employee.
class ChatScreen extends StatelessWidget {
  const ChatScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => ChatCubit(ChatApiService(), ChatHubService())..start(),
      child: const _ChatView(),
    );
  }
}

class _ChatView extends StatefulWidget {
  const _ChatView();

  @override
  State<_ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<_ChatView> with WidgetsBindingObserver {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();

  ChatCubit get _cubit => context.read<ChatCubit>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _cubit.setVisible(state == AppLifecycleState.resumed);
  }

  /// The list is reversed, so the top of the history is at the max scroll extent.
  void _onScroll() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) {
      _cubit.loadOlder();
    }
  }

  void _send() {
    final error = _cubit.sendText(_controller.text);
    if (error != null) {
      AppSnackBar.error(error);
      return;
    }
    _controller.clear();
    _scrollToLatest();
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ChatApi.allowedExtensions,
    );
    final path = result?.files.single.path;
    if (path == null) return;
    final error = _cubit.sendFile(File(path), caption: _controller.text);
    if (error != null) {
      AppSnackBar.error(error);
      return;
    }
    _controller.clear();
    _scrollToLatest();
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  /// Attachment bytes, fetched once per message (thumbnails and opening share them).
  Future<Uint8List> _bytesFor(ChatMessage message) => _attachmentCache.putIfAbsent(message.autoId, () {
        final future = _cubit.attachmentBytes(message).then(Uint8List.fromList);
        // A failed download is not cached, so the next tap tries again.
        future.catchError((Object _) {
          _attachmentCache.remove(message.autoId);
          return Uint8List(0);
        });
        return future;
      });

  Future<void> _openAttachment(ChatMessage message) async {
    final local = message.localFilePath;
    if (message.isPending) {
      if (local != null && !message.isImage) await OpenFilex.open(local);
      return;
    }
    try {
      if (message.isImage) {
        final bytes = await _bytesFor(message);
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => _ImagePreview(bytes: bytes, title: message.fileName ?? 'صورة'),
        ));
        return;
      }
      AppSnackBar.info('جاري فتح الملف...');
      final bytes = await _bytesFor(message);
      final dir = await getTemporaryDirectory();
      final name = (message.fileName ?? 'attachment_${message.autoId}')
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('${dir.path}/${message.autoId}_$name');
      if (!await file.exists()) await file.writeAsBytes(bytes);
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done) {
        AppSnackBar.error('لا يوجد تطبيق على الجهاز لفتح هذا الملف');
      }
    } on ChatApiException catch (e) {
      AppSnackBar.error(e.message);
    } catch (_) {
      AppSnackBar.error('تعذّر تحميل المرفق');
    }
  }

  void _showActions(ChatMessage message) {
    showModalBottomSheet(
      context: context,
      backgroundColor: CustomColorsManager.white,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (message.status == ChatSendStatus.failed) ...[
              ListTile(
                leading: const Icon(Icons.refresh),
                title: const CustomText('إعادة المحاولة'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _cubit.retry(message);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const CustomText('حذف', color: Colors.red),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _cubit.discard(message);
                },
              ),
            ],
            if (!message.isPending)
              ListTile(
                leading: const Icon(Icons.reply),
                title: const CustomText('رد'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _cubit.setReplyTo(message);
                },
              ),
            if (message.content.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy),
                title: const CustomText('نسخ'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Clipboard.setData(ClipboardData(text: message.content));
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Same look as the support app's chat (ClientSupportChatScreen).
    return BlocBuilder<ChatCubit, ChatState>(
      builder: (context, state) {
        return Scaffold(
          resizeToAvoidBottomInset: true,
          backgroundColor: CustomColorsManager.scaffoldBGColor,
          appBar: AppBar(
            backgroundColor: CustomColorsManager.white,
            surfaceTintColor: CustomColorsManager.white,
            title: Text(
              state.supportUser?.name.isNotEmpty == true ? state.supportUser!.name : 'خدمة العملاء',
              style: const TextStyle(color: CustomColorsManager.mainTextColor),
            ),
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (state.otherTyping)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 16),
                    color: CustomColorsManager.white,
                    child: const Text(
                      'يكتب الآن…',
                      style: TextStyle(fontSize: 12, color: CustomColorsManager.lightGrayTextColor),
                    ),
                  ),
                Expanded(child: _buildBody(state)),
                if (state.status == ChatStatus.ready && state.replyTo != null) _replyBanner(state.replyTo!),
                if (state.status == ChatStatus.ready) _buildInputBar(state),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody(ChatState state) {
    switch (state.status) {
      case ChatStatus.loading:
        return const ShimmerChat();
      case ChatStatus.error:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomText(
                  state.error ?? 'تعذر فتح المحادثة',
                  textAlign: TextAlign.center,
                  color: CustomColorsManager.lightTextColor,
                ),
                const SizedBox(height: 12),
                TextButton(onPressed: _cubit.start, child: const CustomText('إعادة المحاولة')),
              ],
            ),
          ),
        );
      case ChatStatus.ready:
        if (state.messages.isEmpty) {
          return const Center(
            child: CustomText(
              'لا توجد رسائل بعد',
              fontSize: 15,
              color: CustomColorsManager.lightTextColor,
            ),
          );
        }
        final count = state.messages.length + (state.loadingOlder ? 1 : 0);
        return ListView.builder(
          controller: _scroll,
          reverse: true,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          physics: const BouncingScrollPhysics(),
          itemCount: count,
          itemBuilder: (_, index) {
            if (index >= state.messages.length) {
              return const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              );
            }
            final position = state.messages.length - 1 - index;
            final message = state.messages[position];
            final older = position > 0 ? state.messages[position - 1] : null;
            final bubble = _MessageBubble(
              message: message,
              isMe: state.isMine(message),
              replyTo: state.messageById(message.replyToMessageId),
              onLongPress: () => _showActions(message),
              onTapFailed: () => _cubit.retry(message),
              onOpenAttachment: () => _openAttachment(message),
              loadBytes: () => _bytesFor(message),
            );
            // The first message of each day gets a day label above it.
            if (older != null && !isDifferentDay(older.createdDate, message.createdDate)) return bubble;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [_DaySeparator(chatDayLabel(message.createdDate)), bubble],
            );
          },
        );
    }
  }

  Widget _replyBanner(ChatMessage replyTo) => Container(
        color: CustomColorsManager.white,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(
          children: [
            Container(width: 3, height: 34, color: CustomColorsManager.primaryColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'رد على: ${_preview(replyTo)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: CustomColorsManager.lightGrayTextColor),
              ),
            ),
            IconButton(icon: const Icon(Icons.close, size: 20), onPressed: _cubit.clearReply),
          ],
        ),
      );

  Widget _buildInputBar(ChatState state) {
    return Container(
      color: CustomColorsManager.white,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          IconButton(
            icon: const Icon(Icons.attach_file, color: CustomColorsManager.primaryColor),
            onPressed: _pickFile,
          ),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 120),
              child: TextField(
                controller: _controller,
                minLines: 1,
                maxLines: 5,
                maxLength: ChatApi.maxContentLength,
                textInputAction: TextInputAction.newline,
                onChanged: _cubit.onTextChanged,
                decoration: InputDecoration(
                  hintText: 'اكتب رسالتك…',
                  counterText: '',
                  filled: true,
                  fillColor: CustomColorsManager.scaffoldBGColor,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          CircleAvatar(
            radius: 23,
            backgroundColor: CustomColorsManager.primaryColor,
            child: IconButton(
              icon: const Icon(Icons.send, color: Colors.white, size: 20),
              onPressed: _send,
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _scroll.dispose();
    _attachmentCache.clear();
    super.dispose();
  }
}

String _preview(ChatMessage message) {
  if (message.content.isNotEmpty) return message.content;
  return message.isFile ? '📎 ${message.fileName ?? 'مرفق'}' : '';
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.isMe,
    required this.replyTo,
    required this.onLongPress,
    required this.onTapFailed,
    required this.onOpenAttachment,
    required this.loadBytes,
  });

  final ChatMessage message;
  final bool isMe;
  final Future<Uint8List> Function() loadBytes;
  final ChatMessage? replyTo;
  final VoidCallback onLongPress;
  final VoidCallback onTapFailed;
  final VoidCallback onOpenAttachment;

  @override
  Widget build(BuildContext context) {
    final bg = isMe ? CustomColorsManager.primaryColor : CustomColorsManager.white;
    final fg = isMe ? Colors.white : CustomColorsManager.mainTextColor;
    final metaColor = fg.withValues(alpha: 0.7);

    return Align(
      alignment: isMe ? Alignment.centerLeft : Alignment.centerRight,
      child: GestureDetector(
        onLongPress: onLongPress,
        onTap: message.status == ChatSendStatus.failed ? onTapFailed : null,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isMe && message.senderName.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    message.senderName,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: CustomColorsManager.primaryColor,
                    ),
                  ),
                ),
              if (message.replyToMessageId != null) _quoted(),
              if (message.isFile)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: ChatAttachmentPreview(
                    fileName: message.fileName,
                    isImage: message.isImage,
                    isMe: isMe,
                    localFilePath: message.localFilePath,
                    loadBytes: message.isPending ? null : loadBytes,
                    onTap: onOpenAttachment,
                  ),
                ),
              if (message.content.isNotEmpty)
                Text(message.content, style: TextStyle(color: fg, fontSize: 15)),
              const SizedBox(height: 3),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(formatArabicTime(message.createdDate), style: TextStyle(fontSize: 10, color: metaColor)),
                  if (isMe) ...[
                    const SizedBox(width: 4),
                    _statusIcon(metaColor),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quoted() => Container(
        margin: const EdgeInsets.only(bottom: 5),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: (isMe ? Colors.white : CustomColorsManager.primaryColor).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border(
            right: BorderSide(color: isMe ? Colors.white : CustomColorsManager.primaryColor, width: 2),
          ),
        ),
        child: Text(
          replyTo == null ? 'رد على رسالة' : _preview(replyTo!),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            color: (isMe ? Colors.white : CustomColorsManager.mainTextColor).withValues(alpha: 0.9),
          ),
        ),
      );

  Widget _statusIcon(Color color) {
    switch (message.status) {
      case ChatSendStatus.sending:
        return Icon(Icons.schedule, size: 14, color: color);
      case ChatSendStatus.failed:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 14, color: Colors.redAccent),
            SizedBox(width: 2),
            CustomText('فشل الإرسال، اضغط لإعادة المحاولة', fontSize: 11, color: Colors.white),
          ],
        );
      case ChatSendStatus.sent:
        // Read receipts turn blue, like WhatsApp.
        return Icon(
          message.isRead ? Icons.done_all : Icons.done,
          size: 14,
          color: message.isRead ? Colors.lightBlueAccent : color,
        );
    }
  }
}

class _ImagePreview extends StatelessWidget {
  const _ImagePreview({required this.bytes, required this.title});

  final Uint8List bytes;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: CustomText(title, color: Colors.black, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(child: InteractiveViewer(child: Image.memory(bytes))),
    );
  }
}

/// WhatsApp-style day separator between messages of different days.
class _DaySeparator extends StatelessWidget {
  const _DaySeparator(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 3, offset: const Offset(0, 1)),
          ],
        ),
        child: Text(label, style: const TextStyle(fontSize: 12, color: Color(0xff6C757D))),
      ),
    );
  }
}
