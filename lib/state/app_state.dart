import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/lan_scanner_service.dart';
import '../services/native_wifi_service.dart';
import '../services/notification_service.dart';
import '../services/router_service.dart';

class AppState extends ChangeNotifier {
  static const String _storageKey = 'routerguard_state_v1';

  final Random _rng = Random();
  Timer? _ticker;
  int _tickCount = 0;
  NativeTrafficSnapshot? _lastTraffic;

  bool initialized = false;
  ThemeMode themeMode = ThemeMode.dark;
  QuotaPlan quota = const QuotaPlan();
  List<NetworkDevice> devices = [];
  List<BandwidthSample> history = [];
  LineStats lineStats = LineStats(updatedAt: DateTime.now());
  List<SpeedTestResult> speedHistory = [];
  GuestWifiConfig guestWifi = const GuestWifiConfig();
  List<AppLogEntry> logs = [];
  RouterConnectionConfig routerConfig = const RouterConnectionConfig();
  NetworkProfile activeProfile = NetworkProfile.normal;

  bool lockdownMode = false;
  bool ecoSaverMode = false;
  DateTime? lockdownTimerEndsAt;
  List<double> weeklyDailyGb = const [7.4, 9.2, 6.1, 11.5, 8.3, 10.1, 6.8];
  bool liveNotificationEnabled = true;
  bool intruderAlertsEnabled = true;
  bool quotaAlertsEnabled = true;

  bool isScanning = false;
  double scanProgress = 0;
  String scanPhaseAr = '';
  String? lastScanMessage;
  String? localWifiIp;
  NativeWifiInfo wifiInfo = const NativeWifiInfo();
  double phoneDownMbps = 0;
  double phoneUpMbps = 0;

  int get onlineCount => devices.where((d) => d.isOnline && !d.isBlocked).length;
  int get blockedCount => devices.where((d) => d.isBlocked).length;
  List<NetworkDevice> get intruders =>
      devices.where((d) => d.isIntruder && !d.isBlocked).toList();
  int get importantCount => devices.where((d) => d.isImportant).length;

  double get averageDailyBurnGb {
    if (weeklyDailyGb.isEmpty) return 0;
    return weeklyDailyGb.reduce((a, b) => a + b) / weeklyDailyGb.length;
  }

  double get projectedRemainingAtRenewalGb {
    return quota.remainingGb - (averageDailyBurnGb * quota.daysUntilRenewal);
  }

  int get projectedDaysUntilEmpty {
    final burn = averageDailyBurnGb;
    if (burn <= 0.1) return 99;
    return (quota.remainingGb / burn).floor().clamp(0, 99);
  }

  bool get quotaWillLast => projectedRemainingAtRenewalGb >= 0;

  Duration? get lockdownTimerRemaining {
    if (lockdownTimerEndsAt == null) return null;
    final diff = lockdownTimerEndsAt!.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  int get securityScore {
    var score = 100;
    score -= intruders.length * 18;
    if (routerConfig.password.isEmpty) score -= 12;
    if (routerConfig.username.toLowerCase() == 'admin' &&
        (routerConfig.password.toLowerCase() == 'admin' ||
            routerConfig.password == '1234')) {
      score -= 18;
    }
    if (guestWifi.enabled && guestWifi.expiresAt == null) score -= 10;
    if (!intruderAlertsEnabled) score -= 12;
    if (devices.where((d) => !d.isTrusted && !d.isBlocked).length > 1) {
      score -= 8;
    }
    return score.clamp(15, 100);
  }

  List<String> get securityRecommendations {
    final tips = <String>[];
    if (intruders.isNotEmpty) {
      tips.add('يوجد ${intruders.length} جهاز غير موثوق متصل الآن — راجع تبويب الأجهزة.');
    }
    if (routerConfig.password.isEmpty) {
      tips.add('أضف كلمة مرور قوية للراوتر في الإعدادات لحماية الوصول.');
    }
    if (!intruderAlertsEnabled) {
      tips.add('فعّل تنبيه الأجهزة الغريبة لاكتشاف أي اختراق لحظياً.');
    }
    if (guestWifi.enabled && guestWifi.expiresAt == null) {
      tips.add('حدد مؤقت إغلاق تلقائي لشبكة الضيوف.');
    }
    if (!quotaWillLast) {
      tips.add('معدل استهلاكك الحالي مرتفع — جرّب تفعيل وضع التوفير (Eco Saver).');
    }
    if (tips.isEmpty) {
      tips.add('شبكتك في حالة أمان ممتازة ولا توجد مخاطر ظاهرة حالياً!');
    }
    return tips;
  }

  double get totalDownMbps =>
      devices.fold<double>(0, (sum, d) => sum + (d.isBlocked || !d.isOnline ? 0 : d.downMbps));
  double get totalUpMbps =>
      devices.fold<double>(0, (sum, d) => sum + (d.isBlocked || !d.isOnline ? 0 : d.upMbps));

  NetworkDevice? get topConsumer {
    final active = devices.where((d) => d.isOnline && !d.isBlocked && d.totalMbps > 0).toList();
    if (active.isEmpty) return null;
    active.sort((a, b) => b.totalMbps.compareTo(a.totalMbps));
    return active.first;
  }

  Future<void> init() async {
    NotificationService.instance.onAction = _handleNotificationAction;
    await NotificationService.instance.init();

    await _loadFromStorage();
    if (devices.isEmpty) {
      _seedDemoData();
    }
    _seedInitialChart();
    await refreshWifiInfo(updateGatewayIfDefault: true);
    _lastTraffic = await NativeWifiService.getTrafficStats();

    initialized = true;
    notifyListeners();

    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 1600), (_) => _onTick());
  }

  Future<NativeWifiInfo> refreshWifiInfo({bool updateGatewayIfDefault = false}) async {
    wifiInfo = await NativeWifiService.getNetworkInfo();
    localWifiIp = wifiInfo.localIp ?? await LanScannerService.detectLocalWifiIp();
    if (wifiInfo.gatewayIp != null &&
        wifiInfo.gatewayIp!.isNotEmpty &&
        (updateGatewayIfDefault || routerConfig.gatewayIp == '192.168.1.1')) {
      routerConfig = routerConfig.copyWith(gatewayIp: wifiInfo.gatewayIp!);
    }
    notifyListeners();
    return wifiInfo;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _handleNotificationAction(String actionId, String? payload) {
    if (payload == null) return;
    if (actionId == 'allow_device') {
      allowIntruder(payload);
    } else if (actionId == 'block_device') {
      setDeviceBlocked(payload, true, reason: 'تم الحظر من الإشعار الفوري');
    }
  }

  void _onTick() {
    _tickCount++;
    final now = DateTime.now();
    var changed = false;

    // 1) Guest Wi-Fi auto-close countdown
    if (guestWifi.enabled && guestWifi.expiresAt != null) {
      if (!guestWifi.expiresAt!.isAfter(now)) {
        guestWifi = guestWifi.copyWith(enabled: false, expiresAt: null);
        _addLog(
          LogCategory.guest,
          'انتهى وقت شبكة الضيوف',
          'تم إغلاق الشبكة المؤقتة (${guestWifi.ssid}) تلقائياً.',
        );
        if (activeProfile == NetworkProfile.guest) {
          activeProfile = NetworkProfile.normal;
        }
        changed = true;
      } else {
        changed = true; // refresh countdown display
      }
    }

    // 1b) Focus / Sleep Lockdown countdown timer
    if (lockdownTimerEndsAt != null) {
      if (!lockdownTimerEndsAt!.isAfter(now)) {
        lockdownTimerEndsAt = null;
        if (!lockdownMode) {
          lockdownMode = true;
          devices = devices
              .map((d) => (!d.isImportant && !d.isBlocked)
                  ? d.copyWith(
                      isBlocked: true,
                      blockedByLockdown: true,
                      downMbps: 0,
                      upMbps: 0,
                    )
                  : d)
              .toList();
          _addLog(
            LogCategory.security,
            'انتهى مؤقت التركيز / النوم',
            'تم تفعيل وضع الحماية القصوى تلقائياً وفصل الأجهزة غير المهمة.',
          );
          if (quotaAlertsEnabled) {
            NotificationService.instance.showQuotaAlert(
              title: 'انتهى مؤقت النوم / التركيز',
              body: 'تم تفعيل وضع الحماية القصوى تلقائياً والإبقاء على الأجهزة المهمة فقط.',
            );
          }
        }
        changed = true;
      } else {
        changed = true;
      }
    }

    // 2) Simulate live bandwidth smoothly in Demo Mode (or gentle idle in Live Mode)
    var totalDeltaGb = 0.0;
    devices = devices.map((d) {
      var updated = d;

      // Evaluate schedule automatically
      if (updated.schedule.enabled) {
        final shouldBlock = updated.schedule.shouldBeBlocked(now);
        if (shouldBlock && !updated.blockedBySchedule && !updated.isBlocked) {
          updated = updated.copyWith(
            isBlocked: true,
            blockedBySchedule: true,
            downMbps: 0,
            upMbps: 0,
          );
          _addLog(
            LogCategory.schedule,
            'تفعيل الجدولة: قطع النت',
            'تم فصل الإنترنت عن "${updated.name}" حسب الجدول (${updated.schedule.formatWindow()}).',
          );
          changed = true;
        } else if (!shouldBlock && updated.blockedBySchedule) {
          updated = updated.copyWith(
            isBlocked: false,
            blockedBySchedule: false,
          );
          _addLog(
            LogCategory.schedule,
            'انتهاء الجدولة: إعادة النت',
            'تم إعادة الإنترنت لـ "${updated.name}" تلقائياً.',
          );
          changed = true;
        }
      }

      if (!updated.isOnline || updated.isBlocked) {
        return updated.copyWith(downMbps: 0, upMbps: 0);
      }

      if (!routerConfig.liveMode) {
        final base = _baseSpeedForCategory(updated.category);
        var nextDown = (updated.downMbps * 0.65) +
            ((base + _rng.nextDouble() * base * 1.45) * 0.35);
        var nextUp = (updated.upMbps * 0.6) +
            (((base * 0.16) + _rng.nextDouble() * (base * 0.25)) * 0.4);

        // Enforce bandwidth limiter visually & functionally
        if (updated.speedLimitMbps != null) {
          final maxCap = updated.speedLimitMbps!;
          nextDown = nextDown.clamp(0.05, maxCap);
          nextUp = nextUp.clamp(0.02, max(0.1, maxCap * 0.35));
        }

        // Convert Mbps over 1.6s tick into tiny GB increment (scaled for realistic feel)
        final deltaGb = ((nextDown + nextUp) / 8.0) * 1.6 / 1024.0;
        final newToday = updated.todayUsedGb + deltaGb;
        final newMonth = updated.monthUsedGb + deltaGb;
        totalDeltaGb += deltaGb;

        updated = updated.copyWith(
          downMbps: double.parse(nextDown.toStringAsFixed(2)),
          upMbps: double.parse(nextUp.toStringAsFixed(2)),
          todayUsedGb: newToday,
          monthUsedGb: newMonth,
          lastSeen: now,
        );

        // Enforce Per-Device Daily Limit
        if (updated.dailyLimitGb != null &&
            updated.todayUsedGb >= updated.dailyLimitGb! &&
            !updated.blockedByQuota) {
          updated = updated.copyWith(
            isBlocked: true,
            blockedByQuota: true,
            downMbps: 0,
            upMbps: 0,
          );
          _addLog(
            LogCategory.quota,
            'تجاوز الكوتا اليومية!',
            'تم فصل النت عن "${updated.name}" بعد استهلاك ${updated.dailyLimitGb!.toStringAsFixed(1)} جيجا اليوم.',
          );
          if (quotaAlertsEnabled) {
            NotificationService.instance.showQuotaAlert(
              title: 'انتهت كوتا الجهاز: ${updated.name}',
              body:
                  'تم إيقاف الإنترنت تلقائياً بعد استهلاك ${updated.dailyLimitGb!.toStringAsFixed(1)} جيجا اليوم.',
            );
          }
        }
        changed = true;
      }

      return updated;
    }).toList();

    if (totalDeltaGb > 0) {
      quota = quota.copyWith(usedGb: (quota.usedGb + totalDeltaGb).clamp(0, quota.totalGb));
      _checkQuotaThresholds();
    }

    // Real Android TrafficStats delta for live mode (shows actual phone Mbps!)
    var chartDown = totalDownMbps;
    var chartUp = totalUpMbps;
    if (routerConfig.liveMode) {
      _sampleRealTrafficAsync();
      chartDown = phoneDownMbps;
      chartUp = phoneUpMbps;
    }

    history.add(BandwidthSample(
      time: now,
      downMbps: double.parse(chartDown.toStringAsFixed(2)),
      upMbps: double.parse(chartUp.toStringAsFixed(2)),
    ));
    if (history.length > 36) {
      history.removeAt(0);
    }

    if (_tickCount % 6 == 0) {
      _refreshWifiSilent();
    }

    // Update persistent live monitor notification every ~4.8s
    if (_tickCount % 3 == 0 && liveNotificationEnabled) {
      NotificationService.instance.updateLiveMonitorNotification(
        enabled: true,
        downMbps: chartDown,
        upMbps: chartUp,
        onlineCount: onlineCount,
        blockedCount: blockedCount,
        lockdownActive: lockdownMode,
      );
    }

    // Periodically persist usage
    if (_tickCount % 12 == 0) {
      _saveToStorage();
    }

    if (changed || !routerConfig.liveMode || routerConfig.liveMode) {
      notifyListeners();
    }
  }

  Future<void> _sampleRealTrafficAsync() async {
    final snap = await NativeWifiService.getTrafficStats();
    if (snap == null) return;
    final prev = _lastTraffic;
    _lastTraffic = snap;
    if (prev == null) return;
    final dtSec = (snap.timestampMs - prev.timestampMs) / 1000.0;
    if (dtSec <= 0.2) return;
    final dRx = snap.rxBytes - prev.rxBytes;
    final dTx = snap.txBytes - prev.txBytes;
    if (dRx >= 0 && dTx >= 0) {
      phoneDownMbps = double.parse(((dRx * 8) / (dtSec * 1000000.0)).clamp(0, 999).toStringAsFixed(2));
      phoneUpMbps = double.parse(((dTx * 8) / (dtSec * 1000000.0)).clamp(0, 999).toStringAsFixed(2));
      final deltaGb = (dRx + dTx) / (1024 * 1024 * 1024);
      if (deltaGb > 0 && deltaGb < 0.5) {
        quota = quota.copyWith(usedGb: (quota.usedGb + deltaGb).clamp(0, quota.totalGb));
      }
    }
  }

  Future<void> _refreshWifiSilent() async {
    final info = await NativeWifiService.getNetworkInfo();
    wifiInfo = info;
    if (info.localIp != null) localWifiIp = info.localIp;
  }

  void _checkQuotaThresholds() {
    if (!quotaAlertsEnabled) return;
    final ratio = quota.usedRatio;
    if (ratio >= 0.95 && !quota.alerted95) {
      quota = quota.copyWith(alerted95: true);
      NotificationService.instance.showQuotaAlert(
        title: 'تحذير حرج: استهلكت 95% من الباقة!',
        body: 'المتبقي فقط ${quota.remainingGb.toStringAsFixed(1)} جيجا حتى موعد التجديد.',
      );
      _addLog(
        LogCategory.quota,
        'تحذير حرج للباقة (95%)',
        'المتبقي ${quota.remainingGb.toStringAsFixed(1)} جيجا فقط.',
      );
    } else if (ratio >= 0.80 && !quota.alerted80) {
      quota = quota.copyWith(alerted80: true);
      NotificationService.instance.showQuotaAlert(
        title: 'تنبيه الباقة: تجاوزت 80%',
        body:
            'المسموح يومياً الآن ${quota.dailyAllowanceGb.toStringAsFixed(2)} جيجا لتكفي لآخر الشهر.',
      );
      _addLog(
        LogCategory.quota,
        'تنبيه استهلاك الباقة (80%)',
        'المسموح يومياً ${quota.dailyAllowanceGb.toStringAsFixed(2)} جيجا.',
      );
    }
  }

  double _baseSpeedForCategory(DeviceCategory cat) {
    switch (cat) {
      case DeviceCategory.pc:
        return 4.2;
      case DeviceCategory.tv:
        return 5.1;
      case DeviceCategory.console:
        return 2.8;
      case DeviceCategory.laptop:
        return 2.1;
      case DeviceCategory.phone:
        return 1.3;
      case DeviceCategory.tablet:
        return 1.5;
      case DeviceCategory.iot:
        return 0.35;
      case DeviceCategory.unknown:
        return 2.4;
    }
  }

  // --- USER ACTIONS ---

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> updateQuotaPlan({
    required double totalGb,
    required double usedGb,
    required int renewalDay,
    required String planName,
  }) async {
    quota = QuotaPlan(
      totalGb: totalGb,
      usedGb: usedGb.clamp(0, totalGb),
      renewalDay: renewalDay.clamp(1, 28),
      planName: planName.trim().isEmpty ? 'باقة الإنترنت' : planName.trim(),
      alerted80: (usedGb / totalGb) >= 0.80,
      alerted95: (usedGb / totalGb) >= 0.95,
    );
    _addLog(
      LogCategory.quota,
      'تحديث إعدادات الباقة',
      '$planName • ${totalGb.toStringAsFixed(0)} GB (المستهلك ${usedGb.toStringAsFixed(1)} GB)',
    );
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> toggleLockdownMode(bool enable) async {
    lockdownMode = enable;
    var affected = 0;

    devices = devices.map((d) {
      if (enable) {
        if (!d.isImportant && !d.isBlocked) {
          affected++;
          return d.copyWith(
            isBlocked: true,
            blockedByLockdown: true,
            downMbps: 0,
            upMbps: 0,
          );
        }
        return d;
      } else {
        if (d.blockedByLockdown) {
          affected++;
          return d.copyWith(
            isBlocked: false,
            blockedByLockdown: false,
          );
        }
        return d;
      }
    }).toList();

    _addLog(
      LogCategory.security,
      enable ? 'تفعيل وضع الحماية القصوى' : 'إيقاف وضع الحماية القصوى',
      enable
          ? 'تم حظر $affected جهاز غير مصنف "مهم" والإبقاء على الأجهزة المهمة فقط.'
          : 'تم إعادة السماح لـ $affected جهاز محجوز بسبب وضع الحماية.',
    );

    notifyListeners();
    await _saveToStorage();
  }

  Future<RouterActionResult> setDeviceBlocked(
    String deviceId,
    bool blocked, {
    String? reason,
  }) async {
    final idx = devices.indexWhere((d) => d.id == deviceId);
    if (idx == -1) {
      return const RouterActionResult(
        ok: false,
        appliedOnRouter: false,
        messageAr: 'الجهاز غير موجود.',
      );
    }
    final dev = devices[idx];
    var result = RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      needsWebViewHelper: routerConfig.liveMode,
      messageAr: blocked
          ? 'تم حظر "${dev.name}" في الوضع التجريبي.'
          : 'تم السماح لـ "${dev.name}" في الوضع التجريبي.',
    );

    if (routerConfig.liveMode) {
      result = await RouterService.adapterFor(routerConfig.brand)
          .setDeviceBlocked(routerConfig, dev, blocked);
    }

    devices[idx] = dev.copyWith(
      isBlocked: blocked,
      appliedOnRouter: blocked ? result.appliedOnRouter : false,
      isIntruder: blocked ? dev.isIntruder : false,
      blockedByLockdown: false,
      blockedByQuota: blocked ? dev.blockedByQuota : false,
      blockedBySchedule: blocked ? dev.blockedBySchedule : false,
      downMbps: blocked ? 0 : dev.downMbps,
      upMbps: blocked ? 0 : dev.upMbps,
    );

    _addLog(
      LogCategory.device,
      blocked
          ? 'حظر جهاز: ${dev.name}${result.appliedOnRouter ? ' (على الراوتر ✓)' : (routerConfig.liveMode ? ' (محلي فقط)' : '')}'
          : 'السماح لجهاز: ${dev.name}',
      reason ?? 'IP: ${dev.ip} • MAC: ${dev.mac}',
    );

    notifyListeners();
    await _saveToStorage();
    return result;
  }

  Future<void> confirmRouterBlockApplied(String deviceId, bool blocked) async {
    final idx = devices.indexWhere((d) => d.id == deviceId);
    if (idx == -1) return;
    final dev = devices[idx];
    devices[idx] = dev.copyWith(
      isBlocked: blocked,
      appliedOnRouter: blocked,
      downMbps: blocked ? 0 : dev.downMbps,
      upMbps: blocked ? 0 : dev.upMbps,
    );
    _addLog(
      LogCategory.router,
      blocked
          ? 'تأكيد حظر "${dev.name}" على الراوتر ✓'
          : 'تأكيد رفع حظر "${dev.name}" من الراوتر ✓',
      'MAC: ${dev.mac} • IP: ${dev.ip}',
    );
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> mergeImportedRouterDevices(List<NetworkDevice> imported) async {
    final byMac = <String, NetworkDevice>{};
    for (final d in devices) {
      if (d.source != 'demo' || !routerConfig.liveMode) {
        final key = d.mac.contains(':') ? d.mac.toUpperCase() : d.ip;
        byMac[key] = d;
      }
    }
    for (final imp in imported) {
      final key = imp.mac.contains(':') ? imp.mac.toUpperCase() : imp.ip;
      final existing = byMac[key];
      if (existing != null) {
        byMac[key] = existing.copyWith(
          ip: imp.ip,
          mac: imp.mac,
          isOnline: true,
          lastSeen: DateTime.now(),
          source: 'router',
          name: existing.source == 'demo' ? imp.name : existing.name,
        );
      } else {
        byMac[key] = imp;
      }
    }
    devices = byMac.values.toList()
      ..sort((a, b) {
        final la = int.tryParse(a.ip.split('.').last) ?? 999;
        final lb = int.tryParse(b.ip.split('.').last) ?? 999;
        return la.compareTo(lb);
      });
    routerConfig = routerConfig.copyWith(liveMode: true);
    _addLog(
      LogCategory.router,
      'استيراد الأجهزة من الراوتر',
      'تم استيراد ${imported.length} جهاز بالـ MAC والاسم الحقيقي.',
    );
    notifyListeners();
    await _saveToStorage();
  }

  Future<RouterClientFetchResult> fetchClientsFromRouterApi() async {
    final res = await RouterService.adapterFor(routerConfig.brand)
        .fetchClients(routerConfig);
    if (res.ok && res.devices.isNotEmpty) {
      await mergeImportedRouterDevices(res.devices);
    }
    return res;
  }

  Future<void> allowIntruder(String deviceId) async {
    final idx = devices.indexWhere((d) => d.id == deviceId);
    if (idx == -1) return;
    final dev = devices[idx];
    devices[idx] = dev.copyWith(
      isIntruder: false,
      isTrusted: true,
      isBlocked: false,
      appliedOnRouter: false,
      blockedByLockdown: false,
    );
    _addLog(
      LogCategory.security,
      'السماح لجهاز جديد: ${dev.name}',
      'تمت إضافته إلى قائمة الأجهزة الموثوقة (${dev.mac}).',
    );
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> updateDevice(NetworkDevice updated, {bool logSpeedLimit = false}) async {
    final idx = devices.indexWhere((d) => d.id == updated.id);
    if (idx == -1) return;
    devices[idx] = updated;

    if (logSpeedLimit) {
      final lim = updated.speedLimitMbps;
      _addLog(
        LogCategory.device,
        lim == null
            ? 'إلغاء تحديد السرعة: ${updated.name}'
            : 'تحديد سرعة ${updated.name}',
        lim == null ? 'السرعة مفتوحة بالكامل' : 'الحد الأقصى ${lim.toStringAsFixed(1)} Mbps',
      );
      if (routerConfig.liveMode) {
        await RouterService.adapterFor(routerConfig.brand)
            .setBandwidthLimit(routerConfig, updated, lim);
      }
    }

    notifyListeners();
    await _saveToStorage();
  }

  Future<void> simulateIntruderAlert() async {
    final rnd = _rng.nextInt(90) + 10;
    final macSuffix = _rng.nextInt(0xEF) + 0x10;
    final mac =
        'A4:5E:60:7C:${rnd.toString().padLeft(2, '0')}:${macSuffix.toRadixString(16).toUpperCase().padLeft(2, '0')}';
    final dev = NetworkDevice(
      id: 'intruder_${DateTime.now().millisecondsSinceEpoch}',
      name: 'هاتف غير معروف #$rnd',
      vendor: 'جهاز غريب',
      ip: '192.168.1.${110 + _rng.nextInt(80)}',
      mac: mac,
      category: DeviceCategory.unknown,
      isOnline: true,
      isBlocked: false,
      isTrusted: false,
      isImportant: false,
      isIntruder: true,
      downMbps: 3.6,
      upMbps: 0.4,
      todayUsedGb: 0.08,
      monthUsedGb: 0.08,
      lastSeen: DateTime.now(),
      source: 'demo',
    );
    devices.insert(0, dev);
    _addLog(
      LogCategory.security,
      'تنبيه جهاز غريب!',
      'اتصل جهاز غير مسجل: ${dev.name} • MAC: ${dev.mac}',
    );
    if (intruderAlertsEnabled) {
      await NotificationService.instance.showIntruderAlert(
        deviceId: dev.id,
        deviceName: dev.name,
        mac: dev.mac,
        ip: dev.ip,
      );
    }
    notifyListeners();
    await _saveToStorage();
  }

  Future<LanScanResult> runRealLanScan() async {
    isScanning = true;
    scanProgress = 0.03;
    scanPhaseAr = 'جاري بدء الفحص...';
    notifyListeners();

    final res = await LanScannerService.scanSubnet(
      overrideGateway: routerConfig.gatewayIp,
      onProgress: (p, phase) {
        scanProgress = p;
        scanPhaseAr = phase;
        notifyListeners();
      },
    );

    localWifiIp = res.localIp ?? localWifiIp;
    if (res.gatewayIp != null && res.gatewayIp!.isNotEmpty) {
      routerConfig = routerConfig.copyWith(gatewayIp: res.gatewayIp!);
    }
    await _refreshWifiSilent();
    lastScanMessage = res.messageAr;
    isScanning = false;
    scanProgress = 1;
    scanPhaseAr = '';

    if (res.devices.isNotEmpty) {
      final byIp = <String, NetworkDevice>{
        for (final d in devices)
          if (!routerConfig.liveMode || d.source != 'demo') d.ip: d,
      };
      for (final found in res.devices) {
        final existing = byIp[found.ip];
        if (existing != null && (existing.source == 'lan' || existing.source == 'router')) {
          final betterMac = found.mac.contains(':') && !existing.mac.contains(':');
          byIp[found.ip] = existing.copyWith(
            isOnline: true,
            lastSeen: DateTime.now(),
            mac: betterMac ? found.mac : existing.mac,
          );
        } else if (existing == null) {
          byIp[found.ip] = found;
          if (found.isIntruder && intruderAlertsEnabled) {
            NotificationService.instance.showIntruderAlert(
              deviceId: found.id,
              deviceName: found.name,
              mac: found.mac,
              ip: found.ip,
            );
          }
        }
      }
      devices = byIp.values.toList()
        ..sort((a, b) {
          if (a.ip == res.gatewayIp) return -1;
          if (b.ip == res.gatewayIp) return 1;
          final la = int.tryParse(a.ip.split('.').last) ?? 999;
          final lb = int.tryParse(b.ip.split('.').last) ?? 999;
          return la.compareTo(lb);
        });
      _addLog(LogCategory.router, 'فحص الشبكة متعددة الطبقات', res.messageAr);
    }

    notifyListeners();
    await _saveToStorage();
    return res;
  }

  Future<void> updateRouterConfig(RouterConnectionConfig config) async {
    final switchedMode = config.liveMode != routerConfig.liveMode;
    routerConfig = config;
    if (switchedMode) {
      _addLog(
        LogCategory.router,
        config.liveMode ? 'التبديل للوضع الفعلي (Live LAN)' : 'التبديل للوضع التجريبي',
        'العنوان: ${config.baseUrl} • النوع: ${config.brand.shortLabel}',
      );
      if (!config.liveMode && devices.where((d) => d.source == 'demo').isEmpty) {
        _seedDemoData();
      }
    }
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> updateGuestWifi(GuestWifiConfig config, {bool startTimer = false}) async {
    if (startTimer && config.enabled) {
      guestWifi = config.copyWith(
        expiresAt: DateTime.now().add(Duration(minutes: config.durationMinutes)),
      );
      activeProfile = NetworkProfile.guest;
      _addLog(
        LogCategory.guest,
        'تفعيل شبكة الضيوف',
        '${config.ssid} • تغلق تلقائياً بعد ${config.durationMinutes} دقيقة.',
      );
    } else if (!config.enabled && guestWifi.enabled) {
      guestWifi = config.copyWith(expiresAt: null);
      if (activeProfile == NetworkProfile.guest) {
        activeProfile = NetworkProfile.normal;
      }
      _addLog(LogCategory.guest, 'إغلاق شبكة الضيوف', 'تم إيقاف ${config.ssid}.');
    } else {
      guestWifi = config;
    }
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> applyProfile(NetworkProfile profile) async {
    activeProfile = profile;
    if (profile == NetworkProfile.work) {
      // Work/Studio mode: limit TVs & consoles, boost studio PC/laptop
      devices = devices.map((d) {
        if (d.category == DeviceCategory.tv || d.category == DeviceCategory.console) {
          return d.copyWith(speedLimitMbps: 1.0);
        }
        if (d.isImportant) {
          return d.copyWith(isBlocked: false, speedLimitMbps: null);
        }
        return d;
      }).toList();
      _addLog(
        LogCategory.device,
        'تفعيل وضع الشغل والاستوديو',
        'تم تقليل سرعة الشاشات والألعاب وإعطاء الأولوية للأجهزة المهمة.',
      );
    } else if (profile == NetworkProfile.guest) {
      await updateGuestWifi(guestWifi.copyWith(enabled: true), startTimer: true);
      return;
    } else {
      // Normal mode: clear temporary limits applied by work mode on TVs/consoles
      devices = devices.map((d) {
        if ((d.category == DeviceCategory.tv || d.category == DeviceCategory.console) &&
            d.speedLimitMbps == 1.0) {
          return d.copyWith(speedLimitMbps: null);
        }
        return d;
      }).toList();
      _addLog(LogCategory.device, 'تفعيل الوضع العادي', 'تمت إعادة توزيع السرعة للوضع الطبيعي.');
    }
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> updateLineStats(LineStats stats) async {
    lineStats = stats;
    _addLog(
      LogCategory.router,
      'تحديث قراءات خط التليفون',
      'SNR: ${stats.snrDownDb} dB (${stats.snrRatingAr}) • أقصى سرعة: ${stats.maxDownMbps} Mbps',
    );
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> addSpeedTestResult(SpeedTestResult result) async {
    speedHistory.insert(0, result);
    if (speedHistory.length > 30) speedHistory = speedHistory.sublist(0, 30);
    _addLog(
      LogCategory.speed,
      'اختبار سرعة جديد (${result.isDemo ? 'تجريبي' : 'فعلي'})',
      'تحميل ${result.downloadMbps} Mbps • رفع ${result.uploadMbps} Mbps • Ping ${result.pingMs} ms',
    );
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> toggleNotificationPrefs({
    bool? liveMonitor,
    bool? intruders,
    bool? quotaAlerts,
  }) async {
    if (liveMonitor != null) {
      liveNotificationEnabled = liveMonitor;
      await NotificationService.instance.updateLiveMonitorNotification(
        enabled: liveMonitor,
        downMbps: totalDownMbps,
        upMbps: totalUpMbps,
        onlineCount: onlineCount,
        blockedCount: blockedCount,
        lockdownActive: lockdownMode,
      );
    }
    if (intruders != null) intruderAlertsEnabled = intruders;
    if (quotaAlerts != null) quotaAlertsEnabled = quotaAlerts;
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> resetDemoData() async {
    lockdownMode = false;
    activeProfile = NetworkProfile.normal;
    routerConfig = routerConfig.copyWith(liveMode: false);
    quota = const QuotaPlan();
    guestWifi = const GuestWifiConfig();
    lineStats = LineStats(updatedAt: DateTime.now());
    _seedDemoData();
    _seedInitialChart();
    _addLog(LogCategory.router, 'إعادة ضبط البيانات التجريبية', 'تم استعادة الوضع الافتراضي.');
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> toggleEcoSaverMode(bool enable) async {
    ecoSaverMode = enable;
    var count = 0;
    devices = devices.map((d) {
      if (!d.isImportant &&
          (d.category == DeviceCategory.tv ||
              d.category == DeviceCategory.tablet ||
              d.category == DeviceCategory.console)) {
        count++;
        if (enable) {
          return d.copyWith(speedLimitMbps: 1.5);
        } else if (d.speedLimitMbps == 1.5) {
          return d.copyWith(speedLimitMbps: null);
        }
      }
      return d;
    }).toList();
    _addLog(
      LogCategory.quota,
      enable ? 'تفعيل وضع التوفير (Eco Saver)' : 'إيقاف وضع التوفير',
      enable
          ? 'تم تحديد سرعة $count أجهزة ترفيهية على 1.5 Mbps لحماية الباقة.'
          : 'تمت إعادة السرعة الطبيعية للأجهزة الترفيهية.',
    );
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> startLockdownTimer(int minutes) async {
    lockdownTimerEndsAt = DateTime.now().add(Duration(minutes: minutes));
    _addLog(
      LogCategory.security,
      'بدء مؤقت الحماية / النوم',
      'سيتم تفعيل وضع Lockdown تلقائياً بعد $minutes دقيقة.',
    );
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> cancelLockdownTimer() async {
    lockdownTimerEndsAt = null;
    _addLog(
      LogCategory.security,
      'إلغاء مؤقت الحماية / النوم',
      'تم إيقاف العد التنازلي قبل التنفيذ.',
    );
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> addManualDevice({
    required String name,
    required String ip,
    required String mac,
    required DeviceCategory category,
    required bool isImportant,
  }) async {
    final dev = NetworkDevice(
      id: 'manual_${DateTime.now().millisecondsSinceEpoch}',
      name: name.trim(),
      vendor: LanScannerService.lookupVendor(mac),
      ip: ip.trim().isEmpty ? '192.168.1.99' : ip.trim(),
      mac: mac.trim().toUpperCase(),
      category: category,
      isOnline: true,
      isTrusted: true,
      isImportant: isImportant,
      lastSeen: DateTime.now(),
      source: routerConfig.liveMode ? 'lan' : 'demo',
    );
    devices.insert(0, dev);
    _addLog(
      LogCategory.device,
      'إضافة جهاز يدوياً: ${dev.name}',
      'IP: ${dev.ip} • MAC: ${dev.mac}',
    );
    notifyListeners();
    await _saveToStorage();
  }

  Future<void> removeDevice(String deviceId) async {
    final idx = devices.indexWhere((d) => d.id == deviceId);
    if (idx == -1) return;
    final name = devices[idx].name;
    devices.removeAt(idx);
    _addLog(LogCategory.device, 'حذف جهاز من القائمة', name);
    notifyListeners();
    await _saveToStorage();
  }

  String exportBackupJson() {
    final data = {
      'app': 'RouterGuard Pro',
      'version': '2.0.0',
      'exportedAt': DateTime.now().toIso8601String(),
      'quota': quota.toJson(),
      'devices': devices.map((d) => d.toJson()).toList(),
      'lineStats': lineStats.toJson(),
      'guestWifi': guestWifi.toJson(),
      'weeklyDailyGb': weeklyDailyGb,
      'routerConfig': routerConfig.copyWith(password: '').toJson(),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  Future<bool> importBackupJson(String jsonStr) async {
    try {
      final j = jsonDecode(jsonStr) as Map<String, dynamic>;
      if (j['quota'] is Map<String, dynamic>) {
        quota = QuotaPlan.fromJson(j['quota'] as Map<String, dynamic>);
      }
      if (j['devices'] is List) {
        devices = (j['devices'] as List)
            .whereType<Map<String, dynamic>>()
            .map(NetworkDevice.fromJson)
            .toList();
      }
      if (j['lineStats'] is Map<String, dynamic>) {
        lineStats = LineStats.fromJson(j['lineStats'] as Map<String, dynamic>);
      }
      if (j['guestWifi'] is Map<String, dynamic>) {
        guestWifi =
            GuestWifiConfig.fromJson(j['guestWifi'] as Map<String, dynamic>);
      }
      if (j['weeklyDailyGb'] is List) {
        weeklyDailyGb = (j['weeklyDailyGb'] as List)
            .map((e) => (e as num).toDouble())
            .toList();
      }
      if (j['routerConfig'] is Map<String, dynamic>) {
        final prevPass = routerConfig.password;
        routerConfig = RouterConnectionConfig.fromJson(
          j['routerConfig'] as Map<String, dynamic>,
        );
        if (routerConfig.password.isEmpty && prevPass.isNotEmpty) {
          routerConfig = routerConfig.copyWith(password: prevPass);
        }
      }
      _addLog(
        LogCategory.router,
        'استعادة نسخة احتياطية',
        'تم استعادة ${devices.length} جهاز وإعدادات الباقة بنجاح.',
      );
      notifyListeners();
      await _saveToStorage();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearLogs() async {
    logs = [];
    notifyListeners();
    await _saveToStorage();
  }

  void _addLog(LogCategory category, String title, String details) {
    logs.insert(
      0,
      AppLogEntry(
        id: 'log_${DateTime.now().microsecondsSinceEpoch}',
        timestamp: DateTime.now(),
        category: category,
        title: title,
        details: details,
      ),
    );
    if (logs.length > 200) logs = logs.sublist(0, 200);
  }

  void _seedInitialChart() {
    history = [];
    final now = DateTime.now();
    for (var i = 24; i >= 0; i--) {
      history.add(BandwidthSample(
        time: now.subtract(Duration(milliseconds: i * 1600)),
        downMbps: 10.5 + _rng.nextDouble() * 14.0,
        upMbps: 1.4 + _rng.nextDouble() * 2.8,
      ));
    }
  }

  void _seedDemoData() {
    final now = DateTime.now();
    devices = [
      NetworkDevice(
        id: 'dev_studio_pc',
        name: 'كمبيوتر الاستوديو (الرئيسي)',
        vendor: 'Intel / Windows',
        ip: '192.168.1.10',
        mac: '00:1B:21:8F:32:A1',
        category: DeviceCategory.pc,
        isOnline: true,
        isTrusted: true,
        isImportant: true,
        downMbps: 6.4,
        upMbps: 1.8,
        todayUsedGb: 3.85,
        monthUsedGb: 48.2,
        lastSeen: now,
      ),
      NetworkDevice(
        id: 'dev_abdo_phone',
        name: 'موبايل عبده',
        vendor: 'Samsung',
        ip: '192.168.1.14',
        mac: '34:23:BA:44:9E:12',
        category: DeviceCategory.phone,
        isOnline: true,
        isTrusted: true,
        isImportant: true,
        downMbps: 2.1,
        upMbps: 0.4,
        todayUsedGb: 1.42,
        monthUsedGb: 19.6,
        lastSeen: now,
      ),
      NetworkDevice(
        id: 'dev_smart_tv',
        name: 'شاشة الصالة الذكية 4K',
        vendor: 'LG Smart TV',
        ip: '192.168.1.22',
        mac: '78:02:F8:6A:11:C3',
        category: DeviceCategory.tv,
        isOnline: true,
        isTrusted: true,
        isImportant: false,
        downMbps: 8.6,
        upMbps: 0.5,
        todayUsedGb: 2.91,
        monthUsedGb: 26.8,
        dailyLimitGb: 4.0,
        schedule: const DeviceSchedule(
          enabled: true,
          startMinutes: 0,
          endMinutes: 420,
          blockDuringWindow: true,
        ),
        lastSeen: now,
      ),
      NetworkDevice(
        id: 'dev_laptop',
        name: 'لابتوب الشغل',
        vendor: 'Apple',
        ip: '192.168.1.18',
        mac: 'A4:83:E7:21:55:B0',
        category: DeviceCategory.laptop,
        isOnline: true,
        isTrusted: true,
        isImportant: true,
        downMbps: 1.9,
        upMbps: 0.6,
        todayUsedGb: 0.94,
        monthUsedGb: 10.4,
        lastSeen: now,
      ),
      NetworkDevice(
        id: 'dev_kids_tab',
        name: 'تابلت الأولاد',
        vendor: 'Xiaomi',
        ip: '192.168.1.35',
        mac: '64:CE:01:82:D7:09',
        category: DeviceCategory.tablet,
        isOnline: true,
        isTrusted: true,
        isImportant: false,
        downMbps: 1.4,
        upMbps: 0.2,
        todayUsedGb: 1.65,
        monthUsedGb: 7.4,
        speedLimitMbps: 2.0,
        dailyLimitGb: 2.0,
        lastSeen: now,
      ),
      NetworkDevice(
        id: 'dev_cam',
        name: 'كاميرا مدخل الاستوديو',
        vendor: 'Espressif IoT',
        ip: '192.168.1.40',
        mac: '24:0A:C4:11:9F:E8',
        category: DeviceCategory.iot,
        isOnline: true,
        isTrusted: true,
        isImportant: true,
        downMbps: 0.25,
        upMbps: 0.45,
        todayUsedGb: 0.32,
        monthUsedGb: 5.1,
        lastSeen: now,
      ),
      NetworkDevice(
        id: 'dev_unknown_demo',
        name: 'Android-Guest-X9',
        vendor: 'Oppo / Realme',
        ip: '192.168.1.119',
        mac: 'AC:63:BE:99:14:F2',
        category: DeviceCategory.unknown,
        isOnline: true,
        isTrusted: false,
        isImportant: false,
        isIntruder: true,
        downMbps: 3.2,
        upMbps: 0.3,
        todayUsedGb: 0.45,
        monthUsedGb: 0.45,
        lastSeen: now,
      ),
    ];

    speedHistory = [
      SpeedTestResult(
        id: 'spd_seed_1',
        timestamp: now.subtract(const Duration(hours: 6)),
        downloadMbps: 31.8,
        uploadMbps: 4.1,
        pingMs: 28,
        jitterMs: 3,
        serverName: 'محاكاة تجريبية',
        isDemo: true,
      ),
      SpeedTestResult(
        id: 'spd_seed_2',
        timestamp: now.subtract(const Duration(days: 1)),
        downloadMbps: 29.4,
        uploadMbps: 3.7,
        pingMs: 34,
        jitterMs: 5,
        serverName: 'محاكاة تجريبية',
        isDemo: true,
      ),
    ];

    logs = [
      AppLogEntry(
        id: 'seed_l1',
        timestamp: now.subtract(const Duration(minutes: 4)),
        category: LogCategory.security,
        title: 'تنبيه جهاز غريب!',
        details: 'تم اكتشاف Android-Guest-X9 (AC:63:BE:99:14:F2) غير مسجل في الموثوقين.',
      ),
      AppLogEntry(
        id: 'seed_l2',
        timestamp: now.subtract(const Duration(hours: 2)),
        category: LogCategory.device,
        title: 'تحديد سرعة تابلت الأولاد',
        details: 'تم ضبط السرعة القصوى على 2.0 Mbps لتوفير الباقة.',
      ),
      AppLogEntry(
        id: 'seed_l3',
        timestamp: now.subtract(const Duration(hours: 5)),
        category: LogCategory.schedule,
        title: 'جدولة شاشة الصالة',
        details: 'قطع الإنترنت تلقائياً يومياً من 12:00 ص ← 7:00 ص.',
      ),
    ];
  }

  Future<void> _saveToStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = {
        'themeMode': themeMode.name,
        'quota': quota.toJson(),
        'devices': devices.map((d) => d.toJson()).toList(),
        'lineStats': lineStats.toJson(),
        'speedHistory': speedHistory.map((s) => s.toJson()).toList(),
        'guestWifi': guestWifi.toJson(),
        'logs': logs.take(120).map((l) => l.toJson()).toList(),
        'routerConfig': routerConfig.toJson(),
        'activeProfile': activeProfile.name,
        'lockdownMode': lockdownMode,
        'ecoSaverMode': ecoSaverMode,
        'lockdownTimerEndsAt': lockdownTimerEndsAt?.toIso8601String(),
        'weeklyDailyGb': weeklyDailyGb,
        'liveNotificationEnabled': liveNotificationEnabled,
        'intruderAlertsEnabled': intruderAlertsEnabled,
        'quotaAlertsEnabled': quotaAlertsEnabled,
      };
      await prefs.setString(_storageKey, jsonEncode(data));
    } catch (_) {}
  }

  Future<void> _loadFromStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;

      themeMode = ThemeMode.values.firstWhere(
        (m) => m.name == j['themeMode'],
        orElse: () => ThemeMode.dark,
      );
      if (j['quota'] is Map<String, dynamic>) {
        quota = QuotaPlan.fromJson(j['quota'] as Map<String, dynamic>);
      }
      if (j['devices'] is List) {
        devices = (j['devices'] as List)
            .whereType<Map<String, dynamic>>()
            .map(NetworkDevice.fromJson)
            .toList();
      }
      if (j['lineStats'] is Map<String, dynamic>) {
        lineStats = LineStats.fromJson(j['lineStats'] as Map<String, dynamic>);
      }
      if (j['speedHistory'] is List) {
        speedHistory = (j['speedHistory'] as List)
            .whereType<Map<String, dynamic>>()
            .map(SpeedTestResult.fromJson)
            .toList();
      }
      if (j['guestWifi'] is Map<String, dynamic>) {
        guestWifi =
            GuestWifiConfig.fromJson(j['guestWifi'] as Map<String, dynamic>);
      }
      if (j['logs'] is List) {
        logs = (j['logs'] as List)
            .whereType<Map<String, dynamic>>()
            .map(AppLogEntry.fromJson)
            .toList();
      }
      if (j['routerConfig'] is Map<String, dynamic>) {
        routerConfig = RouterConnectionConfig.fromJson(
            j['routerConfig'] as Map<String, dynamic>);
      }
      activeProfile = NetworkProfile.values.firstWhere(
        (p) => p.name == j['activeProfile'],
        orElse: () => NetworkProfile.normal,
      );
      lockdownMode = j['lockdownMode'] as bool? ?? false;
      ecoSaverMode = j['ecoSaverMode'] as bool? ?? false;
      lockdownTimerEndsAt =
          DateTime.tryParse(j['lockdownTimerEndsAt'] as String? ?? '');
      if (j['weeklyDailyGb'] is List) {
        weeklyDailyGb = (j['weeklyDailyGb'] as List)
            .map((e) => (e as num).toDouble())
            .toList();
      }
      liveNotificationEnabled = j['liveNotificationEnabled'] as bool? ?? true;
      intruderAlertsEnabled = j['intruderAlertsEnabled'] as bool? ?? true;
      quotaAlertsEnabled = j['quotaAlertsEnabled'] as bool? ?? true;
    } catch (_) {}
  }
}
