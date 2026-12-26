import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/models.dart';
import '../services/lan_scanner_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

class RouterWebViewScreen extends StatefulWidget {
  final RouterConnectionConfig config;
  final AppState? state;
  final NetworkDevice? pendingDevice; // When opened to block/unblock a specific device
  final bool pendingBlock;

  const RouterWebViewScreen({
    super.key,
    required this.config,
    this.state,
    this.pendingDevice,
    this.pendingBlock = true,
  });

  @override
  State<RouterWebViewScreen> createState() => _RouterWebViewScreenState();
}

class _RouterWebViewScreenState extends State<RouterWebViewScreen> {
  late final WebViewController _controller;
  double _progress = 0;
  String _currentUrl = '';
  String? _loadError;
  bool _triedAltScheme = false;
  bool _desktopMode = false;
  bool _extracting = false;

  static const String _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.config.baseUrl;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..enableZoom(true)
      ..setBackgroundColor(const Color(0xFF0A0F1A))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100.0);
          },
          onPageStarted: (url) {
            if (mounted) {
              setState(() {
                _currentUrl = url;
                _loadError = null;
              });
            }
          },
          onPageFinished: (url) {
            if (mounted) {
              setState(() {
                _currentUrl = url;
                _progress = 1;
              });
            }
          },
          onSslAuthError: (SslAuthError request) async {
            final uri = Uri.tryParse(_currentUrl);
            final host = uri?.host ?? widget.config.gatewayIp;
            // Accept self-signed certificates strictly for local private LAN routers.
            if (LanScannerService.isPrivateIpv4(host) ||
                host.endsWith('.local')) {
              await request.proceed();
            } else {
              await request.cancel();
            }
          },
          onWebResourceError: (err) {
            if (err.isForMainFrame == true && mounted) {
              // Auto-try alternate scheme (HTTP <-> HTTPS) once before showing error
              if (!_triedAltScheme) {
                _triedAltScheme = true;
                final isHttps = _currentUrl.startsWith('https://');
                final altUrl =
                    '${isHttps ? 'http' : 'https'}://${widget.config.gatewayIp}';
                _currentUrl = altUrl;
                _controller.loadRequest(Uri.parse(altUrl));
                return;
              }
              setState(() {
                _loadError =
                    'تعذّر فتح صفحة الراوتر (${widget.config.gatewayIp}).\n'
                    '• تأكد أنك متصل بشبكة الواي فاي المنزلية (وليس بيانات الهاتف).\n'
                    '• تأكد من عنوان البوابة الصحيح عبر زر "اكتشاف تلقائي" في الإعدادات.\n'
                    'تفاصيل الخطأ: ${err.description}';
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.config.baseUrl));
  }

  Future<void> _toggleDesktopMode() async {
    setState(() => _desktopMode = !_desktopMode);
    await _controller.setUserAgent(_desktopMode ? _desktopUa : null);
    await _controller.reload();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _desktopMode
                ? 'تم تفعيل وضع سطح المكتب — تظهر القوائم كاملة الآن'
                : 'تم الرجوع لوضع الهاتف',
          ),
        ),
      );
    }
  }

  Future<void> _tryAutoFillCredentials() async {
    final user = jsonEncode(widget.config.username);
    final pass = jsonEncode(widget.config.password);
    if (widget.config.username.isEmpty && widget.config.password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('أضف اسم المستخدم وكلمة مرور الراوتر في الإعدادات أولاً'),
        ),
      );
      return;
    }
    final js = """
      (function() {
        function fill(el, val) {
          if (!el) return false;
          el.focus();
          el.value = val;
          el.dispatchEvent(new Event('input', {bubbles:true}));
          el.dispatchEvent(new Event('change', {bubbles:true}));
          return true;
        }
        var docs = [document];
        try {
          var frames = document.querySelectorAll('iframe, frame');
          for (var i = 0; i < frames.length; i++) {
            try { if (frames[i].contentDocument) docs.push(frames[i].contentDocument); } catch(e){}
          }
        } catch(e){}
        var filled = false;
        for (var d = 0; d < docs.length; d++) {
          var doc = docs[d];
          var passEl = doc.querySelector('#Frm_Password, #txt_Password, #password, #pcPassword, input[name*="pass" i], input[type="password"]');
          var userEl = doc.querySelector('#Frm_Username, #txt_Username, #username, #userName, input[name*="user" i], input[id*="user" i], input[type="text"]');
          if (userEl && fill(userEl, $user)) filled = true;
          if (passEl && fill(passEl, $pass)) filled = true;
        }
        return filled ? 'OK' : 'NONE';
      })();
    """;
    try {
      final res = await _controller.runJavaScriptReturningResult(js);
      if (mounted) {
        final ok = res.toString().contains('OK');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ok
                  ? 'تمت تعبئة بيانات الدخول — اضغط زر Login'
                  : 'لم يتم العثور على حقول تسجيل الدخول في هذه الصفحة',
            ),
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _extractDevicesFromPage() async {
    if (widget.state == null) return;
    setState(() => _extracting = true);

    const js = r"""
      (function() {
        var found = {};
        var macRe = /\b([0-9A-Fa-f]{2}(?:[:-][0-9A-Fa-f]{2}){5})\b/g;
        var ipRe = /\b((?:192\.168|10\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01]))\.\d{1,3}\.\d{1,3})\b/;

        function scanDoc(doc) {
          var rows = doc.querySelectorAll('tr, li, .device-item, .client-item, div');
          for (var i = 0; i < rows.length; i++) {
            var txt = (rows[i].innerText || '').trim();
            if (txt.length < 15 || txt.length > 420) continue;
            var macMatches = txt.match(macRe);
            var ipMatch = txt.match(ipRe);
            if (macMatches && macMatches.length > 0 && ipMatch) {
              var mac = macMatches[0].toUpperCase().replace(/-/g, ':');
              if (mac === '00:00:00:00:00:00' || mac === 'FF:FF:FF:FF:FF:FF') continue;
              var ip = ipMatch[1];
              if (!found[mac]) {
                var cleanName = txt.replace(macMatches[0], '').replace(ip, '')
                  .replace(/\s+/g, ' ').trim();
                var parts = cleanName.split(/[\t|,;]/).map(function(s){return s.trim();})
                  .filter(function(s){return s.length >= 2 && s.length <= 40 && !/^(connected|active|online|dhcp|static|wlan|lan|2\.4g|5g|ethernet|wifi|on|off|enabled|disabled|delete|edit|block)$/i.test(s);});
                var name = parts.length > 0 ? parts[0] : '';
                found[mac] = {mac: mac, ip: ip, name: name.substring(0, 32)};
              }
            }
          }
          // Fallback regex sweep over full HTML/text for JS-rendered pages
          var full = doc.body ? (doc.body.innerText + '\n' + doc.body.innerHTML) : '';
          var m;
          macRe.lastIndex = 0;
          while ((m = macRe.exec(full)) !== null) {
            var mac2 = m[1].toUpperCase().replace(/-/g, ':');
            if (mac2 === '00:00:00:00:00:00' || mac2 === 'FF:FF:FF:FF:FF:FF') continue;
            if (!found[mac2]) {
              var around = full.substring(Math.max(0, m.index - 140), Math.min(full.length, m.index + 140));
              var ip2 = around.match(ipRe);
              if (ip2) {
                found[mac2] = {mac: mac2, ip: ip2[1], name: ''};
              }
            }
          }
        }

        scanDoc(document);
        var frames = document.querySelectorAll('iframe, frame');
        for (var f = 0; f < frames.length; f++) {
          try { if (frames[f].contentDocument) scanDoc(frames[f].contentDocument); } catch(e){}
        }
        return JSON.stringify(Object.values(found));
      })();
    """;

    try {
      final raw = await _controller.runJavaScriptReturningResult(js);
      var str = raw.toString();
      if (str.startsWith('"') && str.endsWith('"')) {
        str = jsonDecode(str).toString();
      }
      final arr = jsonDecode(str) as List<dynamic>;
      final imported = <NetworkDevice>[];
      final now = DateTime.now();

      for (final item in arr.whereType<Map>()) {
        final mac = (item['mac']?.toString() ?? '').toUpperCase();
        final ip = item['ip']?.toString() ?? '';
        if (mac.isEmpty || ip.isEmpty) continue;
        final rawName = item['name']?.toString().trim() ?? '';
        final vendor = LanScannerService.lookupVendor(mac);
        final displayName = rawName.isNotEmpty ? rawName : '$vendor ($ip)';
        imported.add(NetworkDevice(
          id: 'rtr_${mac.replaceAll(':', '')}',
          name: displayName,
          vendor: vendor,
          ip: ip,
          mac: mac,
          category: _inferCategory(displayName),
          isOnline: true,
          isTrusted: true,
          lastSeen: now,
          source: 'router',
        ));
      }

      if (imported.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'لم نجد جدول أجهزة في هذه الصفحة. سجّل الدخول وانتقل لقائمة الأجهزة المتصلة (Connected Devices / DHCP / Associated Devices) ثم اضغط "جلب الأجهزة" مرة أخرى.',
              ),
              duration: Duration(seconds: 5),
            ),
          );
        }
      } else {
        await widget.state!.mergeImportedRouterDevices(imported);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'ممتاز! تم استيراد ${imported.length} جهاز بالـ MAC والاسم الحقيقي من الراوتر!',
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذّر قراءة الأجهزة من الصفحة: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  Future<void> _extractLineStatsFromPage() async {
    if (widget.state == null) return;
    setState(() => _extracting = true);

    const js = r"""
      (function() {
        var text = document.body ? document.body.innerText : '';
        var frames = document.querySelectorAll('iframe, frame');
        for (var f = 0; f < frames.length; f++) {
          try { if (frames[f].contentDocument && frames[f].contentDocument.body) text += '\n' + frames[f].contentDocument.body.innerText; } catch(e){}
        }
        function pick(re) {
          var m = text.match(re);
          return m ? parseFloat(m[1]) : null;
        }
        var data = {
          snrDown: pick(/SNR[^0-9\n]{0,30}(\d+(?:\.\d+)?)/i),
          attDown: pick(/Attenuation[^0-9\n]{0,30}(\d+(?:\.\d+)?)/i),
          syncDown: pick(/(?:Actual|Current)\s*(?:Data)?\s*Rate[^0-9\n]{0,30}(\d+(?:\.\d+)?)/i),
          maxDown: pick(/(?:Attainable|Max(?:imum)?)\s*(?:Data)?\s*Rate[^0-9\n]{0,30}(\d+(?:\.\d+)?)/i),
          crc: pick(/CRC[^0-9\n]{0,20}(\d+)/i),
        };
        return JSON.stringify(data);
      })();
    """;

    try {
      final raw = await _controller.runJavaScriptReturningResult(js);
      var str = raw.toString();
      if (str.startsWith('"') && str.endsWith('"')) {
        str = jsonDecode(str).toString();
      }
      final m = jsonDecode(str) as Map<String, dynamic>;
      final snr = (m['snrDown'] as num?)?.toDouble();
      final att = (m['attDown'] as num?)?.toDouble();
      var sync = (m['syncDown'] as num?)?.toDouble();
      var maxR = (m['maxDown'] as num?)?.toDouble();
      final crc = (m['crc'] as num?)?.toInt();

      if (snr == null && att == null && sync == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'افتح صفحة حالة الخط (DSL Info / WAN Info / xDSL Statistics) داخل الراوتر ثم اضغط "قراءة الخط".',
              ),
              duration: Duration(seconds: 4),
            ),
          );
        }
        return;
      }

      // Normalize Kbps -> Mbps if router reports Kbps (common on ZTE/Huawei e.g. 32400)
      if (sync != null && sync > 1000) sync = double.parse((sync / 1000).toStringAsFixed(1));
      if (maxR != null && maxR > 1000) maxR = double.parse((maxR / 1000).toStringAsFixed(1));

      final prev = widget.state!.lineStats;
      await widget.state!.updateLineStats(
        LineStats(
          modulation: prev.modulation,
          snrDownDb: snr ?? prev.snrDownDb,
          snrUpDb: prev.snrUpDb,
          attenuationDownDb: att ?? prev.attenuationDownDb,
          attenuationUpDb: prev.attenuationUpDb,
          syncDownMbps: sync ?? prev.syncDownMbps,
          syncUpMbps: prev.syncUpMbps,
          maxDownMbps: maxR ?? prev.maxDownMbps,
          maxUpMbps: prev.maxUpMbps,
          crcErrors: crc ?? prev.crcErrors,
          isSample: false,
          updatedAt: DateTime.now(),
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تم استيراد قراءات خط التليفون وتحديث التحليل في تبويب الأدوات!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذّر قراءة بيانات الخط: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _extracting = false);
    }
  }

  DeviceCategory _inferCategory(String name) {
    final l = name.toLowerCase();
    if (l.contains('tv') || l.contains('lg') || l.contains('samsung-tv') || l.contains('cast')) {
      return DeviceCategory.tv;
    }
    if (l.contains('desktop') || l.contains('pc') || l.contains('windows') || l.contains('intel')) {
      return DeviceCategory.pc;
    }
    if (l.contains('macbook') || l.contains('laptop')) return DeviceCategory.laptop;
    if (l.contains('ipad') || l.contains('tab')) return DeviceCategory.tablet;
    if (l.contains('ps4') || l.contains('ps5') || l.contains('xbox') || l.contains('playstation')) {
      return DeviceCategory.console;
    }
    if (l.contains('cam') || l.contains('esp') || l.contains('dvr') || l.contains('nvr')) {
      return DeviceCategory.iot;
    }
    return DeviceCategory.phone;
  }

  @override
  Widget build(BuildContext context) {
    final pending = widget.pendingDevice;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'راوتر ${widget.config.brand.shortLabel}',
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
            Text(
              _currentUrl,
              style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'تعبئة الدخول تلقائياً',
            onPressed: _tryAutoFillCredentials,
            icon: const Icon(Icons.auto_fix_high_rounded),
          ),
          IconButton(
            tooltip: _desktopMode ? 'وضع الهاتف' : 'وضع الكمبيوتر',
            onPressed: _toggleDesktopMode,
            icon: Icon(
              _desktopMode
                  ? Icons.smartphone_rounded
                  : Icons.desktop_windows_rounded,
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'copy_pass') {
                await Clipboard.setData(ClipboardData(text: widget.config.password));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تم نسخ كلمة مرور الراوتر')),
                  );
                }
              } else if (v == 'open_ext') {
                await launchUrl(
                  Uri.parse(_currentUrl),
                  mode: LaunchMode.externalApplication,
                );
              } else if (v == 'https') {
                final u = 'https://${widget.config.gatewayIp}';
                _controller.loadRequest(Uri.parse(u));
              } else if (v == 'http') {
                final u = 'http://${widget.config.gatewayIp}';
                _controller.loadRequest(Uri.parse(u));
              } else if (v == 'refresh') {
                _controller.reload();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'refresh', child: Text('تحديث الصفحة')),
              PopupMenuItem(value: 'copy_pass', child: Text('نسخ كلمة مرور الراوتر')),
              PopupMenuItem(value: 'http', child: Text('فتح عبر HTTP')),
              PopupMenuItem(value: 'https', child: Text('فتح عبر HTTPS')),
              PopupMenuItem(value: 'open_ext', child: Text('فتح في المتصفح الخارجي (Chrome)')),
            ],
          ),
        ],
        bottom: _progress < 1.0 && _loadError == null
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(value: _progress, minHeight: 3),
              )
            : null,
      ),
      body: Column(
        children: [
          // Guided Block / Unblock Banner
          if (pending != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              decoration: BoxDecoration(
                color: (widget.pendingBlock ? AppColors.red : AppColors.emerald)
                    .withValues(alpha: 0.14),
                border: Border(
                  bottom: BorderSide(
                    color: (widget.pendingBlock ? AppColors.red : AppColors.emerald)
                        .withValues(alpha: 0.4),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        widget.pendingBlock
                            ? Icons.block_rounded
                            : Icons.check_circle_rounded,
                        color: widget.pendingBlock
                            ? AppColors.red
                            : AppColors.emerald,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          widget.pendingBlock
                              ? 'تطبيق حظر: ${pending.name} (${pending.mac})'
                              : 'رفع الحظر عن: ${pending.name} (${pending.mac})',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'المسار: ${widget.config.brand.macFilterPathAr}',
                    style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: pending.mac));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('تم نسخ MAC: ${pending.mac}')),
                          );
                        },
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(0, 32),
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: const Text('نسخ MAC', style: TextStyle(fontSize: 11.5)),
                      ),
                      const SizedBox(width: 8),
                      if (widget.state != null)
                        FilledButton.icon(
                          onPressed: () async {
                            await widget.state!.confirmRouterBlockApplied(
                              pending.id,
                              widget.pendingBlock,
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('تم توثيق تطبيق الإجراء على الراوتر ✓'),
                                ),
                              );
                              Navigator.pop(context);
                            }
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: widget.pendingBlock
                                ? AppColors.red
                                : AppColors.emerald,
                            foregroundColor: widget.pendingBlock
                                ? Colors.white
                                : const Color(0xFF052E16),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            minimumSize: const Size(0, 32),
                          ),
                          icon: const Icon(Icons.verified_rounded, size: 15),
                          label: const Text(
                            'تم التطبيق على الراوتر',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),

          // Main WebView or Error View
          Expanded(
            child: _loadError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.wifi_off_rounded,
                              size: 56, color: AppColors.amber),
                          const SizedBox(height: 12),
                          Text(
                            _loadError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 13.5, height: 1.5),
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              FilledButton.icon(
                                onPressed: () {
                                  setState(() {
                                    _loadError = null;
                                    _triedAltScheme = false;
                                  });
                                  _controller.loadRequest(
                                    Uri.parse(widget.config.baseUrl),
                                  );
                                },
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('إعادة المحاولة'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => launchUrl(
                                  Uri.parse('http://${widget.config.gatewayIp}'),
                                  mode: LaunchMode.externalApplication,
                                ),
                                icon: const Icon(Icons.open_in_new_rounded),
                                label: const Text('فتح بـ Chrome'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                : WebViewWidget(controller: _controller),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            border: Border(top: BorderSide(color: AppColors.border(context))),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: () async {
                  if (await _controller.canGoBack()) {
                    await _controller.goBack();
                  }
                },
                icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                tooltip: 'رجوع',
              ),
              IconButton(
                onPressed: () async {
                  if (await _controller.canGoForward()) {
                    await _controller.goForward();
                  }
                },
                icon: const Icon(Icons.arrow_back_rounded, size: 20),
                tooltip: 'تقدم',
              ),
              if (widget.state != null) ...[
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _extracting ? null : _extractDevicesFromPage,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 36),
                    ),
                    icon: const Icon(Icons.devices_rounded, size: 16),
                    label: const Text('جلب الأجهزة', style: TextStyle(fontSize: 11.5)),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: _extracting ? null : _extractLineStatsFromPage,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 36),
                    ),
                    icon: const Icon(Icons.monitor_heart_rounded, size: 16),
                    label: const Text('قراءة الخط', style: TextStyle(fontSize: 11.5)),
                  ),
                ),
              ] else
                Expanded(
                  child: TextButton.icon(
                    onPressed: () =>
                        _controller.loadRequest(Uri.parse(widget.config.baseUrl)),
                    icon: const Icon(Icons.home_rounded, size: 18),
                    label: Text(widget.config.gatewayIp),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
