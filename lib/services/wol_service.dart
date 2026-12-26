import 'dart:io';
import 'dart:typed_data';

class WolResult {
  final bool sent;
  final String messageAr;

  const WolResult({required this.sent, required this.messageAr});
}

/// Sends a real IEEE 802.3 Wake-on-LAN Magic Packet (UDP broadcast port 9).
class WolService {
  static Future<WolResult> wakeDevice({
    required String macAddress,
    String broadcastIp = '255.255.255.255',
    int port = 9,
  }) async {
    final cleaned = macAddress.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (cleaned.length != 12) {
      return const WolResult(
        sent: false,
        messageAr: 'عنوان الـ MAC غير صالح لإرسال حزمة Wake-on-LAN (مثال: 00:1B:21:8F:32:A1).',
      );
    }

    final macBytes = Uint8List(6);
    for (var i = 0; i < 6; i++) {
      macBytes[i] = int.parse(cleaned.substring(i * 2, i * 2 + 2), radix: 16);
    }

    // Magic packet: 6x 0xFF followed by 16x MAC address (102 bytes total)
    final packet = Uint8List(6 + 16 * 6);
    for (var i = 0; i < 6; i++) {
      packet[i] = 0xFF;
    }
    for (var i = 0; i < 16; i++) {
      packet.setRange(6 + i * 6, 6 + (i + 1) * 6, macBytes);
    }

    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      // Send both to global broadcast and subnet broadcast if derivable
      socket.send(packet, InternetAddress(broadcastIp), port);
      socket.send(packet, InternetAddress('255.255.255.255'), 7);

      return WolResult(
        sent: true,
        messageAr:
            'تم إرسال إشارة التشغيل (Magic Packet) إلى $macAddress بنجاح.\nتأكد أن خيار Wake-on-LAN مفعّل في BIOS وكارت الشبكة للكمبيوتر.',
      );
    } catch (e) {
      return WolResult(
        sent: false,
        messageAr: 'تعذّر إرسال إشارة Wake-on-LAN: $e',
      );
    } finally {
      socket?.close();
    }
  }
}
