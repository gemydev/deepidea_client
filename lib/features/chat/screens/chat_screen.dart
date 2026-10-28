import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/helpers/snakbar_manager.dart';
import '../../../core/utils/color_manager/color_manager.dart';
import '../../../core/widgets/custom_text.dart';
import '../../support/presentation/widgets/sub_app_bar.dart';
import '../data/api_service.dart';
import '../models/chat_models.dart';
import '../signal_r/chat_cubit/chat_cubit.dart';
import '../signal_r/chat_cubit/chat_state.dart';
import '../signal_r/signal_r_service.dart';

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

  Future<void> _openAttachment(ChatMessage message) async {
    if (message.isPending) return;
    AppSnackBar.info('جاري تحميل المرفق...');
    try {
      final bytes = Uint8List.fromList(await _cubit.attachmentBytes(message));
      if (!mounted) return;
      if (message.isImage) {
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => _ImagePreview(bytes: bytes, title: message.fileName ?? 'صورة'),
        ));
        return;
      }
      final dir = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
      final name = (message.fileName ?? 'attachment_${message.autoId}')
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final file = File('${dir.path}/${DateTime.now().millisecondsSinceEpoch}_$name');
      await file.writeAsBytes(bytes);
      AppSnackBar.success('تم الحفظ: ${file.path}');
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
    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: CustomColorsManager.white,
      body: SafeArea(
        child: BlocBuilder<ChatCubit, ChatState>(
          builder: (context, state) {
            return Column(
              children: [
                SubAppBar(
                  title: state.supportUser?.name.isNotEmpty == true
                      ? state.supportUser!.name
                      : 'خدمة العملاء',
                  withBottomPadding: false,
                ),
                SizedBox(
                  height: 22,
                  child: state.otherTyping
                      ? const CustomText(
                          'يكتب الآن...',
                          fontSize: 12,
                          color: CustomColorsManager.lightTextColor,
                        )
                      : null,
                ),
                Expanded(child: _buildBody(state)),
                if (state.status == ChatStatus.ready) _buildInputBar(state),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBody(ChatState state) {
    switch (state.status) {
      case ChatStatus.loading:
        return const Center(child: CircularProgressIndicator());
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
          physics: const BouncingScrollPhysics(),
          itemCount: count,
          itemBuilder: (_, index) {
            if (index >= state.messages.length) {
              return const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              );
            }
            final message = state.messages[state.messages.length - 1 - index];
            return _MessageBubble(
              message: message,
              isMe: state.isMine(message),
              replyTo: state.messageById(message.replyToMessageId),
              onLongPress: () => _showActions(message),
              onTapFailed: () => _cubit.retry(message),
              onOpenAttachment: () => _openAttachment(message),
            );
          },
        );
    }
  }

  Widget _buildInputBar(ChatState state) {
    final replyTo = state.replyTo;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (replyTo != null)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: CustomColorsManager.profileBGColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(Icons.reply, size: 18, color: CustomColorsManager.primaryColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: CustomText(
                      _preview(replyTo),
                      fontSize: 13,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  GestureDetector(onTap: _cubit.clearReply, child: const Icon(Icons.close, size: 18)),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                icon: const Icon(Icons.attach_file, color: CustomColorsManager.primaryColor),
                onPressed: _pickFile,
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: CustomColorsManager.white,
                    borderRadius: BorderRadius.circular(25),
                    border: Border.all(color: CustomColorsManager.black),
                  ),
                  child: TextField(
                    controller: _controller,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: ChatApi.maxContentLength,
                    style: const TextStyle(color: Colors.black),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                      hintText: 'اكتب رسالة...',
                      hintStyle: TextStyle(color: CustomColorsManager.lightTextColor),
                    ),
                    onChanged: _cubit.onTextChanged,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CircleAvatar(
                radius: 22,
                backgroundColor: CustomColorsManager.primaryColor,
                child: IconButton(
                  icon: const Icon(Icons.send, color: Colors.white),
                  onPressed: _send,
                ),
              ),
            ],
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
  });

  final ChatMessage message;
  final bool isMe;
  final ChatMessage? replyTo;
  final VoidCallback onLongPress;
  final VoidCallback onTapFailed;
  final VoidCallback onOpenAttachment;

  @override
  Widget build(BuildContext context) {
    final textColor = isMe ? Colors.white : Colors.black87;
    final metaColor = isMe ? Colors.white70 : CustomColorsManager.lightTextColor;
    final time = '${message.createdDate.hour.toString().padLeft(2, '0')}:'
        '${message.createdDate.minute.toString().padLeft(2, '0')}';

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: onLongPress,
        onTap: message.status == ChatSendStatus.failed ? onTapFailed : null,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          constraints: const BoxConstraints(maxWidth: 280),
          decoration: BoxDecoration(
            color: isMe ? CustomColorsManager.primaryColor : CustomColorsManager.grayColor,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(isMe ? 16 : 0),
              topRight: Radius.circular(isMe ? 0 : 16),
              bottomLeft: const Radius.circular(16),
              bottomRight: const Radius.circular(16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (message.replyToMessageId != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: CustomText(
                    replyTo == null ? 'رد على رسالة' : _preview(replyTo!),
                    fontSize: 12,
                    color: metaColor,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              if (message.isFile)
                GestureDetector(
                  onTap: onOpenAttachment,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        message.isImage ? Icons.image_outlined : Icons.insert_drive_file_outlined,
                        color: textColor,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: CustomText(
                          message.fileName ?? 'مرفق',
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: textColor,
                          decoration: TextDecoration.underline,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              if (message.content.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: message.isFile ? 6 : 0),
                  child: CustomText(
                    message.content,
                    maxLines: 200,
                    fontSize: 15,
                    height: 1.35,
                    color: textColor,
                  ),
                ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomText(time, fontSize: 11, color: metaColor),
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
        return Icon(message.isRead ? Icons.done_all : Icons.done, size: 14, color: color);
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
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: CustomText(title, color: Colors.white, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(child: InteractiveViewer(child: Image.memory(bytes))),
    );
  }
}
