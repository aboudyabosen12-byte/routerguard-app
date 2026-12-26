import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/models.dart';
import '../services/report_export_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

class GuestReportsScreen extends StatefulWidget {
  final AppState state;

  const GuestReportsScreen({super.key, required this.state});

  @override
  State<GuestReportsScreen> createState() => _GuestReportsScreenState();
}

class _GuestReportsScreenState extends State<GuestReportsScreen> {
  bool _obscurePass = true;
  bool _exporting = false;
  LogCategory? _logFilter;

  String _formatCountdown(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _exportPdf() async {
    setState(() => _exporting = true);
    try {
      final file = await ReportExportService.generatePdfReport(
        quota: widget.state.quota,
        devices: widget.state.devices,
        logs: widget.state.logs,
        lineStats: widget.state.lineStats,
      );
      await ReportExportService.shareFile(
        file,
        text: 'تقرير راوتر جارد الشهري (PDF) - المطور عبده هانى 01003454792',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذّر تصدير ملف PDF: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportCsv() async {
    setState(() => _exporting = true);
    try {
      final file = await ReportExportService.generateCsvReport(
        quota: widget.state.quota,
        devices: widget.state.devices,
        logs: widget.state.logs,
      );
      await ReportExportService.shareFile(
        file,
        text: 'تقرير راوتر جارد الشهري (Excel/CSV) - المطور عبده هانى 01003454792',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذّر تصدير ملف CSV: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final guest = state.guestWifi;
    final remaining = guest.remaining;
    final filteredLogs = _logFilter == null
        ? state.logs
        : state.logs.where((l) => l.category == _logFilter).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        const Text(
          'الضيوف والتقارير',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),

        // Profile Switcher (Normal / Work / Guest)
        Text(
          'نظام البروفايلات السريعة',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppColors.muted(context),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _profileCard(
              context,
              profile: NetworkProfile.normal,
              icon: Icons.home_rounded,
              color: AppColors.emerald,
            ),
            const SizedBox(width: 8),
            _profileCard(
              context,
              profile: NetworkProfile.work,
              icon: Icons.work_rounded,
              color: AppColors.cyan,
            ),
            const SizedBox(width: 8),
            _profileCard(
              context,
              profile: NetworkProfile.guest,
              icon: Icons.people_rounded,
              color: AppColors.violet,
            ),
          ],
        ),

        const SizedBox(height: 16),

        // Guest Wi-Fi QR Code Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: guest.enabled
                  ? AppColors.violet.withValues(alpha: 0.6)
                  : AppColors.border(context),
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.violet.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.qr_code_2_rounded,
                        color: AppColors.violet),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'شبكة الضيوف المؤقتة (QR)',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          guest.enabled && remaining != null
                              ? 'تغلق تلقائياً خلال ${_formatCountdown(remaining)}'
                              : 'مغلقة حالياً • جاهزة للاستوديو والضيوف',
                          style: TextStyle(
                            fontSize: 12,
                            color: guest.enabled
                                ? AppColors.violet
                                : AppColors.muted(context),
                            fontWeight: guest.enabled
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: guest.enabled,
                    activeTrackColor: AppColors.violet,
                    onChanged: (on) => state.updateGuestWifi(
                      guest.copyWith(enabled: on),
                      startTimer: on,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Always-crisp white QR box for instant phone camera scanning
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: QrImageView(
                  data: guest.qrPayload,
                  version: QrVersions.auto,
                  size: 168,
                  backgroundColor: Colors.white,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: Color(0xFF0F172A),
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                guest.ssid,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    _obscurePass ? '••••••••••' : guest.password,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.muted(context),
                    ),
                  ),
                  IconButton(
                    iconSize: 18,
                    onPressed: () =>
                        setState(() => _obscurePass = !_obscurePass),
                    icon: Icon(_obscurePass
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded),
                  ),
                  IconButton(
                    iconSize: 18,
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: guest.password));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('تم نسخ كلمة المرور')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [30, 60, 120, 240].map((mins) {
                  final sel = guest.durationMinutes == mins;
                  return ChoiceChip(
                    label: Text(mins < 60 ? '$mins د' : '${mins ~/ 60} س'),
                    selected: sel,
                    onSelected: (_) => state.updateGuestWifi(
                      guest.copyWith(durationMinutes: mins),
                      startTimer: guest.enabled,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _showEditGuestDialog(context),
                      icon: const Icon(Icons.edit_rounded, size: 17),
                      label: const Text('تعديل الشبكة'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789@#';
                        final rnd = Random();
                        final pass = List.generate(
                          10,
                          (_) => chars[rnd.nextInt(chars.length)],
                        ).join();
                        state.updateGuestWifi(guest.copyWith(password: pass));
                      },
                      icon: const Icon(Icons.autorenew_rounded, size: 17),
                      label: const Text('باسورد عشوائي'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        // Export Reports Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'تصدير التقارير الشهرية',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'صدّر استهلاك الأجهزة، الباقة، كفاءة الخط، وسجل الأحداث كملف جاهز للطباعة أو Excel.',
                style:
                    TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _exporting ? null : _exportPdf,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.red,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: const Text('تصدير PDF'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _exporting ? null : _exportCsv,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.emerald,
                        foregroundColor: const Color(0xFF052E16),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: const Icon(Icons.table_chart_rounded, size: 18),
                      label: const Text('Excel / CSV'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        // Logs Header
        Row(
          children: [
            const Expanded(
              child: Text(
                'سجل الأحداث والنشاط',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            if (state.logs.isNotEmpty)
              TextButton.icon(
                onPressed: () => state.clearLogs(),
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: const Text('مسح السجل'),
              ),
          ],
        ),
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(
                  label: const Text('الكل'),
                  selected: _logFilter == null,
                  onSelected: (_) => setState(() => _logFilter = null),
                ),
              ),
              ...LogCategory.values.map((cat) => Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(
                      label: Text(cat.labelAr),
                      selected: _logFilter == cat,
                      onSelected: (_) => setState(() => _logFilter = cat),
                    ),
                  )),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (filteredLogs.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                'لا توجد أحداث في هذا التصنيف',
                style: TextStyle(color: AppColors.muted(context)),
              ),
            ),
          )
        else
          ...filteredLogs.take(40).map((log) {
            final color = _logColor(log.category);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cardBg(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border(context)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(top: 6),
                    decoration:
                        BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                log.title,
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text(
                              DateFormat('HH:mm').format(log.timestamp),
                              style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.muted(context)),
                            ),
                          ],
                        ),
                        if (log.details.isNotEmpty)
                          Text(
                            log.details,
                            style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.muted(context)),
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

  Widget _profileCard(
    BuildContext context, {
    required NetworkProfile profile,
    required IconData icon,
    required Color color,
  }) {
    final active = widget.state.activeProfile == profile;
    return Expanded(
      child: InkWell(
        onTap: () => widget.state.applyProfile(profile),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            color: active
                ? color.withValues(alpha: 0.16)
                : AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active ? color : AppColors.border(context),
              width: active ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: active ? color : AppColors.muted(context)),
              const SizedBox(height: 5),
              Text(
                profile == NetworkProfile.normal
                    ? 'عادي'
                    : profile == NetworkProfile.work
                        ? 'شغل واستوديو'
                        : 'ضيوف',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: active ? color : AppColors.textPrimary(context),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _logColor(LogCategory cat) {
    switch (cat) {
      case LogCategory.security:
        return AppColors.red;
      case LogCategory.quota:
        return AppColors.amber;
      case LogCategory.guest:
        return AppColors.violet;
      case LogCategory.schedule:
        return AppColors.blue;
      case LogCategory.speed:
        return AppColors.cyan;
      default:
        return AppColors.emerald;
    }
  }

  void _showEditGuestDialog(BuildContext context) {
    final ssidCtrl = TextEditingController(text: widget.state.guestWifi.ssid);
    final passCtrl =
        TextEditingController(text: widget.state.guestWifi.password);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل شبكة الضيوف'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ssidCtrl,
              decoration: const InputDecoration(labelText: 'اسم الشبكة (SSID)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: passCtrl,
              decoration: const InputDecoration(labelText: 'كلمة المرور'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () {
              widget.state.updateGuestWifi(
                widget.state.guestWifi.copyWith(
                  ssid: ssidCtrl.text.trim().isEmpty
                      ? 'Guest-WiFi'
                      : ssidCtrl.text.trim(),
                  password: passCtrl.text.trim(),
                ),
              );
              Navigator.pop(ctx);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }
}
