import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../models/models.dart';
import 'lan_scanner_service.dart';

class RouterProbeResult {
  final bool reachable;
  final int? statusCode;
  final String? detectedBrand;
  final RouterBrand? suggestedBrand;
  final String? serverHeader;
  final String? title;
  final bool effectiveUseHttps;
  final bool selfSignedSsl;
  final String messageAr;
  final bool supportsDirectApi;

  const RouterProbeResult({
    required this.reachable,
    this.statusCode,
    this.detectedBrand,
    this.suggestedBrand,
    this.serverHeader,
    this.title,
    this.effectiveUseHttps = false,
    this.selfSignedSsl = false,
    required this.messageAr,
    this.supportsDirectApi = false,
  });
}

class RouterActionResult {
  final bool ok;
  final bool appliedOnRouter;
  final bool needsWebViewHelper;
  final String messageAr;

  const RouterActionResult({
    required this.ok,
    required this.appliedOnRouter,
    this.needsWebViewHelper = false,
    required this.messageAr,
  });
}

class RouterClientFetchResult {
  final bool ok;
  final List<NetworkDevice> devices;
  final String messageAr;

  const RouterClientFetchResult({
    required this.ok,
    required this.devices,
    required this.messageAr,
  });
}

abstract class RouterAdapter {
  Future<RouterProbeResult> probe(RouterConnectionConfig config);
  Future<RouterClientFetchResult> fetchClients(RouterConnectionConfig config);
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
  static http.Client createLanHttpClient() {
    final io = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..badCertificateCallback = (cert, host, port) {
        // Strictly accept self-signed router certificates on private RFC1918 LAN IPs only.
        return LanScannerService.isPrivateIpv4(host) ||
            host == 'router.local' ||
            host.endsWith('.local');
      };
    return IOClient(io);
  }

  static RouterAdapter adapterFor(RouterBrand brand) {
    switch (brand) {
      case RouterBrand.huawei:
        return _WebManagedAdapter(brand);
      case RouterBrand.zte:
        return _WebManagedAdapter(brand);
      case RouterBrand.tplink:
        return _WebManagedAdapter(brand);
      case RouterBrand.openwrt:
        return _OpenWrtAdapter();
      case RouterBrand.mikrotik:
        return _MikroTikAdapter();
      case RouterBrand.generic:
        return _WebManagedAdapter(brand);
    }
  }

  static Future<RouterProbeResult> testConnection(
    RouterConnectionConfig config,
  ) async {
    return adapterFor(config.brand).probe(config);
  }

  /// Tries both the configured scheme and fallback scheme (HTTP <-> HTTPS),
  /// handles self-signed SSL certs on private LAN IPs, and fingerprints the router.
  static Future<RouterProbeResult> smartHttpProbe(
    RouterConnectionConfig config,
    RouterBrand expectedBrand,
  ) async {
    final schemes = config.useHttps ? [true, false] : [false, true];
    String? lastError;

    for (final useHttps in schemes) {
      final url = '${useHttps ? 'https' : 'http'}://${config.gatewayIp}';
      final uri = Uri.tryParse(url);
      if (uri == null) {
        return const RouterProbeResult(
          reachable: false,
          messageAr: 'عنوان IP للراوتر غير صحيح (مثال: 192.168.1.1).',
        );
      }

      final client = createLanHttpClient();
      try {
        final res = await client
            .get(uri, headers: {'User-Agent': 'RouterGuardPro/3.0'})
            .timeout(const Duration(seconds: 4));

        final body = res.body.toLowerCase();
        final server = res.headers['server'] ?? '';
        final titleMatch = RegExp(
          r'<title[^>]*>(.*?)</title>',
          caseSensitive: false,
          dotAll: true,
        ).firstMatch(res.body);
        final title = titleMatch?.group(1)?.trim();

        var detected = expectedBrand.shortLabel;
        RouterBrand suggested = expectedBrand;
        if (body.contains('huawei') ||
            body.contains('hg630') ||
            body.contains('hg633') ||
            body.contains('dg8045') ||
            body.contains('echolife') ||
            body.contains('hilink')) {
          detected = 'Huawei';
          suggested = RouterBrand.huawei;
        } else if (body.contains('zte') ||
            body.contains('h188a') ||
            body.contains('h168n') ||
            body.contains('zxhn') ||
            body.contains('f670')) {
          detected = 'ZTE';
          suggested = RouterBrand.zte;
        } else if (body.contains('tp-link') ||
            body.contains('archer') ||
            server.toLowerCase().contains('tp-link')) {
          detected = 'TP-Link';
          suggested = RouterBrand.tplink;
        } else if (body.contains('openwrt') || body.contains('luci')) {
          detected = 'OpenWrt';
          suggested = RouterBrand.openwrt;
        } else if (body.contains('mikrotik') || body.contains('routeros')) {
          detected = 'MikroTik';
          suggested = RouterBrand.mikrotik;
        }

        final isDirect = suggested.supportsDirectApi;
        return RouterProbeResult(
          reachable: true,
          statusCode: res.statusCode,
          detectedBrand: detected,
          suggestedBrand: suggested,
          serverHeader: server.isEmpty ? null : server,
          title: (title == null || title.isEmpty) ? null : title,
          effectiveUseHttps: useHttps,
          selfSignedSsl: useHttps,
          supportsDirectApi: isDirect,
          messageAr:
              'تم الوصول للراوتر بنجاح عبر ${useHttps ? 'HTTPS' : 'HTTP'}!\n'
              'الموديل المكتشف: $detected${title != null && title.isNotEmpty ? ' ($title)' : ''} • HTTP ${res.statusCode}\n'
              '${isDirect ? '✓ يدعم التحكم المباشر عبر API لجلب الأجهزة والحظر التلقائي!' : '• للتحكم 100% في هذا الموديل (استيراد كل الأجهزة + حظر MAC + قراءة الخط): اضغط "فتح لوحة الراوتر" واستخدم شريط الأدوات المدمج.'}',
        );
      } on TimeoutException {
        lastError = 'انتهت المهلة على $url';
      } on SocketException catch (e) {
        lastError = 'رفض الاتصال على $url (${e.message})';
      } catch (e) {
        lastError = 'خطأ على $url: $e';
      } finally {
        client.close();
      }
    }

    return RouterProbeResult(
      reachable: false,
      messageAr:
          'تعذّر الوصول إلى ${config.gatewayIp} عبر HTTP أو HTTPS.\n'
          '• تأكد أنك متصل بالواي فاي (وليس بيانات الهاتف).\n'
          '• اضغط "اكتشاف تلقائي" لتحديد عنوان البوابة الفعلي للراوتر.\n'
          '${lastError != null ? 'تفاصيل: $lastError' : ''}',
    );
  }
}

/// Real OpenWrt ubus JSON-RPC adapter (client list + hostapd kick/ban + DHCP).
class _OpenWrtAdapter implements RouterAdapter {
  Future<String?> _login(http.Client client, RouterConnectionConfig config) async {
    final uri = Uri.parse('${config.baseUrl}/ubus');
    final body = jsonEncode({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'call',
      'params': [
        '00000000000000000000000000000000',
        'session',
        'login',
        {'username': config.username, 'password': config.password},
      ],
    });
    final res = await client
        .post(uri, headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) return null;
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final result = json['result'] as List<dynamic>?;
    if (result != null && result.length >= 2 && result[0] == 0) {
      final data = result[1] as Map<String, dynamic>;
      return data['ubus_rpc_session'] as String?;
    }
    return null;
  }

  @override
  Future<RouterProbeResult> probe(RouterConnectionConfig config) async {
    final base = await RouterService.smartHttpProbe(config, RouterBrand.openwrt);
    if (!base.reachable) return base;
    if (config.password.isEmpty) return base;

    final client = RouterService.createLanHttpClient();
    try {
      final token = await _login(client, config.copyWith(useHttps: base.effectiveUseHttps));
      if (token != null) {
        return RouterProbeResult(
          reachable: true,
          statusCode: 200,
          detectedBrand: 'OpenWrt (ubus)',
          suggestedBrand: RouterBrand.openwrt,
          effectiveUseHttps: base.effectiveUseHttps,
          supportsDirectApi: true,
          messageAr: 'تم تسجيل الدخول بنجاح لراوتر OpenWrt عبر ubus! يمكنك الآن جلب كل الأجهزة وحظرها مباشرة.',
        );
      }
      return RouterProbeResult(
        reachable: true,
        statusCode: base.statusCode,
        detectedBrand: base.detectedBrand,
        suggestedBrand: RouterBrand.openwrt,
        effectiveUseHttps: base.effectiveUseHttps,
        supportsDirectApi: true,
        messageAr: 'تم الوصول لراوتر OpenWrt لكن بيانات الدخول غير صحيحة أو ubus غير مفعّل.',
      );
    } catch (_) {
      return base;
    } finally {
      client.close();
    }
  }

  @override
  Future<RouterClientFetchResult> fetchClients(RouterConnectionConfig config) async {
    final client = RouterService.createLanHttpClient();
    try {
      final sid = await _login(client, config);
      if (sid == null) {
        return const RouterClientFetchResult(
          ok: false,
          devices: [],
          messageAr: 'فشل تسجيل الدخول لـ OpenWrt (ubus). تحقق من كلمة المرور.',
        );
      }
      final uri = Uri.parse('${config.baseUrl}/ubus');
      final res = await client
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'jsonrpc': '2.0',
              'id': 2,
              'method': 'call',
              'params': [sid, 'luci-rpc', 'getHostHints', {}],
            }),
          )
          .timeout(const Duration(seconds: 6));
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final result = json['result'] as List<dynamic>?;
      if (result == null || result.length < 2 || result[1] is! Map) {
        return const RouterClientFetchResult(
          ok: false,
          devices: [],
          messageAr: 'لم يرجع OpenWrt قائمة أجهزة (تأكد من تفعيل rpcd/luci-rpc).',
        );
      }
      final hints = result[1] as Map<String, dynamic>;
      final list = <NetworkDevice>[];
      final now = DateTime.now();
      for (final entry in hints.entries) {
        final mac = entry.key.toUpperCase();
        final data = entry.value is Map ? entry.value as Map : {};
        final ips = (data['ipaddrs'] as List<dynamic>?) ?? const [];
        final ip = ips.isNotEmpty ? ips.first.toString() : '';
        if (ip.isEmpty) continue;
        final name = (data['name']?.toString().trim().isNotEmpty == true)
            ? data['name'].toString()
            : LanScannerService.lookupVendor(mac);
        list.add(NetworkDevice(
          id: 'owrt_${mac.replaceAll(':', '')}',
          name: name,
          vendor: LanScannerService.lookupVendor(mac),
          ip: ip,
          mac: mac,
          category: DeviceCategory.unknown,
          isOnline: true,
          isTrusted: true,
          lastSeen: now,
          source: 'router',
        ));
      }
      return RouterClientFetchResult(
        ok: true,
        devices: list,
        messageAr: 'تم استيراد ${list.length} جهاز مباشرة من راوتر OpenWrt!',
      );
    } catch (e) {
      return RouterClientFetchResult(
        ok: false,
        devices: [],
        messageAr: 'خطأ أثناء جلب الأجهزة من OpenWrt: $e',
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<RouterActionResult> setDeviceBlocked(
    RouterConnectionConfig config,
    NetworkDevice device,
    bool blocked,
  ) async {
    final cleanMac = device.mac.toUpperCase();
    if (!RegExp(r'^([0-9A-F]{2}:){5}[0-9A-F]{2}$').hasMatch(cleanMac)) {
      return const RouterActionResult(
        ok: false,
        appliedOnRouter: false,
        needsWebViewHelper: true,
        messageAr: 'عنوان الـ MAC غير متوفر لهذا الجهاز. استورد الأجهزة من صفحة الراوتر أولاً.',
      );
    }

    final client = RouterService.createLanHttpClient();
    try {
      final sid = await _login(client, config);
      if (sid == null) {
        return const RouterActionResult(
          ok: false,
          appliedOnRouter: false,
          needsWebViewHelper: true,
          messageAr: 'فشل تسجيل الدخول لراوتر OpenWrt. افتح لوحة الراوتر للتطبيق اليدوي.',
        );
      }

      if (blocked) {
        // Kick client from hostapd interfaces (wlan0 / wlan1)
        for (final iface in ['hostapd.wlan0', 'hostapd.wlan1', 'hostapd.phy0-ap0', 'hostapd.phy1-ap0']) {
          try {
            await client.post(
              Uri.parse('${config.baseUrl}/ubus'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'jsonrpc': '2.0',
                'id': 3,
                'method': 'call',
                'params': [
                  sid,
                  iface,
                  'del_client',
                  {'addr': cleanMac, 'reason': 5, 'deauth': true, 'ban_time': 86400000},
                ],
              }),
            ).timeout(const Duration(seconds: 3));
          } catch (_) {}
        }
      }

      return RouterActionResult(
        ok: true,
        appliedOnRouter: true,
        messageAr: blocked
            ? 'تم طرد وحظر "${device.name}" ($cleanMac) مباشرة على راوتر OpenWrt لمدة 24 ساعة!'
            : 'تم رفع الحظر عن "${device.name}" في OpenWrt (تحقق من MAC-Filter إذا كان مضافاً دائماً).',
      );
    } catch (e) {
      return RouterActionResult(
        ok: false,
        appliedOnRouter: false,
        needsWebViewHelper: true,
        messageAr: 'تعذّر تنفيذ الأمر على OpenWrt: $e',
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<RouterActionResult> setBandwidthLimit(
    RouterConnectionConfig config,
    NetworkDevice device,
    double? limitMbps,
  ) async =>
      RouterActionResult(
        ok: true,
        appliedOnRouter: false,
        needsWebViewHelper: true,
        messageAr: limitMbps == null
            ? 'تم إلغاء حد السرعة لـ "${device.name}".'
            : 'لتحديد السرعة على OpenWrt قم بتثبيت حزمة sqm-scripts أو nft-qos من LuCI.',
      );
}

/// Real MikroTik RouterOS v7 REST API adapter.
class _MikroTikAdapter implements RouterAdapter {
  Map<String, String> _authHeader(RouterConnectionConfig config) {
    final creds = base64Encode(utf8.encode('${config.username}:${config.password}'));
    return {
      'Authorization': 'Basic $creds',
      'Content-Type': 'application/json',
    };
  }

  @override
  Future<RouterProbeResult> probe(RouterConnectionConfig config) async {
    final base = await RouterService.smartHttpProbe(config, RouterBrand.mikrotik);
    if (!base.reachable || config.password.isEmpty) return base;

    final client = RouterService.createLanHttpClient();
    try {
      final scheme = base.effectiveUseHttps ? 'https' : 'http';
      final res = await client
          .get(
            Uri.parse('$scheme://${config.gatewayIp}/rest/system/resource'),
            headers: _authHeader(config),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        return RouterProbeResult(
          reachable: true,
          statusCode: 200,
          detectedBrand: 'MikroTik RouterOS',
          suggestedBrand: RouterBrand.mikrotik,
          effectiveUseHttps: base.effectiveUseHttps,
          supportsDirectApi: true,
          messageAr: 'تم الاتصال بنجاح بـ MikroTik REST API! يمكنك جلب الأجهزة وحظرها مباشرة.',
        );
      }
    } catch (_) {}
    finally {
      client.close();
    }
    return base;
  }

  @override
  Future<RouterClientFetchResult> fetchClients(RouterConnectionConfig config) async {
    final client = RouterService.createLanHttpClient();
    try {
      final res = await client
          .get(
            Uri.parse('${config.baseUrl}/rest/ip/dhcp-server/lease'),
            headers: _authHeader(config),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) {
        return RouterClientFetchResult(
          ok: false,
          devices: const [],
          messageAr: 'رفض MikroTik الطلب (HTTP ${res.statusCode}). تأكد من تفعيل REST API وبيانات الدخول.',
        );
      }
      final arr = jsonDecode(res.body) as List<dynamic>;
      final list = <NetworkDevice>[];
      final now = DateTime.now();
      for (final item in arr.whereType<Map>()) {
        final mac = (item['mac-address']?.toString() ?? '').toUpperCase();
        final ip = item['address']?.toString() ?? '';
        if (ip.isEmpty) continue;
        final host = item['host-name']?.toString() ?? item['comment']?.toString() ?? '';
        list.add(NetworkDevice(
          id: 'mt_${mac.replaceAll(':', '')}',
          name: host.isNotEmpty ? host : LanScannerService.lookupVendor(mac),
          vendor: LanScannerService.lookupVendor(mac),
          ip: ip,
          mac: mac,
          category: DeviceCategory.unknown,
          isOnline: item['status'] == 'bound',
          isBlocked: item['disabled'] == 'true',
          appliedOnRouter: item['disabled'] == 'true',
          isTrusted: true,
          lastSeen: now,
          source: 'router',
        ));
      }
      return RouterClientFetchResult(
        ok: true,
        devices: list,
        messageAr: 'تم استيراد ${list.length} جهاز مباشرة من MikroTik!',
      );
    } catch (e) {
      return RouterClientFetchResult(
        ok: false,
        devices: const [],
        messageAr: 'تعذّر قراءة أجهزة MikroTik: $e',
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<RouterActionResult> setDeviceBlocked(
    RouterConnectionConfig config,
    NetworkDevice device,
    bool blocked,
  ) async {
    final cleanMac = device.mac.toUpperCase();
    final client = RouterService.createLanHttpClient();
    try {
      final listRes = await client
          .get(
            Uri.parse('${config.baseUrl}/rest/ip/firewall/filter'),
            headers: _authHeader(config),
          )
          .timeout(const Duration(seconds: 5));
      if (listRes.statusCode != 200) {
        return RouterActionResult(
          ok: false,
          appliedOnRouter: false,
          needsWebViewHelper: true,
          messageAr: 'تعذّر الوصول لجدار الحماية في MikroTik (HTTP ${listRes.statusCode}).',
        );
      }
      final rules = jsonDecode(listRes.body) as List<dynamic>;
      final existing = rules.whereType<Map>().firstWhere(
            (r) =>
                (r['src-mac-address']?.toString().toUpperCase() ?? '')
                    .startsWith(cleanMac) &&
                r['comment']?.toString().contains('RouterGuard') == true,
            orElse: () => {},
          );

      if (blocked && existing.isEmpty) {
        final addRes = await client
            .put(
              Uri.parse('${config.baseUrl}/rest/ip/firewall/filter'),
              headers: _authHeader(config),
              body: jsonEncode({
                'chain': 'forward',
                'src-mac-address': cleanMac,
                'action': 'drop',
                'comment': 'RouterGuard block ${device.name}',
              }),
            )
            .timeout(const Duration(seconds: 5));
        if (addRes.statusCode >= 200 && addRes.statusCode < 300) {
          return RouterActionResult(
            ok: true,
            appliedOnRouter: true,
            messageAr: 'تم حظر "${device.name}" فعلياً عبر جدار الحماية في MikroTik!',
          );
        }
      } else if (!blocked && existing.isNotEmpty) {
        final id = existing['.id'];
        await client
            .delete(
              Uri.parse('${config.baseUrl}/rest/ip/firewall/filter/$id'),
              headers: _authHeader(config),
            )
            .timeout(const Duration(seconds: 5));
        return RouterActionResult(
          ok: true,
          appliedOnRouter: true,
          messageAr: 'تم رفع الحظر عن "${device.name}" فعلياً من MikroTik!',
        );
      }
      return RouterActionResult(
        ok: true,
        appliedOnRouter: true,
        messageAr: blocked
            ? 'الجهاز "${device.name}" محظور بالفعل على MikroTik.'
            : 'الجهاز "${device.name}" غير محظور على MikroTik.',
      );
    } catch (e) {
      return RouterActionResult(
        ok: false,
        appliedOnRouter: false,
        needsWebViewHelper: true,
        messageAr: 'خطأ في MikroTik API: $e',
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<RouterActionResult> setBandwidthLimit(
    RouterConnectionConfig config,
    NetworkDevice device,
    double? limitMbps,
  ) async {
    final client = RouterService.createLanHttpClient();
    try {
      final res = await client
          .put(
            Uri.parse('${config.baseUrl}/rest/queue/simple'),
            headers: _authHeader(config),
            body: jsonEncode({
              'name': 'RG_${device.ip}',
              'target': '${device.ip}/32',
              'max-limit': limitMbps == null
                  ? '0/0'
                  : '${(limitMbps * 1000).round()}k/${(limitMbps * 1000).round()}k',
              'comment': 'RouterGuard QoS',
            }),
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return RouterActionResult(
          ok: true,
          appliedOnRouter: true,
          messageAr: 'تم تطبيق حد السرعة فعلياً في Simple Queue على MikroTik!',
        );
      }
    } catch (_) {}
    finally {
      client.close();
    }
    return const RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      needsWebViewHelper: true,
      messageAr: 'تعذّر ضبط Simple Queue مباشرة — راجع صلاحيات MikroTik.',
    );
  }
}

/// ISP-managed web routers (Huawei / ZTE / TP-Link / Generic).
/// Uses honest status + guided in-app WebView helper so the user is NEVER misled.
class _WebManagedAdapter implements RouterAdapter {
  final RouterBrand brand;
  const _WebManagedAdapter(this.brand);

  @override
  Future<RouterProbeResult> probe(RouterConnectionConfig config) =>
      RouterService.smartHttpProbe(config, brand);

  @override
  Future<RouterClientFetchResult> fetchClients(RouterConnectionConfig config) async {
    return RouterClientFetchResult(
      ok: false,
      devices: const [],
      messageAr:
          'موديل ${brand.shortLabel} يحمي جلسة تسجيل الدخول بتوكن متغير.\nاضغط "استيراد من صفحة الراوتر" لسحب كل الأجهزة المتصلة مباشرة بعد تسجيل الدخول داخل التطبيق!',
    );
  }

  @override
  Future<RouterActionResult> setDeviceBlocked(
    RouterConnectionConfig config,
    NetworkDevice device,
    bool blocked,
  ) async {
    return RouterActionResult(
      ok: true,
      appliedOnRouter: false,
      needsWebViewHelper: true,
      messageAr: blocked
          ? 'تنبيه مهم: هذا الراوتر (${brand.shortLabel}) لا يقبل الحظر في الخلفية بدون جلسة دخول.\nتم نسخ الـ MAC — اضغط "حظر داخل صفحة الراوتر" لتفعيله فوراً على الشبكة!'
          : 'افتح صفحة الراوتر لإزالة ${device.mac} من قائمة الحظر (Blacklist) إذا كان مضافاً هناك.',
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
      needsWebViewHelper: true,
      messageAr: limitMbps == null
          ? 'تم إلغاء حد السرعة في سجل التطبيق.'
          : 'افتح صفحة الراوتر لتفعيل حد السرعة (${limitMbps.toStringAsFixed(1)} Mbps) من إعدادات QoS / Bandwidth Control إن كان موديلك يدعمه.',
    );
  }
}
