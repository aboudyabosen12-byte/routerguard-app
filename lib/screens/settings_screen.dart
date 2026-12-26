import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../services/router_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'router_webview_screen.dart';

class SettingsScreen extends StatefulWidget {
  final AppState state;

  const SettingsScreen({super.key, required this.state});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late TextEditingController _ipCtrl;
  late TextEditingController _userCtrl;
  late TextEditingController _passCtrl;
  bool _obscurePass = true;
  bool _probing = false;
  RouterProbeResult? _probeResult;

  @override
  void initState() {
    super.initState();
    final c = widget.state.routerConfig;
    _ipCtrl = TextEditingController(text: c.gatewayIp);
    _userCtrl = TextEditingController(text: c.username);
    _passCtrl = TextEditingController(text: c.password);
  }

  @override
  void dispose() {
    _ipCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveConfig({bool? liveMode, RouterBrand? brand, bool? https}) async {
    final c = widget.state.routerConfig.copyWith(
      liveMode: liveMode,
      brand: brand,
      useHttps: https,
      gatewayIp: _ipCtrl.text.trim().isEmpty ? '192.168.1.1' : _ipCtrl.text.trim(),
      username: _userCtrl.text.trim(),
      password: _passCtrl.text,
    );
    await widget.state.updateRouterConfig(c);
  }

  Future<void> _testConnection() async {
    await _saveConfig();
    setState(() {
      _probing = true;
      _probeResult = null;
    });
    final res = await RouterService.testConnection(widget.state.routerConfig);
    if (res.reachable) {
      await _saveConfig(
        https: res.effectiveUseHttps,
        brand: res.suggestedBrand ?? widget.state.routerConfig.brand,
      );
    }
    if (mounted) {
      setState(() {
        _probing = false;
        _probeResult = res;
      });
    }
  }

  Future<void> _autoDetectGateway() async {
    final info = await widget.state.refreshWifiInfo(updateGatewayIfDefault: true);
    if (info.gatewayIp != null && info.gatewayIp!.isNotEmpty) {
      _ipCtrl.text = info.gatewayIp!;
      await _saveConfig();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم اكتشاف بوابة الراوتر: ${info.gatewayIp}${info.ssid != null ? ' (${info.ssid})' : ''}',
            ),
          ),
        );
      }
      await _testConnection();
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تأكد من اتصالك بشبكة الواي فاي أولاً ثم أعد المحاولة.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final cfg = state.routerConfig;
    final secScore = state.securityScore;
    final secColor = secScore >= 80
        ? AppColors.emerald
        : secScore >= 55
            ? AppColors.amber
            : AppColors.red;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        const Text(
          'الراوتر والإعدادات',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),

        // Security Health Score Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: secColor.withValues(alpha: 0.11),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: secColor.withValues(alpha: 0.48)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.health_and_safety_rounded,
                      color: secColor, size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'مؤشر أمان الشبكة',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          secScore >= 80
                              ? 'حماية ممتازة'
                              : secScore >= 55
                                  ? 'متوسط — توجد توصيات لتحسين الأمان'
                                  : 'تحذير أمني — يُنصح بالإصلاح فوراً',
                          style: TextStyle(fontSize: 11.5, color: secColor),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '$secScore/100',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: secColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: secScore / 100.0,
                  minHeight: 6,
                  backgroundColor: AppColors.border(context),
                  valueColor: AlwaysStoppedAnimation<Color>(secColor),
                ),
              ),
              const SizedBox(height: 10),
              ...state.securityRecommendations.map(
                (tip) => Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '• $tip',
                    style: const TextStyle(fontSize: 11.5, height: 1.35),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Router Connection Card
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
                  const Icon(Icons.router_rounded, color: AppColors.cyan),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'إعدادات الاتصال بالراوتر',
                      style:
                          TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: (cfg.liveMode ? AppColors.emerald : AppColors.amber)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      cfg.liveMode ? 'فعلي LAN' : 'تجريبي',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: cfg.liveMode ? AppColors.emerald : AppColors.amber,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('تفعيل الوضع الفعلي (Live LAN)'),
                subtitle: Text(
                  cfg.liveMode
                      ? 'يتعامل مع راوترك والشبكة المحلية مباشرة'
                      : 'يعرض بيانات محاكاة كاملة لتجربة جميع المزايا',
                  style: const TextStyle(fontSize: 11.5),
                ),
                value: cfg.liveMode,
                onChanged: (v) => _saveConfig(liveMode: v),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<RouterBrand>(
                initialValue: cfg.brand,
                decoration: const InputDecoration(
                    labelText: 'نوع / موديل الراوتر'),
                items: RouterBrand.values
                    .map((b) => DropdownMenuItem(
                          value: b,
                          child: Text(b.labelAr, style: const TextStyle(fontSize: 13)),
                        ))
                    .toList(),
                onChanged: (b) {
                  if (b != null) _saveConfig(brand: b);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ipCtrl,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: 'عنوان الراوتر (Gateway IP)',
                  hintText: '192.168.1.1',
                  helperText: state.localWifiIp != null
                      ? 'IP هاتفك الحالي: ${state.localWifiIp}'
                      : null,
                  suffixIcon: IconButton(
                    tooltip: 'اكتشاف عنوان الراوتر تلقائياً',
                    onPressed: _probing ? null : _autoDetectGateway,
                    icon: const Icon(Icons.my_location_rounded,
                        color: AppColors.cyan),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _userCtrl,
                decoration: const InputDecoration(labelText: 'اسم المستخدم (Username)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _passCtrl,
                obscureText: _obscurePass,
                decoration: InputDecoration(
                  labelText: 'كلمة مرور الراوتر (Password)',
                  suffixIcon: IconButton(
                    onPressed: () =>
                        setState(() => _obscurePass = !_obscurePass),
                    icon: Icon(_obscurePass
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _probing ? null : _testConnection,
                      icon: _probing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.network_check_rounded, size: 18),
                      label: const Text('اختبار الاتصال'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        await _saveConfig();
                        if (context.mounted) {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => RouterWebViewScreen(
                                config: state.routerConfig,
                                state: state,
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                      label: const Text('فتح صفحة الراوتر'),
                    ),
                  ),
                ],
              ),
              if (_probeResult != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (_probeResult!.reachable
                            ? AppColors.emerald
                            : AppColors.red)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: (_probeResult!.reachable
                              ? AppColors.emerald
                              : AppColors.red)
                          .withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    _probeResult!.messageAr,
                    style: const TextStyle(fontSize: 12, height: 1.45),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Notifications & Background Monitor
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
              const Text(
                'الإشعارات والمراقبة الدائمة',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('شريط السرعة الدائم (بديل System Tray)'),
                subtitle: const Text(
                  'يعرض السرعة وعدد الأجهزة المتصلة في إشعارات أندرويد باستمرار',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: state.liveNotificationEnabled,
                onChanged: (v) =>
                    state.toggleNotificationPrefs(liveMonitor: v),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('تنبيه الأجهزة الغريبة فوراً'),
                subtitle: const Text(
                  'إشعار مع زرارين: السماح أو حظر فوراً',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: state.intruderAlertsEnabled,
                onChanged: (v) => state.toggleNotificationPrefs(intruders: v),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('تنبيهات استهلاك الباقة والكوتا'),
                subtitle: const Text(
                  'إشعار عند 80% و 95% وعند انتهاء كوتا أي جهاز',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: state.quotaAlertsEnabled,
                onChanged: (v) =>
                    state.toggleNotificationPrefs(quotaAlerts: v),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Appearance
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
              const Text(
                'المظهر (Dark / Light)',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: Icon(Icons.dark_mode_rounded, size: 17),
                      label: Text('ليلي'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: Icon(Icons.light_mode_rounded, size: 17),
                      label: Text('نهاري'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: Icon(Icons.brightness_auto_rounded, size: 17),
                      label: Text('تلقائي'),
                    ),
                  ],
                  selected: {state.themeMode},
                  onSelectionChanged: (s) => state.setThemeMode(s.first),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      final backup = state.exportBackupJson();
                      SharePlus.instance.share(
                        ShareParams(
                          text: backup,
                          subject: 'RouterGuard Pro v3.0 Backup JSON',
                        ),
                      );
                    },
                    icon: const Icon(Icons.backup_rounded, size: 18),
                    label: const Text('تصدير نسخة (JSON)'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final ctrl = TextEditingController();
                      showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('استعادة نسخة احتياطية'),
                          content: TextField(
                            controller: ctrl,
                            maxLines: 6,
                            decoration: const InputDecoration(
                              hintText: 'الصق محتوى ملف الـ JSON هنا...',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('إلغاء'),
                            ),
                            FilledButton(
                              onPressed: () async {
                                final ok = await state.importBackupJson(ctrl.text);
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(ok
                                          ? 'تم استعادة الإعدادات والأجهزة بنجاح ✓'
                                          : 'صيغة ملف الـ JSON غير صالحة.'),
                                    ),
                                  );
                                }
                              },
                              child: const Text('استعادة'),
                            ),
                          ],
                        ),
                      );
                    },
                    icon: const Icon(Icons.settings_backup_restore_rounded, size: 18),
                    label: const Text('استعادة (JSON)'),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      await state.resetDemoData();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('تم إعادة ضبط البيانات التجريبية')),
                        );
                      }
                    },
                    icon: const Icon(Icons.restore_rounded, size: 18),
                    label: const Text('استعادة الافتراضي'),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Developer Card (Abdo Hany)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xFF0F2942), Color(0xFF0C3B34)],
            ),
            border: Border.all(color: AppColors.emerald.withValues(alpha: 0.4)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.asset(
                      'assets/images/logo.png',
                      width: 54,
                      height: 54,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'المطور عبده هانى',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'راوتر جارد Pro • الإصدار 3.0.0',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                        Text(
                          '01003454792',
                          style: TextStyle(
                            color: AppColors.emerald,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () =>
                          launchUrl(Uri.parse('tel:01003454792')),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.cyan,
                        foregroundColor: const Color(0xFF082F49),
                      ),
                      icon: const Icon(Icons.phone_rounded, size: 18),
                      label: const Text('اتصال'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => launchUrl(
                        Uri.parse('https://wa.me/201003454792'),
                        mode: LaunchMode.externalApplication,
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.emerald,
                        foregroundColor: const Color(0xFF052E16),
                      ),
                      icon: const Icon(Icons.chat_rounded, size: 18),
                      label: const Text('واتساب'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
