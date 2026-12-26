import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import 'native_wifi_service.dart';

class LanScanResult {
  final String? localIp;
  final String? gatewayIp;
  final String? subnetPrefix;
  final List<NetworkDevice> devices;
  final String messageAr;
  final int icmpHits;
  final int ssdpHits;
  final int tcpHits;

  const LanScanResult({
    this.localIp,
    this.gatewayIp,
    this.subnetPrefix,
    required this.devices,
    required this.messageAr,
    this.icmpHits = 0,
    this.ssdpHits = 0,
    this.tcpHits = 0,
  });
}

class LanScannerService {
  static const Map<String, String> _ouiVendors = {
    '00:1A:2B': 'TP-Link',
    '50:C7:BF': 'TP-Link',
    'C0:25:E9': 'TP-Link',
    'D8:0D:17': 'TP-Link',
    'B0:BE:76': 'TP-Link',
    '28:6E:D4': 'Huawei',
    '48:DB:50': 'Huawei',
    '70:72:3C': 'Huawei',
    '9C:52:F8': 'Huawei',
    'E4:A8:B6': 'Huawei',
    '00:19:C6': 'ZTE',
    '64:13:6C': 'ZTE',
    '98:F5:37': 'ZTE',
    'DC:02:8E': 'ZTE',
    'FC:C8:97': 'ZTE',
    '3C:22:FB': 'Apple',
    'A4:83:E7': 'Apple',
    'F0:18:98': 'Apple',
    'BC:9F:EF': 'Apple',
    'DC:A9:04': 'Apple',
    '14:5A:FC': 'Samsung',
    '34:23:BA': 'Samsung',
    '78:47:1D': 'Samsung',
    'D0:87:E2': 'Samsung',
    '50:01:BB': 'Samsung',
    '04:CF:8C': 'Xiaomi',
    '28:6C:07': 'Xiaomi',
    '64:CE:01': 'Xiaomi',
    'F4:60:E2': 'Xiaomi',
    '50:8F:4C': 'Xiaomi',
    'AC:63:BE': 'Oppo / Realme',
    '94:65:2D': 'OnePlus / Oppo',
    'D4:61:DA': 'Vivo / Honor',
    '78:02:F8': 'LG Smart TV',
    'A8:23:FE': 'LG Smart TV',
    '00:04:1F': 'Sony PlayStation',
    'F8:D0:AC': 'Sony',
    'B8:27:EB': 'Raspberry Pi',
    'DC:A6:32': 'Raspberry Pi',
    '24:0A:C4': 'Espressif IoT',
    '18:FE:34': 'Espressif IoT',
    '3C:7C:3F': 'ASUS',
    '14:DD:A9': 'ASUS',
    'D4:3D:7E': 'MSI PC',
    '00:1B:21': 'Intel PC',
    'E0:D5:5E': 'Gigabyte PC',
    '00:E0:4C': 'Realtek PC',
    'C8:D3:FF': 'HP',
    '18:66:DA': 'Dell',
    '54:EE:75': 'Lenovo',
    '48:8F:5A': 'MikroTik',
    '64:D1:54': 'MikroTik',
    'B8:69:F4': 'MikroTik',
    'C8:3A:35': 'Tenda',
    '1C:3B:F3': 'D-Link',
    '78:8A:20': 'Ubiquiti',
    '44:D9:E7': 'Ubiquiti',
    'F4:F5:D8': 'Google Chromecast',
    '40:B4:CD': 'Amazon Echo / Fire',
  };

  static String lookupVendor(String mac) {
    final normalized = mac.toUpperCase().replaceAll('-', ':');
    if (normalized.length < 8) return 'غير معروف';
    final prefix = normalized.substring(0, 8);
    return _ouiVendors[prefix] ?? 'جهاز شبكة';
  }

  static Future<String?> detectLocalWifiIp() async {
    final native = await NativeWifiService.getNetworkInfo();
    if (native.localIp != null && native.localIp!.isNotEmpty) {
      return native.localIp;
    }
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        final lower = iface.name.toLowerCase();
        if (lower.contains('wlan') || lower.contains('eth') || lower.contains('en')) {
          for (final addr in iface.addresses) {
            if (isPrivateIpv4(addr.address)) return addr.address;
          }
        }
      }
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (isPrivateIpv4(addr.address)) return addr.address;
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static bool isPrivateIpv4(String ip) {
    return ip.startsWith('192.168.') ||
        ip.startsWith('10.') ||
        RegExp(r'^172\.(1[6-9]|2[0-9]|3[0-1])\.').hasMatch(ip);
  }

  static String? suggestGateway(String? localIp) {
    if (localIp == null) return null;
    final parts = localIp.split('.');
    if (parts.length != 4) return null;
    return '${parts[0]}.${parts[1]}.${parts[2]}.1';
  }

  static Future<LanScanResult> scanSubnet({
    String? overrideGateway,
    void Function(double progress, String phaseAr)? onProgress,
  }) async {
    onProgress?.call(0.05, 'جاري قراءة بيانات شبكة الواي فاي...');
    final wifiInfo = await NativeWifiService.getNetworkInfo();
    final localIp = wifiInfo.localIp ?? await detectLocalWifiIp();
    final gatewayIp = wifiInfo.gatewayIp ??
        overrideGateway ??
        suggestGateway(localIp);

    String? prefix = wifiInfo.subnetPrefix;
    if (prefix == null && localIp != null) {
      final p = localIp.split('.');
      if (p.length == 4) prefix = '${p[0]}.${p[1]}.${p[2]}';
    }
    if (prefix == null &&
        gatewayIp != null &&
        gatewayIp.split('.').length == 4) {
      final p = gatewayIp.split('.');
      prefix = '${p[0]}.${p[1]}.${p[2]}';
    }

    if (prefix == null) {
      return const LanScanResult(
        devices: [],
        messageAr:
            'الهاتف غير متصل بشبكة واي فاي محلية الآن. اتصل بالواي فاي ثم أعد الفحص.',
      );
    }

    final found = <String, NetworkDevice>{};
    final now = DateTime.now();

    // Always include router gateway and this phone immediately
    if (gatewayIp != null && gatewayIp.isNotEmpty) {
      found[gatewayIp] = NetworkDevice(
        id: 'lan_gw_${gatewayIp.replaceAll('.', '_')}',
        name: 'الراوتر الرئيسي',
        vendor: 'Gateway / Router',
        ip: gatewayIp,
        mac: 'ROUTER-GW',
        category: DeviceCategory.iot,
        isOnline: true,
        isTrusted: true,
        isImportant: true,
        lastSeen: now,
        source: 'lan',
      );
    }
    if (localIp != null && localIp.isNotEmpty) {
      found[localIp] = NetworkDevice(
        id: 'lan_self',
        name: 'هذا الهاتف',
        vendor: 'Android',
        ip: localIp,
        mac: 'LOCAL-DEVICE',
        category: DeviceCategory.phone,
        isOnline: true,
        isTrusted: true,
        isImportant: true,
        lastSeen: now,
        source: 'lan',
      );
    }

    // Layer 1: Native Android parallel ICMP Ping + isReachable + ARP/ip neigh
    onProgress?.call(0.15, 'جاري إرسال Ping لكل أجهزة $prefix.0/24...');
    final pingHits = await NativeWifiService.pingSweep(prefix);
    var icmpCount = 0;
    for (final hit in pingHits) {
      icmpCount++;
      final isGw = hit.ip == gatewayIp;
      final isSelf = hit.ip == localIp;
      final hasMac = hit.mac.contains(':') && hit.mac != '00:00:00:00:00:00';
      final vendor = isGw
          ? 'Gateway / Router'
          : isSelf
              ? 'Android'
              : (hasMac ? lookupVendor(hit.mac) : 'جهاز نشط (Wi-Fi)');
      final existing = found[hit.ip];
      found[hit.ip] = NetworkDevice(
        id: existing?.id ??
            (hasMac
                ? 'lan_${hit.mac.replaceAll(':', '')}'
                : 'lan_${hit.ip.replaceAll('.', '_')}'),
        name: existing?.name ?? (isGw ? 'الراوتر الرئيسي' : '$vendor (${hit.ip})'),
        vendor: vendor,
        ip: hit.ip,
        mac: hasMac
            ? hit.mac.toUpperCase()
            : (existing?.mac ?? 'مخفي (Android 10+)'),
        category: isGw
            ? DeviceCategory.iot
            : isSelf
                ? DeviceCategory.phone
                : _guessCategory(vendor, const []),
        isOnline: true,
        isTrusted: isGw || isSelf,
        isImportant: isGw || isSelf,
        isIntruder: false,
        lastSeen: now,
        source: 'lan',
      );
    }

    // Layer 2: SSDP / UPnP Multicast discovery (Smart TVs, Routers, Cast, PlayStation)
    onProgress?.call(0.48, 'جاري البحث عبر SSDP / UPnP (الشاشات والأجهزة الذكية)...');
    final ssdpDevices = await _discoverSsdp(prefix);
    var ssdpCount = 0;
    for (final entry in ssdpDevices.entries) {
      ssdpCount++;
      final ip = entry.key;
      final hint = entry.value;
      final existing = found[ip];
      final isGw = ip == gatewayIp;
      if (existing != null) {
        if (!isGw && existing.vendor.contains('نشط')) {
          found[ip] = existing.copyWith(
            name: hint,
            vendor: hint,
            category: _guessCategory(hint, const []),
          );
        }
      } else {
        found[ip] = NetworkDevice(
          id: 'lan_${ip.replaceAll('.', '_')}',
          name: '$hint ($ip)',
          vendor: hint,
          ip: ip,
          mac: 'مخفي (Android 10+)',
          category: _guessCategory(hint, const []),
          isOnline: true,
          isTrusted: isGw,
          isImportant: isGw,
          lastSeen: now,
          source: 'lan',
        );
      }
    }

    // Layer 3: Expanded TCP port probe on hosts not yet answered (catches devices blocking ICMP)
    onProgress?.call(0.62, 'جاري فحص المنافذ للأجهزة التي تمنع الـ Ping...');
    const ports = [80, 443, 53, 22, 139, 445, 554, 1900, 5555, 62078, 7000, 8008, 8009, 8080, 9100];
    const batchSize = 28;
    var tcpCount = 0;
    var scanned = 0;

    for (var start = 1; start <= 254; start += batchSize) {
      final end = (start + batchSize - 1).clamp(1, 254);
      final futures = <Future<void>>[];

      for (var host = start; host <= end; host++) {
        final ip = '$prefix.$host';
        if (found.containsKey(ip) && found[ip]!.mac.contains(':')) {
          scanned++;
          continue;
        }
        futures.add(() async {
          final openPorts = await _probeHost(ip, ports);
          if (openPorts.isNotEmpty) {
            tcpCount++;
            final existing = found[ip];
            final vendor = _guessVendorFromPorts(openPorts, ip == gatewayIp);
            if (existing == null) {
              found[ip] = NetworkDevice(
                id: 'lan_${ip.replaceAll('.', '_')}',
                name: ip == gatewayIp ? 'الراوتر الرئيسي' : '$vendor ($ip)',
                vendor: vendor,
                ip: ip,
                mac: 'مخفي (Android 10+)',
                category: _guessCategory(vendor, openPorts),
                isOnline: true,
                isTrusted: ip == gatewayIp,
                isImportant: ip == gatewayIp,
                lastSeen: now,
                source: 'lan',
              );
            } else if (existing.vendor.contains('نشط')) {
              found[ip] = existing.copyWith(
                name: '$vendor ($ip)',
                vendor: vendor,
                category: _guessCategory(vendor, openPorts),
              );
            }
          }
          scanned++;
        }());
      }
      await Future.wait(futures);
      onProgress?.call(0.62 + (scanned / 254.0) * 0.32, 'جاري فحص المنافذ (${(scanned / 254 * 100).toInt()}%)...');
    }

    // Layer 4: NetBIOS hostname lookup on Windows PCs found so far
    onProgress?.call(0.95, 'جاري قراءة أسماء أجهزة الكمبيوتر...');
    await _enrichNetBiosNames(found);

    final list = found.values.toList()
      ..sort((a, b) {
        if (a.ip == gatewayIp) return -1;
        if (b.ip == gatewayIp) return 1;
        final la = int.tryParse(a.ip.split('.').last) ?? 999;
        final lb = int.tryParse(b.ip.split('.').last) ?? 999;
        return la.compareTo(lb);
      });

    onProgress?.call(1.0, 'اكتمل الفحص!');

    final hiddenMacs =
        list.where((d) => d.mac.contains('مخفي')).length;
    final macNote = hiddenMacs > 0
        ? '\nملاحظة أندرويد 10+: نظام أندرويد يخفي الـ MAC الحقيقي؛ اضغط "استيراد من صفحة الراوتر" لجلب جميع الأجهزة بالـ MAC والاسم الكامل 100%.'
        : '';

    return LanScanResult(
      localIp: localIp,
      gatewayIp: gatewayIp,
      subnetPrefix: prefix,
      devices: list,
      icmpHits: icmpCount,
      ssdpHits: ssdpCount,
      tcpHits: tcpCount,
      messageAr:
          'تم اكتشاف ${list.length} جهاز على الشبكة $prefix.0/24 (Ping: $icmpCount • UPnP: $ssdpCount • منافذ: $tcpCount).$macNote',
    );
  }

  static Future<Map<String, String>> _discoverSsdp(String prefix) async {
    final results = <String, String>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      const msg =
          'M-SEARCH * HTTP/1.1\r\n'
          'HOST: 239.255.255.250:1900\r\n'
          'MAN: "ssdp:discover"\r\n'
          'MX: 1\r\n'
          'ST: ssdp:all\r\n\r\n';
      socket.send(
        utf8.encode(msg),
        InternetAddress('239.255.255.250'),
        1900,
      );

      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = socket?.receive();
          if (dg == null) return;
          final ip = dg.address.address;
          if (!ip.startsWith('$prefix.')) return;
          final text = utf8.decode(dg.data, allowMalformed: true);
          final serverMatch =
              RegExp(r'^SERVER:\s*(.+)$', caseSensitive: false, multiLine: true)
                  .firstMatch(text);
          final label = _cleanSsdpLabel(serverMatch?.group(1)?.trim() ?? 'جهاز UPnP');
          results.putIfAbsent(ip, () => label);
        }
      });

      await Future.delayed(const Duration(milliseconds: 1400));
      await sub.cancel();
    } catch (_) {
    } finally {
      socket?.close();
    }
    return results;
  }

  static String _cleanSsdpLabel(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('lg') || lower.contains('webos')) return 'LG Smart TV';
    if (lower.contains('samsung') || lower.contains('tizen')) return 'Samsung TV / جهاز';
    if (lower.contains('sony') || lower.contains('playstation')) return 'Sony / PlayStation';
    if (lower.contains('chromecast') || lower.contains('eureka') || lower.contains('google')) {
      return 'Google Cast / Android TV';
    }
    if (lower.contains('windows')) return 'كمبيوتر Windows';
    if (lower.contains('huawei')) return 'Huawei';
    if (lower.contains('zte')) return 'ZTE';
    if (lower.contains('tp-link')) return 'TP-Link';
    if (lower.contains('miniupnpd') || lower.contains('openwrt')) return 'راوتر / OpenWrt';
    final short = raw.split('/').first.trim();
    return short.isEmpty ? 'جهاز ذكي (UPnP)' : short;
  }

  static Future<void> _enrichNetBiosNames(
    Map<String, NetworkDevice> found,
  ) async {
    final targets = found.values
        .where((d) =>
            d.category == DeviceCategory.pc || d.vendor.contains('نشط'))
        .take(16)
        .toList();
    if (targets.isEmpty) return;

    await Future.wait(targets.map((d) async {
      final host = await _queryNetBiosName(d.ip);
      if (host != null && host.isNotEmpty) {
        found[d.ip] = d.copyWith(
          name: host,
          category: DeviceCategory.pc,
          vendor: 'كمبيوتر / NetBIOS',
        );
      }
    }));
  }

  static Future<String?> _queryNetBiosName(String ip) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      // Standard NetBIOS Node Status (NBSTAT) query packet
      final query = <int>[
        0x13, 0x37, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x20, 0x43, 0x4B,
        ...List.filled(30, 0x41),
        0x00, 0x00, 0x21, 0x00, 0x01,
      ];
      socket.send(query, InternetAddress(ip), 137);
      final completer = Completer<String?>();
      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final dg = socket?.receive();
          if (dg == null || dg.data.length < 75) return;
          final numNames = dg.data[56];
          if (numNames > 0) {
            final nameBytes = dg.data.sublist(57, 72);
            final name = ascii.decode(nameBytes, allowInvalid: true).trim();
            if (name.isNotEmpty && !completer.isCompleted) {
              completer.complete(name);
            }
          }
        }
      });
      final res = await completer.future
          .timeout(const Duration(milliseconds: 450), onTimeout: () => null);
      await sub.cancel();
      return res;
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  static Future<List<int>> _probeHost(String ip, List<int> ports) async {
    final open = <int>[];
    final checks = ports.map((port) async {
      try {
        final socket = await Socket.connect(
          ip,
          port,
          timeout: const Duration(milliseconds: 240),
        );
        socket.destroy();
        open.add(port);
      } catch (_) {}
    });
    await Future.wait(checks);
    return open;
  }

  static String _guessVendorFromPorts(List<int> openPorts, bool isGw) {
    if (isGw) return 'راوتر';
    if (openPorts.contains(62078) || openPorts.contains(7000)) {
      return 'Apple (iPhone/iPad/Mac)';
    }
    if (openPorts.contains(445) || openPorts.contains(139)) {
      return 'كمبيوتر Windows';
    }
    if (openPorts.contains(8008) || openPorts.contains(8009)) {
      return 'Android TV / Chromecast';
    }
    if (openPorts.contains(5555)) return 'جهاز Android';
    if (openPorts.contains(554)) return 'كاميرا / NVR';
    if (openPorts.contains(9100)) return 'طابعة شبكة';
    if (openPorts.contains(22)) return 'Linux / جهاز متقدم';
    return 'جهاز متصل';
  }

  static DeviceCategory _guessCategory(String vendor, List<int> openPorts) {
    final v = vendor.toLowerCase();
    if (openPorts.contains(62078) ||
        v.contains('apple') ||
        v.contains('samsung') ||
        v.contains('xiaomi') ||
        v.contains('oppo') ||
        v.contains('vivo') ||
        v.contains('oneplus') ||
        v.contains('android')) {
      return v.contains('tv') ? DeviceCategory.tv : DeviceCategory.phone;
    }
    if (openPorts.contains(445) ||
        openPorts.contains(139) ||
        v.contains('windows') ||
        v.contains('intel') ||
        v.contains('realtek') ||
        v.contains('giga') ||
        v.contains('dell') ||
        v.contains('hp') ||
        v.contains('lenovo') ||
        v.contains('asus') ||
        v.contains('msi')) {
      return DeviceCategory.pc;
    }
    if (openPorts.contains(8008) ||
        openPorts.contains(8009) ||
        v.contains('lg') ||
        v.contains('smart tv') ||
        v.contains('cast')) {
      return DeviceCategory.tv;
    }
    if (v.contains('playstation') || v.contains('sony')) {
      return DeviceCategory.console;
    }
    if (openPorts.contains(554) ||
        v.contains('espressif') ||
        v.contains('كاميرا')) {
      return DeviceCategory.iot;
    }
    return DeviceCategory.unknown;
  }
}
