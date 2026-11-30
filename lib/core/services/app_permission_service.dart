import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:get/get.dart';

import '../helpers/snakbar_manager.dart';

enum AppPermission { microphone, camera, notifications, bluetooth }

extension AppPermissionDetails on AppPermission {
  Permission get native => switch (this) {
    AppPermission.microphone => Permission.microphone,
    AppPermission.camera => Permission.camera,
    AppPermission.notifications => Permission.notification,
    AppPermission.bluetooth => Permission.bluetoothConnect,
  };

  String get label => switch (this) {
    AppPermission.microphone => 'الميكروفون',
    AppPermission.camera => 'الكاميرا',
    AppPermission.notifications => 'الإشعارات',
    AppPermission.bluetooth => 'أجهزة Bluetooth القريبة',
  };

  String get reason => switch (this) {
    AppPermission.microphone => 'نحتاج الميكروفون لإرسال صوتك أثناء المكالمات.',
    AppPermission.camera =>
      'نحتاج الكاميرا لإرسال صورتك أثناء مكالمات الفيديو.',
    AppPermission.notifications =>
      'تسمح الإشعارات بتنبيهك للمكالمات والرسائل الجديدة.',
    AppPermission.bluetooth =>
      'يسمح الإذن باستخدام سماعة Bluetooth أثناء المكالمة، وهو اختياري.',
  };
}

/// Always reads the OS status: permissions can be revoked outside the app.
/// Native permission prompts are serialized to prevent overlapping requests.
class AppPermissionService {
  AppPermissionService._();
  static final instance = AppPermissionService._();
  Future<void> _queue = Future<void>.value();

  bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  List<AppPermission> get available => [
    AppPermission.microphone,
    AppPermission.camera,
    AppPermission.notifications,
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
      AppPermission.bluetooth,
  ];

  static bool isAllowed(PermissionStatus status) =>
      status.isGranted || status.isLimited || status.isProvisional;

  Future<PermissionStatus> status(AppPermission permission) async {
    if (!isSupported) return PermissionStatus.granted;
    return permission.native.status;
  }

  Future<bool> ensure(AppPermission permission, {bool showFeedback = true}) {
    final completer = Completer<bool>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(
          await _ensure(permission, showFeedback: showFeedback),
        );
      } catch (error) {
        debugPrint('Permission request failed: ${error.runtimeType}');
        if (showFeedback) {
          AppSnackBar.error(
            'تعذر التحقق من إذن ${permission.label}، حاول مرة أخرى',
          );
        }
        completer.complete(false);
      }
    });
    return completer.future;
  }

  Future<bool> _ensure(
    AppPermission permission, {
    required bool showFeedback,
  }) async {
    if (!isSupported) return true;
    var current = await status(permission);
    if (isAllowed(current)) return true;
    if (current.isRestricted) {
      if (showFeedback) {
        AppSnackBar.warning(
          'إذن ${permission.label} مقيّد من إعدادات الجهاز أو إدارة المؤسسة',
        );
      }
      return false;
    }
    if (!current.isPermanentlyDenied) {
      final context = Get.key.currentContext;
      if (showFeedback && await permission.native.shouldShowRequestRationale) {
        if (context == null || !context.mounted) return false;
        final continueRequest = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text('إذن ${permission.label}'),
            content: Text(permission.reason),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('إلغاء'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('متابعة'),
              ),
            ],
          ),
        );
        if (continueRequest != true) return false;
      }
      current = await permission.native.request();
      if (isAllowed(current)) return true;
    }
    if (!showFeedback) return false;
    if (current.isPermanentlyDenied) {
      final context = Get.key.currentContext;
      if (context != null && context.mounted) {
        final open = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text('تفعيل إذن ${permission.label}'),
            content: Text(
              '${permission.reason}\nالإذن مرفوض نهائيًا. يمكنك تفعيله من إعدادات التطبيق، ثم الرجوع وإعادة المحاولة.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('ليس الآن'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('فتح الإعدادات'),
              ),
            ],
          ),
        );
        if (open == true) await openSettings();
      }
    } else {
      AppSnackBar.warning(
        'لم يتم السماح بإذن ${permission.label}. يمكنك إعادة المحاولة عند استخدام الميزة.',
      );
    }
    return false;
  }

  Future<bool> ensureCallPermissions({required bool isVideo}) async {
    if (!await ensure(AppPermission.microphone)) return false;
    if (isVideo && !await ensure(AppPermission.camera)) return false;
    return true;
  }

  Future<void> openSettings() async {
    try {
      if (!await openAppSettings()) {
        AppSnackBar.error('تعذر فتح إعدادات التطبيق');
      }
    } catch (_) {
      AppSnackBar.error('تعذر فتح إعدادات التطبيق');
    }
  }
}
