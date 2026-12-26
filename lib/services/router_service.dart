import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/models.dart';

class RouterProbeResult {
  final bool reachable;
  final int? statusCode;
  final String? detectedBrand;
  final String? serverHeader;
  final String? title;
  final String messageAr;
  final bool supportsDirectApi;

  const RouterProbeResult({
    required this.reachable,
    this.statusCode,
    this.detectedBrand,
    this.serverHeader,
    this.title,
    required this.messageAr,
    this.supportsDirectApi = false,
  });
}

class RouterActionResult {
  final bool ok;
  final bool appliedOnRouter;
  final String messageAr;

  const RouterActionResult({
    required this.ok,
    required this.appliedOnRouter,
    required this.messageAr,
  });
}

abstract class RouterAdapter {
  Future<RouterProbeResult> probe(RouterConnectionConfig config);
  Future<RouterActionResult> setDeviceBlocked(
    RouterConnectionConfig config,
    NetworkDevice device,
    bool blocked,
  );
  Future<RouterActionResult> setBandwidthLimit(
    RouterConnectionConfig config,
    NetworkDevice device,
    double? limitMbps,
  );
}

class RouterService {
  static RouterAdapter adapterFor(RouterBrand brand) {
    switch (brand) {
      case RouterBrand.huawei:
        return _HuaweiAdapter();
      case RouterBrand.zte:
        return _ZteAdapter();
      case RouterBrand.tplink:
        return _TpLinkAdapter();
      case RouterBrand.generic:
        return _GenericAdapter();
    }
  }

  static Future<RouterProbeResult> testConnection(
    RouterConnectionConfig config,
  ) async {
    return adapterFor(config.brand).probe(config);
  }

  static Future<RouterProbeResult> _httpProbe(
    RouterConnectionConfig config,
    String expectedBrand,
  ) async {
    final uri = Uri.tryParse(config.baseUrl);
    if (uri == null) {
      return const RouterProbeResult(
        reachable: false,
        messageAr: 'عنوان IP للراوتر غير صحيح (مثال: 192.168.1.1).',
      );
    }

    final client = http.Client();
    try {
      final res = await client
          .get(uri, headers: {'User-Agent': 'RouterGuardPro/1.0'})
          .timeout(const Duration(seconds: 4));

      final body = res.body.toLowerCase();
      final server = res.headers['server'] ?? '';
      final titleMatch = RegExp(r'<title[^>]*>(.*?)</title>', caseSensitive: false, dotAll: true)
          .firstMatch(res.body);
      final title = titleMatch?.group(1)?.trim();

      String detected = expectedBrand;
      if (body.contains('huawei') || body.contains('hg630') || body.contains('dg8045') || body.contains('echolife')) {
        detected = 'Huawei';
      } else if (body.contains('zte') || body.contains('h188a') || body.contains('h168n') || body.contains('zxhn') || body.contains('f670')) {
        detected = 'ZTE';
      } else if (body.contains('tp-link') || body.contains('archer') || server.toLowerCase().contains('tp-link')) {
        detected = 'TP-Link';
      } else if (body.contains('openwrt') || body.contains('luci')) {
        detected = 'OpenWrt';
      }

      return RouterProbeResult(
        reachable: true,
        statusCode: res.statusCode,
        detectedBrand: detected,
        serverHeader: server.isEmpty ? null : server,
        title: title,
        supportsDirectApi: detected == 'OpenWrt',
        messageAr:
            'تم الوصول لصفحة الراوتر بنجاح ($detected — HTTP ${res.statusCode}).\n'
            'ملاحظة: بعض إصدارات سوفتوير شركات الاتصالات (WE/Vodafone/Orange) تستخدم حماية متغيرة على الـ API؛ يمكنك دائماً فتح لوحة التحكم المدمجة لتطبيق الحظر أو تحديد السرعة فوراً.',
      );
    } on TimeoutException {
      return RouterProbeResult(
        reachable: false,
        messageAr:
            'انتهت مهلة الاتصال بالراوتر (${config.gatewayIp}). تأكد أنك متصل بنفس شبكة الواي فاي وأن عنوان الـ IP صحيح.',
      );
    } on SocketException {
      return RouterProbeResult(
        reachable: false,
        messageAr:
            'تعذّر الاتصال بالعنوان ${config.gatewayIp}. تحقق من اتصال الواي فاي أو فعّل الوضع التجريبي لاستعراض المزايا.',
      );
    } catch (e) {
      return RouterProbeResult(
        reachable: false,
        messageAr: 'تعذّر قراءة رد الراوتر: $e',
      );
    } finally {
      client.close();
    }
  }
}

class _HuaweiAdapter implements RouterAdapter {
  @override
  Future<RouterProbeResult> probe(RouterConnectionConfig config) =>
      RouterService._httpProbe(config, 'Huawei');

  @override
  Future<RouterActionResult> setDeviceBlocked(
    RouterConnectionConfig config,
    NetworkDevice device,
    bool blocked,
  ) async {
    return RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      messageAr: blocked
          ? 'تم تسجيل حظر "${device.name}" محلياً. لتثبيت الحظر داخل سوفتوير Huawei، افتح تبويب الراوتر → MAC Filter.'
          : 'تم رفع الحظر عن "${device.name}" محلياً.',
    );
  }

  @override
  Future<RouterActionResult> setBandwidthLimit(
    RouterConnectionConfig config,
    NetworkDevice device,
    double? limitMbps,
  ) async {
    return RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      messageAr: limitMbps == null
          ? 'تم إلغاء تحديد السرعة لـ "${device.name}" في ملف القواعد.'
          : 'تم حفظ حد سرعة ${limitMbps.toStringAsFixed(1)} Mbps لـ "${device.name}". افتح لوحة الراوتر لتفعيله في إعدادات QoS إذا كان موديلك يدعم ذلك.',
    );
  }
}

class _ZteAdapter implements RouterAdapter {
  @override
  Future<RouterProbeResult> probe(RouterConnectionConfig config) =>
      RouterService._httpProbe(config, 'ZTE');

  @override
  Future<RouterActionResult> setDeviceBlocked(
    RouterConnectionConfig config,
    NetworkDevice device,
    bool blocked,
  ) async {
    return RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      messageAr: blocked
          ? 'تم تسجيل حظر "${device.name}". في راوترات ZTE (WE) افتح لوحة الراوتر المدمجة → Local Network → WLAN → Access Control لإضافته لقائمة الحظر.'
          : 'تم السماح لـ "${device.name}" في قائمة القواعد.',
    );
  }

  @override
  Future<RouterActionResult> setBandwidthLimit(
    RouterConnectionConfig config,
    NetworkDevice device,
    double? limitMbps,
  ) async {
    return RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      messageAr: limitMbps == null
          ? 'تم إلغاء حد السرعة لـ "${device.name}".'
          : 'تم ضبط قاعدة سرعة ${limitMbps.toStringAsFixed(1)} Mbps لـ "${device.name}". (بعض إصدارات H188A/H168N تتطلب تفعيل Bandwidth Control من اللوحة).',
    );
  }
}

class _TpLinkAdapter implements RouterAdapter {
  @override
  Future<RouterProbeResult> probe(RouterConnectionConfig config) =>
      RouterService._httpProbe(config, 'TP-Link');

  @override
  Future<RouterActionResult> setDeviceBlocked(
    RouterConnectionConfig config,
    NetworkDevice device,
    bool blocked,
  ) async {
    return RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      messageAr: blocked
          ? 'تم تسجيل حظر "${device.name}". طبّقه من لوحة TP-Link → Wireless → MAC Filtering.'
          : 'تم السماح لـ "${device.name}".',
    );
  }

  @override
  Future<RouterActionResult> setBandwidthLimit(
    RouterConnectionConfig config,
    NetworkDevice device,
    double? limitMbps,
  ) async {
    return RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      messageAr: limitMbps == null
          ? 'تم إلغاء حد السرعة لـ "${device.name}".'
          : 'تم حفظ حد سرعة ${limitMbps.toStringAsFixed(1)} Mbps لـ "${device.name}" (QoS).',
    );
  }
}

class _GenericAdapter implements RouterAdapter {
  @override
  Future<RouterProbeResult> probe(RouterConnectionConfig config) =>
      RouterService._httpProbe(config, 'Generic');

  @override
  Future<RouterActionResult> setDeviceBlocked(
    RouterConnectionConfig config,
    NetworkDevice device,
    bool blocked,
  ) async {
    return RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      messageAr: blocked
          ? 'تم تسجيل حظر "${device.name}" محلياً — يمكنك فتح لوحة الراوتر لإضافته يدوياً.'
          : 'تم رفع الحظر عن "${device.name}" محلياً.',
    );
  }

  @override
  Future<RouterActionResult> setBandwidthLimit(
    RouterConnectionConfig config,
    NetworkDevice device,
    double? limitMbps,
  ) async {
    return RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      messageAr: limitMbps == null
          ? 'تم إلغاء تحديد السرعة لـ "${device.name}".'
          : 'تم حفظ حد سرعة ${limitMbps.toStringAsFixed(1)} Mbps لـ "${device.name}".',
    );
  }
}
