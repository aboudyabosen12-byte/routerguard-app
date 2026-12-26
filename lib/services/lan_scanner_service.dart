import 'dart:async';
import 'dart:io';

import '../models/models.dart';

class LanScanResult {
  final String? localIp;
  final String? subnetPrefix;
  final List<NetworkDevice> devices;
  final String messageAr;

  const LanScanResult({
    this.localIp,
    this.subnetPrefix,
    required this.devices,
    required this.messageAr,
  });
}

class LanScannerService {
  static const Map<String, String> _ouiVendors = {
    '00:1A:2B': 'TP-Link',
    '50:C7:BF': 'TP-Link',
    'C0:25:E9': 'TP-Link',
    'D8:0D:17': 'TP-Link',
    '28:6E:D4': 'Huawei',
    '48:DB:50': 'Huawei',
    '70:72:3C': 'Huawei',
    '9C:52:F8': 'Huawei',
    '00:19:C6': 'ZTE',
    '64:13:6C': 'ZTE',
    '98:F5:37': 'ZTE',
    'DC:02:8E': 'ZTE',
    '3C:22:FB': 'Apple',
    'A4:83:E7': 'Apple',
    'F0:18:98': 'Apple',
    'BC:9F:EF': 'Apple',
    '14:5A:FC': 'Samsung',
    '34:23:BA': 'Samsung',
    '78:47:1D': 'Samsung',
    'D0:87:E2': 'Samsung',
    '04:CF:8C': 'Xiaomi',
    '28:6C:07': 'Xiaomi',
    '64:CE:01': 'Xiaomi',
    'F4:60:E2': 'Xiaomi',
    'AC:63:BE': 'Oppo / Realme',
    '78:02:F8': 'LG Smart TV',
    'A8:23:FE': 'LG Smart TV',
    '00:04:1F': 'Sony PlayStation',
    'F8:D0:AC': 'Sony',
    'B8:27:EB': 'Raspberry Pi',
    '24:0A:C4': 'Espressif IoT',
    '18:FE:34': 'Espressif IoT',
    '3C:7C:3F': 'ASUS',
    '14:DD:A9': 'ASUS',
    'D4:3D:7E': 'Micro-Star PC',
    '00:1B:21': 'Intel PC',
    'E0:D5:5E': 'Giga-Byte PC',
    '00:E0:4C': 'Realtek PC',
  };

  static String lookupVendor(String mac) {
    final normalized = mac.toUpperCase().replaceAll('-', ':');
    if (normalized.length < 8) return 'غير معروف';
    final prefix = normalized.substring(0, 8);
    return _ouiVendors[prefix] ?? 'جهاز شبكة';
  }

  static Future<String?> detectLocalWifiIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        final lower = iface.name.toLowerCase();
        if (lower.contains('wlan') || lower.contains('eth') || lower.contains('en')) {
          for (final addr in iface.addresses) {
            if (_isPrivateIpv4(addr.address)) return addr.address;
          }
        }
      }
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (_isPrivateIpv4(addr.address)) return addr.address;
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  static bool _isPrivateIpv4(String ip) {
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
    void Function(double progress)? onProgress,
  }) async {
    final localIp = await detectLocalWifiIp();
    String? prefix;

    if (localIp != null) {
      final p = localIp.split('.');
      if (p.length == 4) prefix = '${p[0]}.${p[1]}.${p[2]}';
    } else if (overrideGateway != null && overrideGateway.split('.').length == 4) {
      final p = overrideGateway.split('.');
      prefix = '${p[0]}.${p[1]}.${p[2]}';
    }

    if (prefix == null) {
      return const LanScanResult(
        devices: [],
        messageAr: 'تأكد من اتصالك بشبكة الواي فاي المحلية ثم أعد المحاولة.',
      );
    }

    final arpTable = await _readArpTable();
    final found = <String, NetworkDevice>{};
    final now = DateTime.now();

    // Add ARP entries immediately if accessible (Android 9 and older)
    for (final entry in arpTable.entries) {
      final ip = entry.key;
      final mac = entry.value;
      if (ip.startsWith('$prefix.') && mac != '00:00:00:00:00:00') {
        final isGw = ip == '$prefix.1';
        final vendor = lookupVendor(mac);
        found[ip] = NetworkDevice(
          id: 'lan_${mac.replaceAll(':', '')}',
          name: isGw ? 'الراوتر الرئيسي' : '$vendor ($ip)',
          vendor: vendor,
          ip: ip,
          mac: mac.toUpperCase(),
          category: isGw ? DeviceCategory.iot : _guessCategory(vendor, const []),
          isOnline: true,
          isTrusted: isGw,
          isImportant: isGw,
          isIntruder: !isGw,
          lastSeen: now,
          source: 'lan',
        );
      }
    }

    // Active TCP probe across .1 .. .254 in parallel batches
    const ports = [80, 443, 53, 22, 445, 554, 8080, 62078, 9100];
    const batchSize = 24;
    var scanned = 0;

    for (var start = 1; start <= 254; start += batchSize) {
      final end = (start + batchSize - 1).clamp(1, 254);
      final futures = <Future<void>>[];

      for (var host = start; host <= end; host++) {
        final ip = '$prefix.$host';
        if (ip == localIp) {
          found[ip] = NetworkDevice(
            id: 'lan_self',
            name: 'هذا الهاتف',
            vendor: 'Android',
            ip: ip,
            mac: arpTable[ip]?.toUpperCase() ?? 'LOCAL-DEVICE',
            category: DeviceCategory.phone,
            isOnline: true,
            isTrusted: true,
            isImportant: true,
            lastSeen: now,
            source: 'lan',
          );
          scanned++;
          continue;
        }
        futures.add(() async {
          final openPorts = await _probeHost(ip, ports);
          if (openPorts.isNotEmpty) {
            final mac = arpTable[ip]?.toUpperCase() ?? 'N/A (Android 10+)';
            final vendor = mac.contains(':') ? lookupVendor(mac) : _guessVendorFromPorts(openPorts, ip == '$prefix.1');
            final isGw = ip == '$prefix.1';
            found[ip] = NetworkDevice(
              id: 'lan_${ip.replaceAll('.', '_')}',
              name: isGw ? 'الراوتر الرئيسي ($ip)' : '$vendor ($ip)',
              vendor: vendor,
              ip: ip,
              mac: mac,
              category: isGw ? DeviceCategory.iot : _guessCategory(vendor, openPorts),
              isOnline: true,
              isTrusted: isGw,
              isImportant: isGw,
              isIntruder: false,
              lastSeen: now,
              source: 'lan',
            );
          }
          scanned++;
        }());
      }

      await Future.wait(futures);
      onProgress?.call(scanned / 254.0);
    }

    final list = found.values.toList()
      ..sort((a, b) {
        final la = int.tryParse(a.ip.split('.').last) ?? 999;
        final lb = int.tryParse(b.ip.split('.').last) ?? 999;
        return la.compareTo(lb);
      });

    return LanScanResult(
      localIp: localIp,
      subnetPrefix: prefix,
      devices: list,
      messageAr: list.isEmpty
          ? 'لم يتم العثور على أجهزة تستجيب للمنافذ المفتوحة على $prefix.0/24 — افتح لوحة الراوتر لرؤية القائمة الكاملة.'
          : 'تم اكتشاف ${list.length} جهاز نشط على الشبكة $prefix.0/24.',
    );
  }

  static Future<List<int>> _probeHost(String ip, List<int> ports) async {
    final open = <int>[];
    final checks = ports.map((port) async {
      try {
        final socket = await Socket.connect(
          ip,
          port,
          timeout: const Duration(milliseconds: 220),
        );
        socket.destroy();
        open.add(port);
      } catch (_) {
        // Closed or filtered port
      }
    });
    await Future.wait(checks);
    return open;
  }

  static Future<Map<String, String>> _readArpTable() async {
    final map = <String, String>{};
    try {
      final file = File('/proc/net/arp');
      if (!await file.exists()) return map;
      final lines = await file.readAsLines();
      for (final line in lines.skip(1)) {
        final parts = line.trim().split(RegExp(r'\s+'));
        if (parts.length >= 4) {
          final ip = parts[0];
          final mac = parts[3];
          if (mac.contains(':') && mac != '00:00:00:00:00:00') {
            map[ip] = mac;
          }
        }
      }
    } catch (_) {
      // Android 10+ restricts /proc/net/arp via SELinux
    }
    return map;
  }

  static String _guessVendorFromPorts(List<int> openPorts, bool isGw) {
    if (isGw) return 'راوتر';
    if (openPorts.contains(62078)) return 'Apple (iPhone/iPad)';
    if (openPorts.contains(445)) return 'كمبيوتر Windows';
    if (openPorts.contains(554)) return 'كاميرا / NVR';
    if (openPorts.contains(9100)) return 'طابعة شبكة';
    if (openPorts.contains(22)) return 'Linux / جهاز متقدم';
    return 'جهاز متصل';
  }

  static DeviceCategory _guessCategory(String vendor, List<int> openPorts) {
    final v = vendor.toLowerCase();
    if (openPorts.contains(62078) || v.contains('apple') || v.contains('samsung') || v.contains('xiaomi') || v.contains('oppo')) {
      return DeviceCategory.phone;
    }
    if (openPorts.contains(445) || v.contains('windows') || v.contains('intel') || v.contains('realtek') || v.contains('giga')) {
      return DeviceCategory.pc;
    }
    if (v.contains('lg') || v.contains('smart tv')) return DeviceCategory.tv;
    if (v.contains('playstation') || v.contains('sony')) return DeviceCategory.console;
    if (openPorts.contains(554) || v.contains('espressif') || v.contains('كاميرا')) return DeviceCategory.iot;
    return DeviceCategory.unknown;
  }
}
