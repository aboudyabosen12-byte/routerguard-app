import 'package:flutter_test/flutter_test.dart';
import 'package:routerguard_app/models/models.dart';
import 'package:routerguard_app/services/lan_scanner_service.dart';
import 'package:routerguard_app/services/network_diag_service.dart';

void main() {
  test('QuotaPlan computes remaining and daily allowance accurately', () {
    const plan = QuotaPlan(totalGb: 250, usedGb: 100, renewalDay: 15);
    expect(plan.remainingGb, 150);
    expect(plan.usedRatio, closeTo(0.4, 0.001));
    expect(plan.dailyAllowanceGb, greaterThan(0));
    expect(plan.daysUntilRenewal, inInclusiveRange(1, 31));
  });

  test('DeviceSchedule handles overnight blocking windows', () {
    const schedule = DeviceSchedule(
      enabled: true,
      startMinutes: 23 * 60,
      endMinutes: 7 * 60,
      blockDuringWindow: true,
    );
    expect(schedule.shouldBeBlocked(DateTime(2026, 12, 26, 23, 30)), isTrue);
    expect(schedule.shouldBeBlocked(DateTime(2026, 12, 26, 3, 0)), isTrue);
    expect(schedule.shouldBeBlocked(DateTime(2026, 12, 26, 12, 0)), isFalse);
  });

  test('LineStats classifies SNR margin in plain Arabic', () {
    final good = LineStats(
      snrDownDb: 15.0,
      attenuationDownDb: 12.0,
      updatedAt: DateTime.now(),
    );
    expect(good.snrScore, 3);
    expect(good.snrRatingAr, contains('ممتاز'));

    final bad = LineStats(
      snrDownDb: 4.2,
      attenuationDownDb: 50.0,
      updatedAt: DateTime.now(),
    );
    expect(bad.snrScore, 0);
    expect(bad.overallDiagnosisAr, contains('ضعف'));
  });

  test('GuestWifiConfig formats standard scannable Wi-Fi QR payload', () {
    const cfg = GuestWifiConfig(ssid: 'Studio', password: 'Pass;123');
    expect(cfg.qrPayload, 'WIFI:T:WPA;S:Studio;P:Pass\\;123;;');
  });

  test('NetworkDiagService builds formatted Arabic ISP complaint ticket', () {
    final ticket = NetworkDiagService.buildIspComplaintTicket(
      snrDown: '6.2',
      snrUp: '9.4',
      attDown: '38.0',
      attUp: '19.5',
      syncDown: '18.5',
      maxDown: '26.0',
      crcErrors: '240',
      modulation: 'VDSL2 (17a)',
      latestSpeedSummary: 'تحميل 15.2 Mbps',
      ispName: 'WE',
    );
    expect(ticket, contains('SNR Margin'));
    expect(ticket, contains('6.2 dB'));
    expect(ticket, contains('240'));
    expect(ticket, contains('WE'));
    expect(ticket, contains('عبده هانى'));
  });

  test('DNS presets include major fast and ad-blocking providers', () {
    expect(NetworkDiagService.dnsPresets.length, greaterThanOrEqualTo(5));
    expect(
      NetworkDiagService.dnsPresets.any((d) => d.primary == '1.1.1.1'),
      isTrue,
    );
    expect(
      NetworkDiagService.dnsPresets.any((d) => d.primary == '8.8.8.8'),
      isTrue,
    );
  });

  test('LanScannerService validates RFC1918 private LAN IPs strictly', () {
    expect(LanScannerService.isPrivateIpv4('192.168.1.1'), isTrue);
    expect(LanScannerService.isPrivateIpv4('10.0.0.1'), isTrue);
    expect(LanScannerService.isPrivateIpv4('172.16.5.10'), isTrue);
    expect(LanScannerService.isPrivateIpv4('8.8.8.8'), isFalse);
    expect(LanScannerService.isPrivateIpv4('1.1.1.1'), isFalse);
  });

  test('RouterBrand flags OpenWrt and MikroTik as direct API supported', () {
    expect(RouterBrand.openwrt.supportsDirectApi, isTrue);
    expect(RouterBrand.mikrotik.supportsDirectApi, isTrue);
    expect(RouterBrand.zte.supportsDirectApi, isFalse);
    expect(RouterBrand.huawei.macFilterPathAr, contains('WLAN Filtering'));
  });

  test('NetworkDevice persists appliedOnRouter flag in JSON', () {
    final dev = NetworkDevice(
      id: 'd1',
      name: 'TV',
      vendor: 'LG',
      ip: '192.168.1.20',
      mac: '78:02:F8:11:22:33',
      category: DeviceCategory.tv,
      isBlocked: true,
      appliedOnRouter: true,
      lastSeen: DateTime(2026, 12, 26),
      source: 'router',
    );
    final decoded = NetworkDevice.fromJson(dev.toJson());
    expect(decoded.appliedOnRouter, isTrue);
    expect(decoded.source, 'router');
  });
}
