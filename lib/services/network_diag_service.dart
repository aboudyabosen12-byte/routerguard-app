import 'dart:async';
import 'dart:io';

class PingSample {
  final int seq;
  final int? latencyMs; // null = timeout/loss
  final DateTime time;

  const PingSample({
    required this.seq,
    required this.latencyMs,
    required this.time,
  });

  bool get ok => latencyMs != null;
}

class DnsPreset {
  final String nameAr;
  final String primary;
  final String secondary;
  final String tag;
  final int port;

  const DnsPreset({
    required this.nameAr,
    required this.primary,
    required this.secondary,
    required this.tag,
    this.port = 53,
  });
}

class DnsBenchmarkResult {
  final DnsPreset preset;
  final int? latencyMs;
  final bool reachable;

  const DnsBenchmarkResult({
    required this.preset,
    required this.latencyMs,
    required this.reachable,
  });
}

class NetworkDiagService {
  static const List<DnsPreset> dnsPresets = [
    DnsPreset(
      nameAr: 'Cloudflare',
      primary: '1.1.1.1',
      secondary: '1.0.0.1',
      tag: 'الأسرع غالباً للألعاب والتصفح',
    ),
    DnsPreset(
      nameAr: 'Google DNS',
      primary: '8.8.8.8',
      secondary: '8.8.4.4',
      tag: 'ثبات عالي وتغطية ممتازة',
    ),
    DnsPreset(
      nameAr: 'AdGuard DNS',
      primary: '94.140.14.14',
      secondary: '94.140.15.15',
      tag: 'حجب الإعلانات والتتبع',
    ),
    DnsPreset(
      nameAr: 'AdGuard Family',
      primary: '94.140.14.15',
      secondary: '94.140.15.16',
      tag: 'حماية عائلية وحجب مواقع غير آمنة',
    ),
    DnsPreset(
      nameAr: 'Quad9',
      primary: '9.9.9.9',
      secondary: '149.112.112.112',
      tag: 'حماية أمنية من الروابط الخبيثة',
    ),
  ];

  /// Measures real TCP connect latency to port 53 or 443/80 (works on Android without root/raw ICMP).
  static Future<int?> measureHostLatencyMs(
    String host, {
    List<int> ports = const [53, 443, 80],
    Duration timeout = const Duration(milliseconds: 1800),
  }) async {
    for (final port in ports) {
      final sw = Stopwatch()..start();
      try {
        final socket = await Socket.connect(host, port, timeout: timeout);
        sw.stop();
        socket.destroy();
        return sw.elapsedMilliseconds;
      } catch (_) {
        sw.stop();
      }
    }
    return null;
  }

  static Future<List<DnsBenchmarkResult>> benchmarkDns() async {
    final results = await Future.wait(dnsPresets.map((preset) async {
      final times = <int>[];
      for (var i = 0; i < 2; i++) {
        final t = await measureHostLatencyMs(
          preset.primary,
          ports: const [53, 443],
          timeout: const Duration(milliseconds: 1500),
        );
        if (t != null) times.add(t);
      }
      if (times.isEmpty) {
        return DnsBenchmarkResult(preset: preset, latencyMs: null, reachable: false);
      }
      final best = times.reduce((a, b) => a < b ? a : b);
      return DnsBenchmarkResult(preset: preset, latencyMs: best, reachable: true);
    }));

    results.sort((a, b) {
      if (!a.reachable && !b.reachable) return 0;
      if (!a.reachable) return 1;
      if (!b.reachable) return -1;
      return (a.latencyMs ?? 9999).compareTo(b.latencyMs ?? 9999);
    });
    return results;
  }

  /// Generates a formatted Arabic technical complaint ticket ready to copy/send to WE/Vodafone/Orange/Etisalat.
  static String buildIspComplaintTicket({
    required String snrDown,
    required String snrUp,
    required String attDown,
    required String attUp,
    required String syncDown,
    required String maxDown,
    required String crcErrors,
    required String modulation,
    String? latestSpeedSummary,
    String? ispName,
  }) {
    final isp = (ispName == null || ispName.trim().isEmpty) ? 'الدعم الفني' : ispName.trim();
    final speedPart = latestSpeedSummary != null && latestSpeedSummary.isNotEmpty
        ? '\n• نتيجة آخر اختبار سرعة: $latestSpeedSummary'
        : '';

    return '''
السلام عليكم فريق $isp،
أواجه ضعفاً/تقطيعاً في خدمة الإنترنت الأرضي، وهذه قراءات خط التليفون الحالية من الراوتر:

• نوع الاتصال (Modulation): $modulation
• معامل التشويش (SNR Margin): Down $snrDown dB / Up $snrUp dB
• التوهين (Line Attenuation): Down $attDown dB / Up $attUp dB
• السرعة الحالية (Actual Rate): $syncDown Mbps
• أقصى سرعة يتحملها الخط (Attainable Rate): $maxDown Mbps
• أخطاء CRC Errors: $crcErrors$speedPart

يرجى فحص البورت/الكابينة ومراجعة كفاءة الخط الأرضي وتحديث حالة الخدمة.
شكراً لكم.
(تقرير مُعد بواسطة تطبيق راوتر جارد Pro - المطور عبده هانى)
'''.trim();
  }
}
