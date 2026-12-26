import 'package:flutter/material.dart';

enum DeviceCategory {
  phone,
  pc,
  laptop,
  tv,
  tablet,
  console,
  iot,
  unknown;

  String get labelAr {
    switch (this) {
      case DeviceCategory.phone:
        return 'موبايل';
      case DeviceCategory.pc:
        return 'كمبيوتر';
      case DeviceCategory.laptop:
        return 'لابتوب';
      case DeviceCategory.tv:
        return 'شاشة ذكية';
      case DeviceCategory.tablet:
        return 'تابلت';
      case DeviceCategory.console:
        return 'بلايستيشن / كونسول';
      case DeviceCategory.iot:
        return 'كاميرا / ذكي';
      case DeviceCategory.unknown:
        return 'جهاز غير معروف';
    }
  }

  IconData get icon {
    switch (this) {
      case DeviceCategory.phone:
        return Icons.smartphone_rounded;
      case DeviceCategory.pc:
        return Icons.desktop_windows_rounded;
      case DeviceCategory.laptop:
        return Icons.laptop_mac_rounded;
      case DeviceCategory.tv:
        return Icons.tv_rounded;
      case DeviceCategory.tablet:
        return Icons.tablet_android_rounded;
      case DeviceCategory.console:
        return Icons.sports_esports_rounded;
      case DeviceCategory.iot:
        return Icons.videocam_rounded;
      case DeviceCategory.unknown:
        return Icons.device_unknown_rounded;
    }
  }
}

class DeviceSchedule {
  final bool enabled;
  final int startMinutes; // minutes since midnight (e.g. 0 = 00:00)
  final int endMinutes; // minutes since midnight (e.g. 420 = 07:00)
  final List<int> activeDays; // 1 = Mon ... 7 = Sun
  final bool blockDuringWindow; // true = block inside window, false = allow only inside window

  const DeviceSchedule({
    this.enabled = false,
    this.startMinutes = 0,
    this.endMinutes = 420,
    this.activeDays = const [1, 2, 3, 4, 5, 6, 7],
    this.blockDuringWindow = true,
  });

  TimeOfDay get startTime =>
      TimeOfDay(hour: startMinutes ~/ 60, minute: startMinutes % 60);

  TimeOfDay get endTime =>
      TimeOfDay(hour: endMinutes ~/ 60, minute: endMinutes % 60);

  bool shouldBeBlocked(DateTime now) {
    if (!enabled) return false;
    if (!activeDays.contains(now.weekday)) return false;
    final current = now.hour * 60 + now.minute;
    bool inWindow;
    if (startMinutes <= endMinutes) {
      inWindow = current >= startMinutes && current < endMinutes;
    } else {
      // Crosses midnight (e.g., 23:00 -> 07:00)
      inWindow = current >= startMinutes || current < endMinutes;
    }
    return blockDuringWindow ? inWindow : !inWindow;
  }

  String formatWindow() {
    String fmt(int mins) {
      final h = (mins ~/ 60) % 24;
      final m = mins % 60;
      final period = h >= 12 ? 'م' : 'ص';
      final h12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
      return '${h12.toString()}:${m.toString().padLeft(2, '0')} $period';
    }

    return '${fmt(startMinutes)} ← ${fmt(endMinutes)}';
  }

  DeviceSchedule copyWith({
    bool? enabled,
    int? startMinutes,
    int? endMinutes,
    List<int>? activeDays,
    bool? blockDuringWindow,
  }) =>
      DeviceSchedule(
        enabled: enabled ?? this.enabled,
        startMinutes: startMinutes ?? this.startMinutes,
        endMinutes: endMinutes ?? this.endMinutes,
        activeDays: activeDays ?? this.activeDays,
        blockDuringWindow: blockDuringWindow ?? this.blockDuringWindow,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'startMinutes': startMinutes,
        'endMinutes': endMinutes,
        'activeDays': activeDays,
        'blockDuringWindow': blockDuringWindow,
      };

  factory DeviceSchedule.fromJson(Map<String, dynamic> j) => DeviceSchedule(
        enabled: j['enabled'] as bool? ?? false,
        startMinutes: j['startMinutes'] as int? ?? 0,
        endMinutes: j['endMinutes'] as int? ?? 420,
        activeDays: (j['activeDays'] as List<dynamic>?)
                ?.map((e) => e as int)
                .toList() ??
            const [1, 2, 3, 4, 5, 6, 7],
        blockDuringWindow: j['blockDuringWindow'] as bool? ?? true,
      );
}

class NetworkDevice {
  final String id;
  final String name;
  final String vendor;
  final String ip;
  final String mac;
  final DeviceCategory category;
  final bool isOnline;
  final bool isBlocked;
  final bool appliedOnRouter; // true only when confirmed enforced on router
  final bool isTrusted;
  final bool isImportant;
  final bool isIntruder;
  final bool blockedByLockdown;
  final bool blockedByQuota;
  final bool blockedBySchedule;
  final double downMbps;
  final double upMbps;
  final double todayUsedGb;
  final double monthUsedGb;
  final double? speedLimitMbps; // null = unlimited
  final double? dailyLimitGb; // null = unlimited
  final DeviceSchedule schedule;
  final DateTime lastSeen;
  final String source; // 'demo' | 'lan' | 'router'

  const NetworkDevice({
    required this.id,
    required this.name,
    required this.vendor,
    required this.ip,
    required this.mac,
    required this.category,
    this.isOnline = true,
    this.isBlocked = false,
    this.appliedOnRouter = false,
    this.isTrusted = true,
    this.isImportant = false,
    this.isIntruder = false,
    this.blockedByLockdown = false,
    this.blockedByQuota = false,
    this.blockedBySchedule = false,
    this.downMbps = 0,
    this.upMbps = 0,
    this.todayUsedGb = 0,
    this.monthUsedGb = 0,
    this.speedLimitMbps,
    this.dailyLimitGb,
    this.schedule = const DeviceSchedule(),
    required this.lastSeen,
    this.source = 'demo',
  });

  double get totalMbps => isBlocked || !isOnline ? 0 : (downMbps + upMbps);

  double get dailyQuotaProgress {
    if (dailyLimitGb == null || dailyLimitGb! <= 0) return 0;
    return (todayUsedGb / dailyLimitGb!).clamp(0.0, 1.0);
  }

  NetworkDevice copyWith({
    String? id,
    String? name,
    String? vendor,
    String? ip,
    String? mac,
    DeviceCategory? category,
    bool? isOnline,
    bool? isBlocked,
    bool? appliedOnRouter,
    bool? isTrusted,
    bool? isImportant,
    bool? isIntruder,
    bool? blockedByLockdown,
    bool? blockedByQuota,
    bool? blockedBySchedule,
    double? downMbps,
    double? upMbps,
    double? todayUsedGb,
    double? monthUsedGb,
    Object? speedLimitMbps = _sentinel,
    Object? dailyLimitGb = _sentinel,
    DeviceSchedule? schedule,
    DateTime? lastSeen,
    String? source,
  }) =>
      NetworkDevice(
        id: id ?? this.id,
        name: name ?? this.name,
        vendor: vendor ?? this.vendor,
        ip: ip ?? this.ip,
        mac: mac ?? this.mac,
        category: category ?? this.category,
        isOnline: isOnline ?? this.isOnline,
        isBlocked: isBlocked ?? this.isBlocked,
        appliedOnRouter: appliedOnRouter ?? this.appliedOnRouter,
        isTrusted: isTrusted ?? this.isTrusted,
        isImportant: isImportant ?? this.isImportant,
        isIntruder: isIntruder ?? this.isIntruder,
        blockedByLockdown: blockedByLockdown ?? this.blockedByLockdown,
        blockedByQuota: blockedByQuota ?? this.blockedByQuota,
        blockedBySchedule: blockedBySchedule ?? this.blockedBySchedule,
        downMbps: downMbps ?? this.downMbps,
        upMbps: upMbps ?? this.upMbps,
        todayUsedGb: todayUsedGb ?? this.todayUsedGb,
        monthUsedGb: monthUsedGb ?? this.monthUsedGb,
        speedLimitMbps: speedLimitMbps == _sentinel
            ? this.speedLimitMbps
            : speedLimitMbps as double?,
        dailyLimitGb: dailyLimitGb == _sentinel
            ? this.dailyLimitGb
            : dailyLimitGb as double?,
        schedule: schedule ?? this.schedule,
        lastSeen: lastSeen ?? this.lastSeen,
        source: source ?? this.source,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'vendor': vendor,
        'ip': ip,
        'mac': mac,
        'category': category.name,
        'isOnline': isOnline,
        'isBlocked': isBlocked,
        'appliedOnRouter': appliedOnRouter,
        'isTrusted': isTrusted,
        'isImportant': isImportant,
        'isIntruder': isIntruder,
        'blockedByLockdown': blockedByLockdown,
        'blockedByQuota': blockedByQuota,
        'blockedBySchedule': blockedBySchedule,
        'downMbps': downMbps,
        'upMbps': upMbps,
        'todayUsedGb': todayUsedGb,
        'monthUsedGb': monthUsedGb,
        'speedLimitMbps': speedLimitMbps,
        'dailyLimitGb': dailyLimitGb,
        'schedule': schedule.toJson(),
        'lastSeen': lastSeen.toIso8601String(),
        'source': source,
      };

  factory NetworkDevice.fromJson(Map<String, dynamic> j) => NetworkDevice(
        id: j['id'] as String,
        name: j['name'] as String,
        vendor: j['vendor'] as String? ?? 'غير معروف',
        ip: j['ip'] as String,
        mac: j['mac'] as String,
        category: DeviceCategory.values.firstWhere(
          (c) => c.name == j['category'],
          orElse: () => DeviceCategory.unknown,
        ),
        isOnline: j['isOnline'] as bool? ?? true,
        isBlocked: j['isBlocked'] as bool? ?? false,
        appliedOnRouter: j['appliedOnRouter'] as bool? ?? false,
        isTrusted: j['isTrusted'] as bool? ?? true,
        isImportant: j['isImportant'] as bool? ?? false,
        isIntruder: j['isIntruder'] as bool? ?? false,
        blockedByLockdown: j['blockedByLockdown'] as bool? ?? false,
        blockedByQuota: j['blockedByQuota'] as bool? ?? false,
        blockedBySchedule: j['blockedBySchedule'] as bool? ?? false,
        downMbps: (j['downMbps'] as num?)?.toDouble() ?? 0,
        upMbps: (j['upMbps'] as num?)?.toDouble() ?? 0,
        todayUsedGb: (j['todayUsedGb'] as num?)?.toDouble() ?? 0,
        monthUsedGb: (j['monthUsedGb'] as num?)?.toDouble() ?? 0,
        speedLimitMbps: (j['speedLimitMbps'] as num?)?.toDouble(),
        dailyLimitGb: (j['dailyLimitGb'] as num?)?.toDouble(),
        schedule: j['schedule'] is Map<String, dynamic>
            ? DeviceSchedule.fromJson(j['schedule'] as Map<String, dynamic>)
            : const DeviceSchedule(),
        lastSeen: DateTime.tryParse(j['lastSeen'] as String? ?? '') ??
            DateTime.now(),
        source: j['source'] as String? ?? 'demo',
      );
}

const Object _sentinel = Object();

class QuotaPlan {
  final double totalGb;
  final double usedGb;
  final int renewalDay; // 1..28
  final String planName;
  final bool alerted80;
  final bool alerted95;

  const QuotaPlan({
    this.totalGb = 250,
    this.usedGb = 112.4,
    this.renewalDay = 15,
    this.planName = 'WE Space 250 GB',
    this.alerted80 = false,
    this.alerted95 = false,
  });

  double get remainingGb => (totalGb - usedGb).clamp(0.0, totalGb);
  double get usedRatio => totalGb <= 0 ? 0 : (usedGb / totalGb).clamp(0.0, 1.0);

  int get daysUntilRenewal {
    final now = DateTime.now();
    final clampedDay = renewalDay.clamp(1, 28);
    var next = DateTime(now.year, now.month, clampedDay);
    if (!next.isAfter(now)) {
      next = DateTime(now.year, now.month + 1, clampedDay);
    }
    return next.difference(now).inDays.clamp(1, 31);
  }

  double get dailyAllowanceGb => remainingGb / daysUntilRenewal;

  QuotaPlan copyWith({
    double? totalGb,
    double? usedGb,
    int? renewalDay,
    String? planName,
    bool? alerted80,
    bool? alerted95,
  }) =>
      QuotaPlan(
        totalGb: totalGb ?? this.totalGb,
        usedGb: usedGb ?? this.usedGb,
        renewalDay: renewalDay ?? this.renewalDay,
        planName: planName ?? this.planName,
        alerted80: alerted80 ?? this.alerted80,
        alerted95: alerted95 ?? this.alerted95,
      );

  Map<String, dynamic> toJson() => {
        'totalGb': totalGb,
        'usedGb': usedGb,
        'renewalDay': renewalDay,
        'planName': planName,
        'alerted80': alerted80,
        'alerted95': alerted95,
      };

  factory QuotaPlan.fromJson(Map<String, dynamic> j) => QuotaPlan(
        totalGb: (j['totalGb'] as num?)?.toDouble() ?? 250,
        usedGb: (j['usedGb'] as num?)?.toDouble() ?? 112.4,
        renewalDay: j['renewalDay'] as int? ?? 15,
        planName: j['planName'] as String? ?? 'WE Space 250 GB',
        alerted80: j['alerted80'] as bool? ?? false,
        alerted95: j['alerted95'] as bool? ?? false,
      );
}

class BandwidthSample {
  final DateTime time;
  final double downMbps;
  final double upMbps;

  const BandwidthSample({
    required this.time,
    required this.downMbps,
    required this.upMbps,
  });
}

class LineStats {
  final String modulation; // e.g. VDSL2 / ADSL2+
  final double snrDownDb;
  final double snrUpDb;
  final double attenuationDownDb;
  final double attenuationUpDb;
  final double syncDownMbps;
  final double syncUpMbps;
  final double maxDownMbps;
  final double maxUpMbps;
  final int crcErrors;
  final bool isSample;
  final DateTime updatedAt;

  const LineStats({
    this.modulation = 'VDSL2 (17a)',
    this.snrDownDb = 11.4,
    this.snrUpDb = 13.8,
    this.attenuationDownDb = 16.2,
    this.attenuationUpDb = 9.5,
    this.syncDownMbps = 32.4,
    this.syncUpMbps = 4.2,
    this.maxDownMbps = 48.5,
    this.maxUpMbps = 11.2,
    this.crcErrors = 14,
    this.isSample = true,
    required this.updatedAt,
  });

  String get snrRatingAr {
    if (snrDownDb >= 14) return 'ممتاز جداً';
    if (snrDownDb >= 10) return 'جيد ومستقر';
    if (snrDownDb >= 6) return 'ضعيف (ممكن يقطع)';
    return 'سيئ جداً (تقطيع متكرر)';
  }

  int get snrScore {
    if (snrDownDb >= 14) return 3;
    if (snrDownDb >= 10) return 2;
    if (snrDownDb >= 6) return 1;
    return 0;
  }

  String get attenuationRatingAr {
    if (attenuationDownDb <= 15) return 'ممتاز (قريب من السنترال)';
    if (attenuationDownDb <= 30) return 'جيد جداً';
    if (attenuationDownDb <= 45) return 'متوسط إلى بعيد';
    return 'ضعيف (مسافة كبيرة أو سلك تالف)';
  }

  int get attenuationScore {
    if (attenuationDownDb <= 15) return 3;
    if (attenuationDownDb <= 30) return 2;
    if (attenuationDownDb <= 45) return 1;
    return 0;
  }

  String get overallDiagnosisAr {
    if (snrDownDb >= 10 && attenuationDownDb <= 30 && crcErrors < 50) {
      return 'حالة خط التليفون ممتازة ومستقرة. مناسب تماماً للستريمنج والألعاب والأونلاين.';
    }
    if (snrDownDb >= 6 && attenuationDownDb <= 45) {
      return 'الخط متوسط ويشتغل لكن قد يظهر تقطيع بسيط وقت الذروة. جرّب مراجعة السبلتر والسلك الأرضي.';
    }
    return 'هناك ضعف واضح في الخط أو تشويش مرتفع! يُنصح بتجربة الراوتر على السلك الرئيسي مباشرة وتقديم شكوى للدعم الفني.';
  }

  Map<String, dynamic> toJson() => {
        'modulation': modulation,
        'snrDownDb': snrDownDb,
        'snrUpDb': snrUpDb,
        'attenuationDownDb': attenuationDownDb,
        'attenuationUpDb': attenuationUpDb,
        'syncDownMbps': syncDownMbps,
        'syncUpMbps': syncUpMbps,
        'maxDownMbps': maxDownMbps,
        'maxUpMbps': maxUpMbps,
        'crcErrors': crcErrors,
        'isSample': isSample,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory LineStats.fromJson(Map<String, dynamic> j) => LineStats(
        modulation: j['modulation'] as String? ?? 'VDSL2 (17a)',
        snrDownDb: (j['snrDownDb'] as num?)?.toDouble() ?? 11.4,
        snrUpDb: (j['snrUpDb'] as num?)?.toDouble() ?? 13.8,
        attenuationDownDb: (j['attenuationDownDb'] as num?)?.toDouble() ?? 16.2,
        attenuationUpDb: (j['attenuationUpDb'] as num?)?.toDouble() ?? 9.5,
        syncDownMbps: (j['syncDownMbps'] as num?)?.toDouble() ?? 32.4,
        syncUpMbps: (j['syncUpMbps'] as num?)?.toDouble() ?? 4.2,
        maxDownMbps: (j['maxDownMbps'] as num?)?.toDouble() ?? 48.5,
        maxUpMbps: (j['maxUpMbps'] as num?)?.toDouble() ?? 11.2,
        crcErrors: j['crcErrors'] as int? ?? 14,
        isSample: j['isSample'] as bool? ?? true,
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? '') ??
            DateTime.now(),
      );
}

class SpeedTestResult {
  final String id;
  final DateTime timestamp;
  final double downloadMbps;
  final double uploadMbps;
  final int pingMs;
  final int jitterMs;
  final String serverName;
  final bool isDemo;

  const SpeedTestResult({
    required this.id,
    required this.timestamp,
    required this.downloadMbps,
    required this.uploadMbps,
    required this.pingMs,
    this.jitterMs = 0,
    this.serverName = 'Cloudflare Edge',
    this.isDemo = false,
  });

  String get qualityAr {
    if (downloadMbps >= 25 && pingMs < 40) return 'ممتاز';
    if (downloadMbps >= 10 && pingMs < 75) return 'جيد';
    return 'ضعيف';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'downloadMbps': downloadMbps,
        'uploadMbps': uploadMbps,
        'pingMs': pingMs,
        'jitterMs': jitterMs,
        'serverName': serverName,
        'isDemo': isDemo,
      };

  factory SpeedTestResult.fromJson(Map<String, dynamic> j) => SpeedTestResult(
        id: j['id'] as String,
        timestamp: DateTime.tryParse(j['timestamp'] as String? ?? '') ??
            DateTime.now(),
        downloadMbps: (j['downloadMbps'] as num?)?.toDouble() ?? 0,
        uploadMbps: (j['uploadMbps'] as num?)?.toDouble() ?? 0,
        pingMs: j['pingMs'] as int? ?? 0,
        jitterMs: j['jitterMs'] as int? ?? 0,
        serverName: j['serverName'] as String? ?? 'Cloudflare Edge',
        isDemo: j['isDemo'] as bool? ?? false,
      );
}

class GuestWifiConfig {
  final bool enabled;
  final String ssid;
  final String password;
  final int durationMinutes;
  final DateTime? expiresAt;
  final double speedLimitMbps;

  const GuestWifiConfig({
    this.enabled = false,
    this.ssid = 'Abdo-Studio-Guest',
    this.password = 'Guest@2026',
    this.durationMinutes = 60,
    this.expiresAt,
    this.speedLimitMbps = 5,
  });

  String get qrPayload =>
      'WIFI:T:WPA;S:${_escape(ssid)};P:${_escape(password)};;';

  String _escape(String s) =>
      s.replaceAll('\\', '\\\\').replaceAll(';', '\\;').replaceAll(',', '\\,');

  Duration? get remaining {
    if (!enabled || expiresAt == null) return null;
    final diff = expiresAt!.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  GuestWifiConfig copyWith({
    bool? enabled,
    String? ssid,
    String? password,
    int? durationMinutes,
    Object? expiresAt = _sentinel,
    double? speedLimitMbps,
  }) =>
      GuestWifiConfig(
        enabled: enabled ?? this.enabled,
        ssid: ssid ?? this.ssid,
        password: password ?? this.password,
        durationMinutes: durationMinutes ?? this.durationMinutes,
        expiresAt:
            expiresAt == _sentinel ? this.expiresAt : expiresAt as DateTime?,
        speedLimitMbps: speedLimitMbps ?? this.speedLimitMbps,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'ssid': ssid,
        'password': password,
        'durationMinutes': durationMinutes,
        'expiresAt': expiresAt?.toIso8601String(),
        'speedLimitMbps': speedLimitMbps,
      };

  factory GuestWifiConfig.fromJson(Map<String, dynamic> j) => GuestWifiConfig(
        enabled: j['enabled'] as bool? ?? false,
        ssid: j['ssid'] as String? ?? 'Abdo-Studio-Guest',
        password: j['password'] as String? ?? 'Guest@2026',
        durationMinutes: j['durationMinutes'] as int? ?? 60,
        expiresAt: DateTime.tryParse(j['expiresAt'] as String? ?? ''),
        speedLimitMbps: (j['speedLimitMbps'] as num?)?.toDouble() ?? 5,
      );
}

enum LogCategory {
  security,
  device,
  quota,
  schedule,
  guest,
  speed,
  router;

  String get labelAr {
    switch (this) {
      case LogCategory.security:
        return 'أمان';
      case LogCategory.device:
        return 'أجهزة';
      case LogCategory.quota:
        return 'الباقة';
      case LogCategory.schedule:
        return 'الجدولة';
      case LogCategory.guest:
        return 'ضيوف';
      case LogCategory.speed:
        return 'سرعة';
      case LogCategory.router:
        return 'راوتر';
    }
  }
}

class AppLogEntry {
  final String id;
  final DateTime timestamp;
  final LogCategory category;
  final String title;
  final String details;

  const AppLogEntry({
    required this.id,
    required this.timestamp,
    required this.category,
    required this.title,
    required this.details,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'category': category.name,
        'title': title,
        'details': details,
      };

  factory AppLogEntry.fromJson(Map<String, dynamic> j) => AppLogEntry(
        id: j['id'] as String,
        timestamp: DateTime.tryParse(j['timestamp'] as String? ?? '') ??
            DateTime.now(),
        category: LogCategory.values.firstWhere(
          (c) => c.name == j['category'],
          orElse: () => LogCategory.device,
        ),
        title: j['title'] as String,
        details: j['details'] as String? ?? '',
      );
}

enum RouterBrand {
  huawei,
  zte,
  tplink,
  openwrt,
  mikrotik,
  generic;

  String get labelAr {
    switch (this) {
      case RouterBrand.huawei:
        return 'Huawei (DG8045 / HG630 / HG633)';
      case RouterBrand.zte:
        return 'ZTE (H188A / H168N / F670L)';
      case RouterBrand.tplink:
        return 'TP-Link (Archer / TD-W)';
      case RouterBrand.openwrt:
        return 'OpenWrt (ubus / LuCI — تحكم مباشر)';
      case RouterBrand.mikrotik:
        return 'MikroTik (RouterOS REST — تحكم مباشر)';
      case RouterBrand.generic:
        return 'عام / موديل آخر';
    }
  }

  String get shortLabel {
    switch (this) {
      case RouterBrand.huawei:
        return 'Huawei';
      case RouterBrand.zte:
        return 'ZTE';
      case RouterBrand.tplink:
        return 'TP-Link';
      case RouterBrand.openwrt:
        return 'OpenWrt';
      case RouterBrand.mikrotik:
        return 'MikroTik';
      case RouterBrand.generic:
        return 'عام';
    }
  }

  String get macFilterPathAr {
    switch (this) {
      case RouterBrand.huawei:
        return 'Internet / Home Network → WLAN Access → WLAN Filtering (Blacklist) → أضف الـ MAC';
      case RouterBrand.zte:
        return 'Local Network → WLAN → WLAN Advanced / Access Control → Blocklist → أضف الـ MAC';
      case RouterBrand.tplink:
        return 'Security / Wireless → Access Control / MAC Filtering → Deny / Block → أضف الـ MAC';
      case RouterBrand.openwrt:
        return 'تحكم مباشر عبر ubus JSON-RPC (أو LuCI → Network → Wireless → MAC-Filter)';
      case RouterBrand.mikrotik:
        return 'تحكم مباشر عبر RouterOS REST API (IP → Firewall / DHCP Leases)';
      case RouterBrand.generic:
        return 'افتح Wireless / Security → MAC Filter / Access Control → Blocklist وأضف الـ MAC';
    }
  }

  bool get supportsDirectApi =>
      this == RouterBrand.openwrt || this == RouterBrand.mikrotik;
}

enum NetworkProfile {
  normal,
  work,
  guest;

  String get labelAr {
    switch (this) {
      case NetworkProfile.normal:
        return 'الوضع العادي';
      case NetworkProfile.work:
        return 'وضع الشغل والاستوديو';
      case NetworkProfile.guest:
        return 'وضع الضيوف';
    }
  }
}

class RouterConnectionConfig {
  final bool liveMode; // false = demo mode, true = real router + LAN scan
  final String gatewayIp;
  final String username;
  final String password;
  final RouterBrand brand;
  final bool useHttps;

  const RouterConnectionConfig({
    this.liveMode = false,
    this.gatewayIp = '192.168.1.1',
    this.username = 'admin',
    this.password = '',
    this.brand = RouterBrand.zte,
    this.useHttps = false,
  });

  String get baseUrl => '${useHttps ? 'https' : 'http'}://$gatewayIp';

  RouterConnectionConfig copyWith({
    bool? liveMode,
    String? gatewayIp,
    String? username,
    String? password,
    RouterBrand? brand,
    bool? useHttps,
  }) =>
      RouterConnectionConfig(
        liveMode: liveMode ?? this.liveMode,
        gatewayIp: gatewayIp ?? this.gatewayIp,
        username: username ?? this.username,
        password: password ?? this.password,
        brand: brand ?? this.brand,
        useHttps: useHttps ?? this.useHttps,
      );

  Map<String, dynamic> toJson() => {
        'liveMode': liveMode,
        'gatewayIp': gatewayIp,
        'username': username,
        'password': password,
        'brand': brand.name,
        'useHttps': useHttps,
      };

  factory RouterConnectionConfig.fromJson(Map<String, dynamic> j) =>
      RouterConnectionConfig(
        liveMode: j['liveMode'] as bool? ?? false,
        gatewayIp: j['gatewayIp'] as String? ?? '192.168.1.1',
        username: j['username'] as String? ?? 'admin',
        password: j['password'] as String? ?? '',
        brand: RouterBrand.values.firstWhere(
          (b) => b.name == j['brand'],
          orElse: () => RouterBrand.zte,
        ),
        useHttps: j['useHttps'] as bool? ?? false,
      );
}
