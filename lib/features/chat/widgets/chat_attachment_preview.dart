import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/widgets/custom_text.dart';

/// WhatsApp-style attachment inside a chat bubble: a thumbnail for images and a
/// card (type icon, name, type and size) for other files.
class ChatAttachmentPreview extends StatelessWidget {
  const ChatAttachmentPreview({
    super.key,
    required this.fileName,
    required this.isImage,
    required this.isMe,
    required this.onTap,
    this.localFilePath,
    this.loadBytes,
  });

  final String? fileName;
  final bool isImage;
  final bool isMe;
  final VoidCallback onTap;

  /// Set while the message is still uploading.
  final String? localFilePath;

  /// Loads the attachment from the server (needs the auth key, so no plain URL).
  final Future<Uint8List> Function()? loadBytes;

  static const double _imageWidth = 220;
  static const double _imageHeight = 220;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: isImage ? _image() : _fileCard(),
    );
  }

  Widget _image() {
    final local = localFilePath;
    Widget child;
    if (local != null && File(local).existsSync()) {
      child = Image.file(File(local), fit: BoxFit.cover);
    } else if (loadBytes != null) {
      child = FutureBuilder<Uint8List>(
        future: loadBytes!(),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes != null && bytes.isNotEmpty) {
            return Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true);
          }
          if (snapshot.hasError || bytes != null) return _imagePlaceholder(Icons.broken_image_outlined);
          return _imagePlaceholder(null);
        },
      );
    } else {
      child = _imagePlaceholder(Icons.image_outlined);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(width: _imageWidth, height: _imageHeight, child: child),
    );
  }

  Widget _imagePlaceholder(IconData? icon) => Container(
        color: Colors.black.withValues(alpha: 0.08),
        alignment: Alignment.center,
        child: icon == null
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
            : Icon(icon, size: 40, color: Colors.black38),
      );

  Widget _fileCard() {
    final name = fileName ?? 'مرفق';
    final ext = _extension(name);
    final style = _FileStyle.of(ext);
    final textColor = isMe ? Colors.white : Colors.black87;
    final metaColor = isMe ? Colors.white70 : Colors.black54;
    final local = localFilePath;
    final size = local != null && File(local).existsSync() ? _formatSize(File(local).lengthSync()) : null;

    return Container(
      width: 240,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: isMe ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 46,
            decoration: BoxDecoration(color: style.color, borderRadius: BorderRadius.circular(6)),
            alignment: Alignment.center,
            child: Icon(style.icon, color: Colors.white, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomText(
                  name,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                CustomText(
                  [if (ext.isNotEmpty) ext.toUpperCase(), if (size != null) size].join(' · '),
                  fontSize: 11,
                  color: metaColor,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.download_rounded, size: 20, color: metaColor),
        ],
      ),
    );
  }

  static String _extension(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 || dot == name.length - 1 ? '' : name.substring(dot + 1).toLowerCase();
  }

  static String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class _FileStyle {
  const _FileStyle(this.icon, this.color);

  final IconData icon;
  final Color color;

  static _FileStyle of(String ext) {
    switch (ext) {
      case 'pdf':
        return const _FileStyle(Icons.picture_as_pdf, Color(0xFFE53935));
      case 'doc':
      case 'docx':
      case 'txt':
        return const _FileStyle(Icons.description, Color(0xFF1E88E5));
      case 'xls':
      case 'xlsx':
        return const _FileStyle(Icons.table_chart, Color(0xFF43A047));
      case 'ppt':
      case 'pptx':
        return const _FileStyle(Icons.slideshow, Color(0xFFFB8C00));
      case 'zip':
        return const _FileStyle(Icons.folder_zip, Color(0xFF6D4C41));
      case 'mp3':
      case 'wav':
      case 'ogg':
      case 'm4a':
        return const _FileStyle(Icons.audiotrack, Color(0xFF8E24AA));
      case 'mp4':
      case 'mov':
      case 'webm':
        return const _FileStyle(Icons.movie, Color(0xFF00897B));
      default:
        return const _FileStyle(Icons.insert_drive_file, Color(0xFF757575));
    }
  }
}
