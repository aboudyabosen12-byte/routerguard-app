import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  void Function(String actionId, String? payload)? onAction;

  static const String _intruderChannelId = 'routerguard_intruders';
  static const String _monitorChannelId = 'routerguard_live_monitor';
  static const String _quotaChannelId = 'routerguard_quota';

  Future<void> init() async {
    if (_initialized) return;
    try {
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);

      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (response) {
          final action = response.actionId ?? 'tap';
          onAction?.call(action, response.payload);
        },
      );

      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();

      _initialized = true;
    } catch (_) {
      // Safe no-op in non-Android test environments
    }
  }

  Future<void> showIntruderAlert({
    required String deviceId,
    required String deviceName,
    required String mac,
    required String ip,
  }) async {
    if (!_initialized) return;
    try {
      const androidDetails = AndroidNotificationDetails(
        _intruderChannelId,
        'تنبيه الأجهزة الغريبة',
        channelDescription: 'إشعارات فورية عند اتصال جهاز غير معروف بالواي فاي',
        importance: Importance.max,
        priority: Priority.high,
        color: Color(0xFFEF4444),
        actions: <AndroidNotificationAction>[
          AndroidNotificationAction(
            'allow_device',
            'السماح',
            showsUserInterface: true,
            titleColor: Color(0xFF10B981),
          ),
          AndroidNotificationAction(
            'block_device',
            'حظر فوراً',
            showsUserInterface: true,
            titleColor: Color(0xFFEF4444),
          ),
        ],
      );

      await _plugin.show(
        id: 2000 + deviceId.hashCode.abs() % 1000,
        title: 'تنبيه: جهاز جديد متصل بالشبكة!',
        body: '$deviceName\nMAC: $mac • IP: $ip',
        notificationDetails: const NotificationDetails(android: androidDetails),
        payload: deviceId,
      );
    } catch (_) {}
  }

  Future<void> showQuotaAlert({
    required String title,
    required String body,
  }) async {
    if (!_initialized) return;
    try {
      const androidDetails = AndroidNotificationDetails(
        _quotaChannelId,
        'تنبيهات الباقة والاستهلاك',
        channelDescription: 'إشعارات عند الاقتراب من انتهاء الباقة أو الكوتا اليومية',
        importance: Importance.high,
        priority: Priority.high,
        color: Color(0xFFF59E0B),
      );
      await _plugin.show(
        id: 3001,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(android: androidDetails),
      );
    } catch (_) {}
  }

  Future<void> updateLiveMonitorNotification({
    required bool enabled,
    required double downMbps,
    required double upMbps,
    required int onlineCount,
    required int blockedCount,
    required bool lockdownActive,
  }) async {
    if (!_initialized) return;
    try {
      if (!enabled) {
        await _plugin.cancel(id: 1001);
        return;
      }
      final modeText = lockdownActive ? ' • وضع الحماية مفعل' : '';
      const androidDetails = AndroidNotificationDetails(
        _monitorChannelId,
        'شريط السرعة والمراقبة المباشرة',
        channelDescription: 'إشعار مستمر يعرض سرعة الشبكة وعدد الأجهزة المتصلة',
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        autoCancel: false,
        showWhen: false,
        onlyAlertOnce: true,
        silent: true,
        color: Color(0xFF10B981),
      );
      await _plugin.show(
        id: 1001,
        title:
            'راوتر جارد: ↓ ${downMbps.toStringAsFixed(1)} Mbps  |  ↑ ${upMbps.toStringAsFixed(1)} Mbps',
        body: '$onlineCount متصل • $blockedCount محظور$modeText',
        notificationDetails: const NotificationDetails(android: androidDetails),
      );
    } catch (_) {}
  }
}
