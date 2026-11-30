import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/services/app_permission_service.dart';

class AppPermissionsScreen extends StatefulWidget {
  const AppPermissionsScreen({super.key});
  @override
  State<AppPermissionsScreen> createState() => _AppPermissionsScreenState();
}

class _AppPermissionsScreenState extends State<AppPermissionsScreen>
    with WidgetsBindingObserver {
  final _service = AppPermissionService.instance;
  Map<AppPermission, PermissionStatus> _statuses = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final next = <AppPermission, PermissionStatus>{};
    for (final permission in _service.available) {
      try {
        next[permission] = await _service.status(permission);
      } catch (_) {
        /* Show unknown; allow retry. */
      }
    }
    if (mounted) setState(() => _statuses = next);
  }

  Future<void> _request(AppPermission permission) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final status = _statuses[permission];
      if (status != null && AppPermissionService.isAllowed(status)) {
        await _service.openSettings();
      } else {
        await _service.ensure(permission);
      }
      await _refresh();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _label(PermissionStatus? status) {
    if (status == null) return 'غير معروف';
    if (AppPermissionService.isAllowed(status)) return 'مسموح';
    if (status.isPermanentlyDenied) return 'يتطلب التفعيل من الإعدادات';
    if (status.isRestricted) return 'مقيّد من الجهاز';
    return 'غير مسموح';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('أذونات التطبيق')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'الأذونات مطلوبة عند استخدام الميزة فقط. رفض الإشعارات أو Bluetooth لا يمنع استخدام باقي التطبيق.',
        ),
        const SizedBox(height: 16),
        for (final permission in _service.available)
          Card(
            child: ListTile(
              title: Text(permission.label),
              subtitle: Text(
                '${permission.reason}\n${_label(_statuses[permission])}',
              ),
              trailing: const Icon(Icons.chevron_left),
              onTap: _busy ? null : () => _request(permission),
            ),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 16),
          child: Text(
            'المرفقات: تستخدم منتقي ملفات النظام، ولا تحتاج إذن وصول شامل للصور أو التخزين.\nالبصمة: يدير نظام التشغيل التحقق منها عند تفعيلها واستخدامها.',
          ),
        ),
      ],
    ),
  );
}
