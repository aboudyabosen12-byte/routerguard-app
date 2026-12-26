import 'package:flutter/services.dart';

class NativeWifiInfo {
  final bool isWifi;
  final String? localIp;
  final String? gatewayIp;
  final int prefixLength;
  final List<String> dnsServers;
  final String? ssid;
  final int? rssiDbm;
  final int? linkSpeedMbps;
  final int? frequencyMhz;

  const NativeWifiInfo({
    this.isWifi = false,
    this.localIp,
    this.gatewayIp,
    this.prefixLength = 24,
    this.dnsServers = const [],
    this.ssid,
    this.rssiDbm,
    this.linkSpeedMbps,
    this.frequencyMhz,
  });

  String? get subnetPrefix {
    final base = localIp ?? gatewayIp;
    if (base == null) return null;
    final parts = base.split('.');
    if (parts.length != 4) return null;
    return '${parts[0]}.${parts[1]}.${parts[2]}';
  }

  String get bandLabel {
    if (frequencyMhz == null) return 'Wi-Fi';
    return frequencyMhz! >= 4900 ? '5 GHz' : '2.4 GHz';
  }

  String get signalQualityAr {
    final r = rssiDbm;
    if (r == null) return 'غير متاح';
    if (r >= -55) return 'ممتازة جداً';
    if (r >= -67) return 'جيدة جداً';
    if (r >= -75) return 'متوسطة';
    return 'ضعيفة';
  }
}

class NativeTrafficSnapshot {
  final int rxBytes;
  final int txBytes;
  final int timestampMs;

  const NativeTrafficSnapshot({
    required this.rxBytes,
    required this.txBytes,
    required this.timestampMs,
  });
}

class NativePingHit {
  final String ip;
  final String mac;

  const NativePingHit({required this.ip, required this.mac});
}

class NativeWifiService {
  static const MethodChannel _channel =
      MethodChannel('com.abdoehany.routerguard/network');

  static Future<NativeWifiInfo> getNetworkInfo() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getNetworkInfo');
      if (raw == null) return const NativeWifiInfo();
      return NativeWifiInfo(
        isWifi: raw['isWifi'] as bool? ?? false,
        localIp: raw['localIp'] as String?,
        gatewayIp: raw['gatewayIp'] as String?,
        prefixLength: (raw['prefixLength'] as num?)?.toInt() ?? 24,
        dnsServers: (raw['dnsServers'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        ssid: raw['ssid'] as String?,
        rssiDbm: (raw['rssiDbm'] as num?)?.toInt(),
        linkSpeedMbps: (raw['linkSpeedMbps'] as num?)?.toInt(),
        frequencyMhz: (raw['frequencyMhz'] as num?)?.toInt(),
      );
    } catch (_) {
      return const NativeWifiInfo();
    }
  }

  static Future<NativeTrafficSnapshot?> getTrafficStats() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getTrafficStats');
      if (raw == null) return null;
      return NativeTrafficSnapshot(
        rxBytes: (raw['rxBytes'] as num?)?.toInt() ?? 0,
        txBytes: (raw['txBytes'] as num?)?.toInt() ?? 0,
        timestampMs: (raw['timestampMs'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<List<NativePingHit>> pingSweep(String prefix) async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>(
        'pingSweep',
        {'prefix': prefix},
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map((m) => NativePingHit(
                ip: m['ip']?.toString() ?? '',
                mac: m['mac']?.toString() ?? '',
              ))
          .where((h) => h.ip.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
