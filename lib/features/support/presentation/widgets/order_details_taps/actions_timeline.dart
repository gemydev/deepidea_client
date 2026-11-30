import 'package:remotely/core/utils/color_manager/color_manager.dart';
import 'package:remotely/core/utils/style_manager/style_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/utils/formatter/date_format.dart';
import '../../../../../core/widgets/custom_text.dart';
import '../../../../../injection_container/injection_container.dart';
import '../../../data/models/responses/get_ticket_conversation_response.dart';
import '../../cubits/get_ticket_conversation/get_ticket_conversation_cubit.dart';
import '../../../../../core/widgets/app_shimmer.dart';

/// Warm beige / brown accents (timeline in design reference).
class _TimelinePalette {
  static const Color circleFill = Color(0xFFF5EBE0);
  static const Color line = Color(0xFFC4A882);
  static const Color iconAndBorder = Color(0xFF8B6F52);
}

String _arabicRelativeTime(DateTime? date) {
  if (date == null) return '—';
  final now = DateTime.now();
  var diff = now.difference(date);
  if (diff.isNegative) {
    return formatArabicDateOf(date);
  }
  final minutes = diff.inMinutes;
  if (minutes < 1) return 'الآن';
  if (minutes < 60) return 'منذ $minutes دقيقة';
  final hours = diff.inHours;
  if (hours < 24) {
    if (hours == 1) return 'منذ ساعة';
    if (hours == 2) return 'منذ ساعتين';
    return 'منذ $hours ساعات';
  }
  final days = diff.inDays;
  if (days == 1) return 'منذ يوم';
  if (days == 2) return 'منذ يومين';
  if (days < 7) return 'منذ $days أيام';
  if (days < 30) return 'منذ ${days ~/ 7} أسابيع';
  return formatArabicDateOf(date);
}

IconData _timelineIconForStatus(String status) {
  final t = status.toLowerCase();
  if (t.contains('إنشاء') ||
      t.contains('انشاء') ||
      t.contains('إنشئ') ||
      t.contains('success') ||
      t.contains('جديد')) {
    return Icons.description_outlined;
  }
  if (t.contains('رد') || t.contains('دعم') || t.contains('رسالة') || t.contains('support')) {
    return Icons.reply_rounded;
  }
  if (t.contains('حالة') ||
      t.contains('تغيير') ||
      t.contains('معالج') ||
      t.contains('مفتوح') ||
      t.contains('مغلق')) {
    return Icons.confirmation_number_outlined;
  }
  return Icons.circle_notifications_outlined;
}

String? _dateLabel(DateTime? date, String? fallback) =>
    date != null ? formatArabicDateTimeOf(date) : fallback;

/// One labelled field in a timeline item's details box.
class _TimelineDetail {
  const _TimelineDetail(this.icon, this.label, this.value);

  final IconData icon;
  final String label;
  final String value;

  /// Null when [value] is empty, so missing fields are skipped.
  static _TimelineDetail? of(IconData icon, String label, String? value) {
    final v = value?.trim() ?? '';
    return v.isEmpty ? null : _TimelineDetail(icon, label, v);
  }
}

class ActionsTimeline extends StatefulWidget {
  const ActionsTimeline({super.key, required this.ticketId});

  final String ticketId;

  @override
  State<ActionsTimeline> createState() => _ActionsTimelineState();
}

class _ActionsTimelineState extends State<ActionsTimeline> {
  late final GetTicketConversationCubit _conversationCubit;

  @override
  void initState() {
    super.initState();
    _conversationCubit = sl<GetTicketConversationCubit>();
    _conversationCubit.getTicketConversation(widget.ticketId);
  }

  @override
  void dispose() {
    _conversationCubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<GetTicketConversationCubit, GetTicketConversationState>(
      bloc: _conversationCubit,
      builder: (context, state) {
        if (state is GetTicketConversationLoading) {
          return const ShimmerTimeline();
        }
        if (state is GetTicketConversationError) {
          return Center(
            child: CustomText(
              state.message,
              style: CustomStyleManger.heading1.copyWith(fontSize: 14, color: Colors.red),
            ),
          );
        }
        if (state is! GetTicketConversationLoaded) {
          return const SizedBox.shrink();
        }

        final List<Conversation>? conversations = state.response.conversation;
        final List<TicketStatusEntry>? statusHistory = state.response.statusHistory;

        if ((statusHistory == null || statusHistory.isEmpty) &&
            (conversations == null || conversations.isEmpty)) {
          return Center(
            child: CustomText(
              'لا توجد إجراءات بعد',
              style: CustomStyleManger.heading1.copyWith(
                fontSize: 14,
                color: CustomColorsManager.lightGrayTextColor,
              ),
            ),
          );
        }

        final List<Map<String, dynamic>> timelineItems = [];
        // Replies already shown as the message of a status entry.
        final usedConversations = <Conversation>{};

        if (statusHistory != null) {
          for (final entry in statusHistory) {
            final traceTitle = entry.traceTitle?.trim() ?? '';
            final title = traceTitle.isNotEmpty ? traceTitle : (entry.statusName ?? '');
            Conversation? relatedConversation;
            if (conversations != null) {
              // The server sends the same autoId for a reply in status[] and conversation[].
              // Older responses have no autoId in status[], so fall back to a close timestamp.
              for (final conv in conversations) {
                final sameId = entry.autoId != null && conv.autoId == entry.autoId;
                final closeInTime = entry.autoId == null &&
                    entry.createdDate != null &&
                    conv.createdDate != null &&
                    conv.createdDate!.difference(entry.createdDate!).inMinutes.abs() <= 2;
                if (sameId || closeInTime) {
                  relatedConversation = conv;
                  break;
                }
              }
            }
            if (relatedConversation != null) usedConversations.add(relatedConversation);

            timelineItems.add({
              'status': title,
              'statusName': entry.statusName,
              'date': entry.createdDate,
              'formatted': entry.createdDate != null
                  ? formatArabicDateTimeOf(entry.createdDate!)
                  : entry.createdDateFormatted,
              // The reply text is already in `message` (الوصف) when the server sends it.
              'msg': () {
                final reply = relatedConversation?.msg ?? relatedConversation?.briefMsg;
                return reply != null && reply.trim() == entry.message?.trim() ? null : reply;
              }(),
              // traceTitle is the title, statusName the badge and message the text;
              // the rest goes in the details box.
              'details': <_TimelineDetail?>[
                _TimelineDetail.of(Icons.notes_outlined, 'الوصف', entry.message),
                _TimelineDetail.of(Icons.badge_outlined, 'بواسطة', entry.employeeName),
                _TimelineDetail.of(
                  Icons.event_outlined,
                  'التاريخ',
                  _dateLabel(entry.createdDate, entry.createdDateFormatted),
                ),
              ],
            });
          }
        }

        // The server records replies only in `conversation`, not in `status`,
        // so they are merged in to keep every action in the log.
        if (conversations != null) {
          for (final conv in conversations) {
            if (usedConversations.contains(conv)) continue;
            timelineItems.add({
              'status': conv.isClientToEmp == true ? 'رد العميل' : 'رد فريق الدعم',
              'statusName': conv.statusName,
              'date': conv.createdDate,
              'formatted': conv.createdDate != null
                  ? formatArabicDateTimeOf(conv.createdDate!)
                  : null,
              'msg': conv.briefMsg ?? conv.msg,
              // isClientToEmp is the title, statusName the badge and msg the text.
              'details': <_TimelineDetail?>[
                _TimelineDetail.of(Icons.person_outline, 'من', conv.userFrom),
                _TimelineDetail.of(Icons.person_pin_outlined, 'إلى', conv.userTo),
                _TimelineDetail.of(Icons.event_outlined, 'التاريخ', _dateLabel(conv.createdDate, null)),
              ],
            });
          }
        }

        // Newest first (matches design: أحدث التحديثات في الأعلى)
        timelineItems.sort((a, b) {
          final da = a['date'] as DateTime?;
          final db = b['date'] as DateTime?;
          if (da == null || db == null) return 0;
          return db.compareTo(da);
        });
        final items = timelineItems;

        final timelineChildren = <Widget>[];
        for (var i = 0; i < items.length; i++) {
          if (i > 0) timelineChildren.add(const SizedBox(height: 20));
          final item = items[i];
          final status = item['status']?.toString() ?? '';
          final statusName = item['statusName']?.toString().trim() ?? '';
          final date = item['date'] as DateTime?;
          final subtitleRaw = item['msg']?.toString();
          final subtitle = subtitleRaw != null && subtitleRaw.trim().isNotEmpty
              ? subtitleRaw.trim()
              : null;

          timelineChildren.add(
            _TimelineRow(
              title: status.isNotEmpty ? status : 'تحديث',
              statusName: statusName.isNotEmpty ? statusName : null,
              details: (item['details'] as List<_TimelineDetail?>? ?? const [])
                  .whereType<_TimelineDetail>()
                  .toList(),
              subtitle: subtitle,
              relativeTime: _arabicRelativeTime(date),
              icon: _timelineIconForStatus(status),
            ),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: timelineChildren,
        );
      },
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.title,
    required this.subtitle,
    required this.relativeTime,
    required this.icon,
    this.statusName,
    this.details = const [],
  });

  final String title;
  final String? statusName;

  final List<_TimelineDetail> details;
  final String? subtitle;
  final String relativeTime;
  final IconData icon;

  static const double _stripWidth = 48;
  static const double _circleSize = 40;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        textDirection: TextDirection.rtl,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _stripWidth,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: (_stripWidth - 2) / 2,
                  top: 0,
                  bottom: 0,
                  child: Container(width: 2, color: _TimelinePalette.line),
                ),
                Container(
                  width: _circleSize,
                  height: _circleSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _TimelinePalette.circleFill,
                    border: Border.all(color: _TimelinePalette.iconAndBorder, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 20, color: _TimelinePalette.iconAndBorder),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 10, end: 6, top: 6, bottom: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The time sits next to the title (not in its own column) so the
                  // details keep the full width on small screens.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: CustomText(
                          title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: CustomStyleManger.heading1.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: CustomColorsManager.black,
                            height: 1.25,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      CustomText(
                        relativeTime,
                        maxLines: 1,
                        style: CustomStyleManger.normalText.copyWith(
                          fontSize: 11,
                          color: CustomColorsManager.grayTextColor,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                  if (statusName != null) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: _TimelinePalette.circleFill,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _TimelinePalette.line),
                      ),
                      child: CustomText(
                        statusName!,
                        style: CustomStyleManger.normalText.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _TimelinePalette.iconAndBorder,
                        ),
                      ),
                    ),
                  ],
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    CustomText(
                      subtitle!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: CustomStyleManger.normalText.copyWith(
                        fontSize: 13,
                        color: CustomColorsManager.mainTextColor,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: CustomColorsManager.profileBGColor,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < details.length; i++) ...[
                            if (i > 0) const SizedBox(height: 6),
                            _DetailLine(detail: details[i]),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({required this.detail});

  final _TimelineDetail detail;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(detail.icon, size: 15, color: _TimelinePalette.iconAndBorder),
        const SizedBox(width: 6),
        SizedBox(
          width: 50,
          child: CustomText(
            detail.label,
            style: CustomStyleManger.normalText.copyWith(
              fontSize: 12,
              color: CustomColorsManager.grayTextColor,
            ),
          ),
        ),
        Expanded(
          // Values without Arabic (emails, "06/10/2026 04:05 PM") read left to right.
          child: Text(
            detail.value,
            textDirection: RegExp(r'[\u0600-\u06FF]').hasMatch(detail.value)
                ? TextDirection.rtl
                : TextDirection.ltr,
            textAlign: TextAlign.right,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: CustomStyleManger.normalText.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: CustomColorsManager.mainTextColor,
            ),
          ),
        ),
      ],
    );
  }
}
