import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../services/network_diag_service.dart';
import '../services/speed_test_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/charts.dart';
import 'router_webview_screen.dart';

class ToolsScreen extends StatefulWidget {
  final AppState state;

  const ToolsScreen({super.key, required this.state});

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  int _section = 0; // 0 = Radar, 1 = Speed Test, 2 = Line Stats, 3 = Ping & DNS
  bool _testingSpeed = false;
  bool _cancelled = false;
  SpeedTestProgress _progress =
      const SpeedTestProgress(phase: SpeedTestPhase.idle);
  String? _speedError;

  // Ping Monitor state
  final TextEditingController _pingHostCtrl =
      TextEditingController(text: '1.1.1.1');
  bool _pingRunning = false;
  Timer? _pingTimer;
  List<PingSample> _pingSamples = [];
  int _pingSeq = 0;

  // DNS Benchmark state
  bool _benchRunning = false;
  List<DnsBenchmarkResult> _dnsResults = [];

  @override
  void dispose() {
    _cancelled = true;
    _pingTimer?.cancel();
    _pingHostCtrl.dispose();
    super.dispose();
  }

  void _togglePing() {
    if (_pingRunning) {
      _pingTimer?.cancel();
      setState(() => _pingRunning = false);
      return;
    }
    final host = _pingHostCtrl.text.trim();
    if (host.isEmpty) return;

    setState(() {
      _pingRunning = true;
      _pingSamples = [];
      _pingSeq = 0;
    });

    Future<void> probeOnce() async {
      if (!_pingRunning || !mounted) return;
      _pingSeq++;
      final ms = await NetworkDiagService.measureHostLatencyMs(host);
      if (!_pingRunning || !mounted) return;
      setState(() {
        _pingSamples.add(PingSample(
          seq: _pingSeq,
          latencyMs: ms,
          time: DateTime.now(),
        ));
        if (_pingSamples.length > 24) _pingSamples.removeAt(0);
      });
    }

    probeOnce();
    _pingTimer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      probeOnce();
    });
  }

  Future<void> _runDnsBenchmark() async {
    setState(() {
      _benchRunning = true;
      _dnsResults = [];
    });
    final res = await NetworkDiagService.benchmarkDns();
    if (mounted) {
      setState(() {
        _benchRunning = false;
        _dnsResults = res;
      });
    }
  }

  Future<void> _startSpeedTest({required bool real}) async {
    setState(() {
      _testingSpeed = true;
      _cancelled = false;
      _speedError = null;
      _progress = const SpeedTestProgress(phase: SpeedTestPhase.ping);
    });

    try {
      final result = real
          ? await SpeedTestService.runRealTest(
              onProgress: (p) {
                if (mounted) setState(() => _progress = p);
              },
              isCancelled: () => _cancelled,
            )
          : await SpeedTestService.runSimulatedTest(
              onProgress: (p) {
                if (mounted) setState(() => _progress = p);
              },
              isCancelled: () => _cancelled,
            );

      await widget.state.addSpeedTestResult(result);
    } catch (e) {
      if (mounted && !_cancelled) {
        setState(() {
          _progress = const SpeedTestProgress(phase: SpeedTestPhase.error);
          _speedError =
              'تعذّر إجراء الفحص الفعلي (${e.runtimeType}). تأكد من اتصال الإنترنت أو جرّب الفحص التجريبي.';
        });
      }
    } finally {
      if (mounted) setState(() => _testingSpeed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        const Text(
          'أدوات الشبكة والتشخيص',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 0,
                icon: Icon(Icons.show_chart_rounded, size: 16),
                label: Text('الرادار'),
              ),
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.speed_rounded, size: 16),
                label: Text('السرعة'),
              ),
              ButtonSegment(
                value: 2,
                icon: Icon(Icons.monitor_heart_rounded, size: 16),
                label: Text('الخط'),
              ),
              ButtonSegment(
                value: 3,
                icon: Icon(Icons.dns_rounded, size: 16),
                label: Text('Ping / DNS'),
              ),
            ],
            selected: {_section},
            onSelectionChanged: (s) => setState(() => _section = s.first),
          ),
        ),
        const SizedBox(height: 16),
        if (_section == 0) _buildRadar(context),
        if (_section == 1) _buildSpeedTest(context),
        if (_section == 2) _buildLineStats(context),
        if (_section == 3) _buildPingDns(context),
      ],
    );
  }

  Widget _buildRadar(BuildContext context) {
    final state = widget.state;
    final ranked = state.devices
        .where((d) => d.isOnline && !d.isBlocked)
        .toList()
      ..sort((a, b) => b.totalMbps.compareTo(a.totalMbps));
    final total = state.totalDownMbps + state.totalUpMbps;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'مراقبة السرعة لحظة بلحظة',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '↓ ${(state.routerConfig.liveMode ? state.phoneDownMbps : state.totalDownMbps).toStringAsFixed(1)}  ↑ ${(state.routerConfig.liveMode ? state.phoneUpMbps : state.totalUpMbps).toStringAsFixed(1)} Mbps',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.cyan,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                state.routerConfig.liveMode
                    ? 'في الوضع الفعلي يعرض هذا الرسم القراءات المتاحة من الراوتر (إن دعمها الموديل).'
                    : 'يعمل حالياً ببيانات محاكاة حية — فعّل الوضع الفعلي من الإعدادات للربط.',
                style: TextStyle(fontSize: 11.5, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              LiveBandwidthChart(samples: state.history, height: 185),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _legendDot('تحميل (Download)', AppColors.cyan),
                  const SizedBox(width: 18),
                  _legendDot('رفع (Upload)', AppColors.violet),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'أكثر الأجهزة سحباً الآن',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        ...ranked.map((d) {
          final share =
              total <= 0.01 ? 0.0 : (d.totalMbps / total).clamp(0.0, 1.0);
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.cardBg(context),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border(context)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Icon(d.category.icon,
                        size: 20,
                        color: share > 0.35 ? AppColors.amber : AppColors.cyan),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        d.name,
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${d.totalMbps.toStringAsFixed(1)} Mbps (${(share * 100).toStringAsFixed(0)}%)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: share > 0.35 ? AppColors.amber : AppColors.cyan,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: share,
                    minHeight: 6,
                    backgroundColor: AppColors.border(context),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      share > 0.35 ? AppColors.amber : AppColors.cyan,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildSpeedTest(BuildContext context) {
    String phaseLabel;
    Color accent;
    switch (_progress.phase) {
      case SpeedTestPhase.idle:
        phaseLabel = 'جاهز للقياس';
        accent = AppColors.emerald;
        break;
      case SpeedTestPhase.ping:
        phaseLabel = 'جاري قياس الاستجابة (Ping)...';
        accent = AppColors.amber;
        break;
      case SpeedTestPhase.download:
        phaseLabel = 'جاري قياس التحميل...';
        accent = AppColors.cyan;
        break;
      case SpeedTestPhase.upload:
        phaseLabel = 'جاري قياس الرفع...';
        accent = AppColors.violet;
        break;
      case SpeedTestPhase.done:
        phaseLabel = 'تم الفحص بنجاح';
        accent = AppColors.emerald;
        break;
      case SpeedTestPhase.error:
        phaseLabel = 'حدث خطأ';
        accent = AppColors.red;
        break;
    }

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            children: [
              SpeedometerGauge(
                mbps: _progress.phase == SpeedTestPhase.done
                    ? _progress.downloadMbps
                    : _progress.currentMbps,
                maxMbps: 100,
                phaseLabel: phaseLabel,
                accentColor: accent,
              ),
              if (_testingSpeed) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: _progress.progress,
                    minHeight: 5,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _speedStat(
                      'التحميل',
                      '${_progress.downloadMbps.toStringAsFixed(1)} Mbps',
                      AppColors.cyan,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _speedStat(
                      'الرفع',
                      '${_progress.uploadMbps.toStringAsFixed(1)} Mbps',
                      AppColors.violet,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _speedStat(
                      'Ping',
                      '${_progress.pingMs} ms',
                      AppColors.amber,
                    ),
                  ),
                ],
              ),
              if (_speedError != null) ...[
                const SizedBox(height: 12),
                Text(
                  _speedError!,
                  style: const TextStyle(color: AppColors.red, fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _testingSpeed
                          ? null
                          : () => _startSpeedTest(real: true),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('فحص حقيقي الآن'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _testingSpeed
                        ? null
                        : () => _startSpeedTest(real: false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          vertical: 13, horizontal: 14),
                    ),
                    child: const Text('تجريبي'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Align(
          alignment: Alignment.centerRight,
          child: Text(
            'سجل السرعات السابقة',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 10),
        if (widget.state.speedHistory.isEmpty)
          Text(
            'لا توجد قياسات محفوظة بعد',
            style: TextStyle(color: AppColors.muted(context)),
          )
        else
          ...widget.state.speedHistory.map((s) {
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.cardBg(context),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: (s.qualityAr == 'ممتاز'
                              ? AppColors.emerald
                              : s.qualityAr == 'جيد'
                                  ? AppColors.amber
                                  : AppColors.red)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      s.qualityAr,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: s.qualityAr == 'ممتاز'
                            ? AppColors.emerald
                            : s.qualityAr == 'جيد'
                                ? AppColors.amber
                                : AppColors.red,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '↓ ${s.downloadMbps}  •  ↑ ${s.uploadMbps} Mbps  •  Ping ${s.pingMs} ms',
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '${DateFormat('yyyy/MM/dd HH:mm').format(s.timestamp)} • ${s.serverName}',
                          style: TextStyle(
                              fontSize: 11, color: AppColors.muted(context)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildLineStats(BuildContext context) {
    final ls = widget.state.lineStats;
    final overallGood = ls.snrScore >= 2 && ls.attenuationScore >= 2;
    final overallColor = overallGood
        ? AppColors.emerald
        : ls.snrScore >= 1
            ? AppColors.amber
            : AppColors.red;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: overallColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: overallColor.withValues(alpha: 0.5)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                overallGood
                    ? Icons.check_circle_rounded
                    : Icons.warning_amber_rounded,
                color: overallColor,
                size: 28,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          overallGood ? 'كفاءة الخط ممتازة' : 'الخط يحتاج فحص',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: overallColor,
                          ),
                        ),
                        const Spacer(),
                        if (ls.isSample)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.amber.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              'قراءة تجريبية',
                              style: TextStyle(
                                fontSize: 10,
                                color: AppColors.amber,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      ls.overallDiagnosisAr,
                      style: const TextStyle(fontSize: 12.5, height: 1.45),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _lineMetricCard(
          context,
          title: 'ثبات الخط (SNR Margin)',
          value: '↓ ${ls.snrDownDb} dB   |   ↑ ${ls.snrUpDb} dB',
          badge: ls.snrRatingAr,
          color: ls.snrScore >= 2
              ? AppColors.emerald
              : ls.snrScore == 1
                  ? AppColors.amber
                  : AppColors.red,
          hint: 'فوق 10 dB ممتاز وثابت • أقل من 6 dB يسبب تقطيع متكرر.',
        ),
        const SizedBox(height: 10),
        _lineMetricCard(
          context,
          title: 'جودة السلك والمسافة (Attenuation)',
          value: '↓ ${ls.attenuationDownDb} dB   |   ↑ ${ls.attenuationUpDb} dB',
          badge: ls.attenuationRatingAr,
          color: ls.attenuationScore >= 2
              ? AppColors.cyan
              : ls.attenuationScore == 1
                  ? AppColors.amber
                  : AppColors.red,
          hint: 'كلما قل الرقم كلما كان الخط أنظف وأقرب للسنترال.',
        ),
        const SizedBox(height: 10),
        _lineMetricCard(
          context,
          title: 'السرعة الحالية مقابل أقصى سرعة يتحملها الخط',
          value:
              'الحالية: ${ls.syncDownMbps} Mbps   |   الأقصى: ${ls.maxDownMbps} Mbps',
          badge: ls.modulation,
          color: AppColors.violet,
          hint:
              'أقصى سرعة رفع: ${ls.maxUpMbps} Mbps • أخطاء CRC: ${ls.crcErrors}',
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => RouterWebViewScreen(
                  config: widget.state.routerConfig,
                  state: widget.state,
                ),
              ),
            ),
            icon: const Icon(Icons.router_rounded, size: 19),
            label: const Text('سحب قراءات الخط تلقائياً من صفحة الراوتر'),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _showEditLineStatsDialog(context),
                icon: const Icon(Icons.edit_note_rounded, size: 19),
                label: const Text('إدخال قراءات الراوتر'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => _showIspTicketSheet(context),
                icon: const Icon(Icons.support_agent_rounded, size: 19),
                label: const Text('شكوى فنية جاهزة'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPingDns(BuildContext context) {
    final valid = _pingSamples.where((s) => s.ok).map((s) => s.latencyMs!).toList();
    final lossCount = _pingSamples.where((s) => !s.ok).length;
    final lossPct = _pingSamples.isEmpty
        ? 0.0
        : (lossCount / _pingSamples.length) * 100.0;
    final avgMs = valid.isEmpty
        ? 0
        : (valid.reduce((a, b) => a + b) / valid.length).round();
    final minMs = valid.isEmpty ? 0 : valid.reduce(math.min);
    final maxMs = valid.isEmpty ? 0 : valid.reduce(math.max);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Live Ping Monitor Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.network_ping_rounded,
                      color: AppColors.cyan, size: 20),
                  SizedBox(width: 8),
                  Text(
                    'مراقبة الـ Ping وفقدان الباكيت (Packet Loss)',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [
                  ('Cloudflare', '1.1.1.1'),
                  ('Google', '8.8.8.8'),
                  ('الراوتر', widget.state.routerConfig.gatewayIp),
                ].map((pair) {
                  return ActionChip(
                    label: Text('${pair.$1} (${pair.$2})',
                        style: const TextStyle(fontSize: 11)),
                    onPressed: () {
                      _pingHostCtrl.text = pair.$2;
                      if (_pingRunning) _togglePing();
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pingHostCtrl,
                      decoration: const InputDecoration(
                        labelText: 'الهدف (IP أو دومين)',
                        hintText: '1.1.1.1',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _togglePing,
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          _pingRunning ? AppColors.red : AppColors.emerald,
                      foregroundColor:
                          _pingRunning ? Colors.white : const Color(0xFF052E16),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 14),
                    ),
                    icon: Icon(_pingRunning
                        ? Icons.stop_rounded
                        : Icons.play_arrow_rounded),
                    label: Text(_pingRunning ? 'إيقاف' : 'بدء'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              PingSparklineChart(
                latenciesMs: _pingSamples.map((e) => e.latencyMs).toList(),
                height: 88,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                      child: _speedStat('المتوسط', '$avgMs ms', AppColors.cyan)),
                  const SizedBox(width: 6),
                  Expanded(
                      child: _speedStat('أقل / أعلى', '$minMs/$maxMs', AppColors.emerald)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _speedStat(
                      'Loss',
                      '${lossPct.toStringAsFixed(0)}%',
                      lossPct > 0 ? AppColors.red : AppColors.emerald,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // DNS Benchmark Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.dns_rounded,
                      color: AppColors.violet, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'أفضل DNS لخطك (مقارنة السرعة)',
                      style: TextStyle(
                          fontSize: 14.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _benchRunning ? null : _runDnsBenchmark,
                    icon: _benchRunning
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.bolt_rounded, size: 17),
                    label: const Text('قياس الكل'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'يقيس زمن الاستجابة الحقيقي لأشهر سيرفرات الـ DNS لاختيار الأسرع للألعاب أو حجب الإعلانات.',
                style:
                    TextStyle(fontSize: 11.5, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              if (_dnsResults.isEmpty)
                ...NetworkDiagService.dnsPresets.map(
                  (p) => _dnsRow(context, p, null, false),
                )
              else
                ..._dnsResults.asMap().entries.map((entry) {
                  final isBest = entry.key == 0 && entry.value.reachable;
                  return _dnsRow(
                    context,
                    entry.value.preset,
                    entry.value.latencyMs,
                    isBest,
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _dnsRow(
    BuildContext context,
    DnsPreset preset,
    int? ms,
    bool isBest,
  ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isBest
            ? AppColors.emerald.withValues(alpha: 0.12)
            : AppColors.cardHighBg(context),
        borderRadius: BorderRadius.circular(14),
        border: isBest
            ? Border.all(color: AppColors.emerald.withValues(alpha: 0.5))
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      preset.nameAr,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                    if (isBest) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.emerald,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'الأسرع',
                          style: TextStyle(
                            color: Color(0xFF052E16),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  '${preset.primary} / ${preset.secondary} • ${preset.tag}',
                  style: TextStyle(
                      fontSize: 11, color: AppColors.muted(context)),
                ),
              ],
            ),
          ),
          if (ms != null)
            Text(
              '$ms ms',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ms < 50 ? AppColors.emerald : AppColors.amber,
              ),
            ),
          IconButton(
            iconSize: 18,
            tooltip: 'نسخ DNS',
            onPressed: () {
              Clipboard.setData(
                ClipboardData(text: '${preset.primary}\n${preset.secondary}'),
              );
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('تم نسخ DNS: ${preset.primary}')),
              );
            },
            icon: const Icon(Icons.copy_rounded),
          ),
        ],
      ),
    );
  }

  void _showIspTicketSheet(BuildContext context) {
    final ls = widget.state.lineStats;
    final latestSpeed = widget.state.speedHistory.isEmpty
        ? null
        : widget.state.speedHistory.first;
    final ticket = NetworkDiagService.buildIspComplaintTicket(
      snrDown: '${ls.snrDownDb}',
      snrUp: '${ls.snrUpDb}',
      attDown: '${ls.attenuationDownDb}',
      attUp: '${ls.attenuationUpDb}',
      syncDown: '${ls.syncDownMbps}',
      maxDown: '${ls.maxDownMbps}',
      crcErrors: '${ls.crcErrors}',
      modulation: ls.modulation,
      latestSpeedSummary: latestSpeed == null
          ? null
          : 'تحميل ${latestSpeed.downloadMbps} Mbps / رفع ${latestSpeed.uploadMbps} Mbps / Ping ${latestSpeed.pingMs} ms',
    );

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'رسالة شكوى فنية جاهزة للدعم الفني',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cardHighBg(context),
                borderRadius: BorderRadius.circular(14),
              ),
              child: SelectableText(
                ticket,
                style: const TextStyle(fontSize: 12, height: 1.5),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: ticket));
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                            content: Text('تم نسخ رسالة الشكوى الفنية!')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('نسخ الرسالة'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      SharePlus.instance.share(ShareParams(text: ticket));
                    },
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('مشاركة للدعم'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _lineMetricCard(
    BuildContext context, {
    required String title,
    required String value,
    required String badge,
    required Color color,
    required String hint,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardBg(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            style: TextStyle(fontSize: 11.5, color: AppColors.muted(context)),
          ),
        ],
      ),
    );
  }

  void _showEditLineStatsDialog(BuildContext context) {
    final ls = widget.state.lineStats;
    final snrDown = TextEditingController(text: '${ls.snrDownDb}');
    final attDown = TextEditingController(text: '${ls.attenuationDownDb}');
    final syncDown = TextEditingController(text: '${ls.syncDownMbps}');
    final maxDown = TextEditingController(text: '${ls.maxDownMbps}');
    final crc = TextEditingController(text: '${ls.crcErrors}');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('أدخل قراءات الراوتر'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: snrDown,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration:
                    const InputDecoration(labelText: 'SNR Margin Down (dB)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: attDown,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Line Attenuation Down (dB)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: syncDown,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'السرعة الحالية Sync (Mbps)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: maxDown,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'أقصى سرعة Max Rate (Mbps)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: crc,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'أخطاء CRC'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              widget.state.updateLineStats(
                LineStats(
                  modulation: ls.modulation,
                  snrDownDb: double.tryParse(snrDown.text) ?? ls.snrDownDb,
                  snrUpDb: ls.snrUpDb,
                  attenuationDownDb:
                      double.tryParse(attDown.text) ?? ls.attenuationDownDb,
                  attenuationUpDb: ls.attenuationUpDb,
                  syncDownMbps:
                      double.tryParse(syncDown.text) ?? ls.syncDownMbps,
                  syncUpMbps: ls.syncUpMbps,
                  maxDownMbps: double.tryParse(maxDown.text) ?? ls.maxDownMbps,
                  maxUpMbps: ls.maxUpMbps,
                  crcErrors: int.tryParse(crc.text) ?? ls.crcErrors,
                  isSample: false,
                  updatedAt: DateTime.now(),
                ),
              );
              Navigator.pop(ctx);
            },
            child: const Text('تحليل'),
          ),
        ],
      ),
    );
  }

  Widget _speedStat(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
          ),
        ],
      ),
    );
  }

  Widget _legendDot(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(fontSize: 11.5, color: AppColors.muted(context)),
        ),
      ],
    );
  }
}
