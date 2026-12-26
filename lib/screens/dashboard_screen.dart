import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/charts.dart';
import 'router_webview_screen.dart';

class DashboardScreen extends StatelessWidget {
  final AppState state;
  final void Function(int tabIndex) onSwitchTab;

  const DashboardScreen({
    super.key,
    required this.state,
    required this.onSwitchTab,
  });

  @override
  Widget build(BuildContext context) {
    final quota = state.quota;
    final ratio = quota.usedRatio;
    final qColor = AppColors.quotaColor(ratio);
    final top = state.topConsumer;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        // Top Header
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                'assets/images/logo.png',
                width: 42,
                height: 42,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'راوتر جارد',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                  InkWell(
                    onTap: () => onSwitchTab(4),
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: state.routerConfig.liveMode
                                  ? AppColors.emerald
                                  : AppColors.amber,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            state.routerConfig.liveMode
                                ? 'متصل فعلياً • ${state.routerConfig.gatewayIp}'
                                : 'الوضع التجريبي الذكي (اضغط للربط)',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.muted(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Intruder Alert Bell
            Stack(
              clipBehavior: Clip.none,
              children: [
                IconButton.filledTonal(
                  onPressed: () => onSwitchTab(1),
                  icon: const Icon(Icons.notifications_rounded, size: 21),
                  tooltip: 'التنبيهات',
                ),
                if (state.intruders.isNotEmpty)
                  Positioned(
                    top: 4,
                    left: 4,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: AppColors.red,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${state.intruders.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          height: 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 4),
            IconButton.filledTonal(
              onPressed: () => state.setThemeMode(
                isDark ? ThemeMode.light : ThemeMode.dark,
              ),
              icon: Icon(
                isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                size: 20,
              ),
              tooltip: 'تبديل الوضع الليلي/النهاري',
            ),
          ],
        ),

        const SizedBox(height: 14),

        // Live Wi-Fi Connection Status Card (real native Android LinkProperties)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: state.wifiInfo.isWifi
                  ? AppColors.emerald.withValues(alpha: 0.35)
                  : AppColors.amber.withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            children: [
              Icon(
                state.wifiInfo.isWifi
                    ? Icons.wifi_rounded
                    : Icons.wifi_off_rounded,
                color: state.wifiInfo.isWifi ? AppColors.emerald : AppColors.amber,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.wifiInfo.isWifi
                          ? '${state.wifiInfo.ssid ?? 'شبكة واي فاي متصلة'} • ${state.wifiInfo.bandLabel}${state.wifiInfo.linkSpeedMbps != null ? ' (${state.wifiInfo.linkSpeedMbps} Mbps)' : ''}'
                          : 'غير متصل بشبكة واي فاي محلية',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      state.wifiInfo.isWifi
                          ? 'البوابة: ${state.routerConfig.gatewayIp} • هاتفك: ${state.wifiInfo.localIp ?? '-'}'
                              '${state.wifiInfo.rssiDbm != null ? ' • إشارة: ${state.wifiInfo.rssiDbm} dBm' : ''}'
                          : 'اتصل بالواي فاي للتحكم في الراوتر واكتشاف الأجهزة',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.muted(context),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => state.refreshWifiInfo(updateGatewayIfDefault: true),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                tooltip: 'تحديث بيانات الواي فاي',
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Intruder Alert Strip
        if (state.intruders.isNotEmpty) ...[
          _IntruderStrip(
            device: state.intruders.first,
            extraCount: state.intruders.length - 1,
            onAllow: () => state.allowIntruder(state.intruders.first.id),
            onBlock: () async {
              final dev = state.intruders.first;
              final res = await state.setDeviceBlocked(
                dev.id,
                true,
                reason: 'حظر فوري من تنبيه الأجهزة الغريبة',
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(res.messageAr)));
                if (state.routerConfig.liveMode && !res.appliedOnRouter) {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => RouterWebViewScreen(
                        config: state.routerConfig,
                        state: state,
                        pendingDevice: dev,
                        pendingBlock: true,
                      ),
                    ),
                  );
                }
              }
            },
          ),
          const SizedBox(height: 14),
        ],

        // Hero Data Plan Tracker Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border(context)),
            gradient: isDark
                ? LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [
                      AppColors.darkCard,
                      qColor.withValues(alpha: 0.08),
                    ],
                  )
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.data_usage_rounded,
                                size: 17, color: qColor),
                            const SizedBox(width: 6),
                            Text(
                              'عداد الباقة الشهرية',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.muted(context),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          quota.planName,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _QuotaMetricRow(
                          label: 'المستهلك',
                          value: '${quota.usedGb.toStringAsFixed(1)} جيجا',
                          color: qColor,
                        ),
                        const SizedBox(height: 5),
                        _QuotaMetricRow(
                          label: 'المتبقي',
                          value:
                              '${quota.remainingGb.toStringAsFixed(1)} / ${quota.totalGb.toStringAsFixed(0)} جيجا',
                          color: AppColors.textPrimary(context),
                        ),
                        const SizedBox(height: 5),
                        _QuotaMetricRow(
                          label: 'التجديد خلال',
                          value: '${quota.daysUntilRenewal} يوم',
                          color: AppColors.cyan,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  QuotaRadialGauge(
                    ratio: ratio,
                    centerValue: '${(ratio * 100).toStringAsFixed(0)}%',
                    centerLabel: 'مستهلك',
                    size: 118,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Progress Bar (Green -> Amber -> Red)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 8,
                  backgroundColor: AppColors.border(context),
                  valueColor: AlwaysStoppedAnimation<Color>(qColor),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: qColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.bolt_rounded, color: qColor, size: 18),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'المسموح يومياً لتكفي لآخر الشهر: ${quota.dailyAllowanceGb.toStringAsFixed(2)} جيجا',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: qColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    onPressed: () => _showEditQuotaDialog(context),
                    icon: const Icon(Icons.edit_rounded, size: 19),
                    tooltip: 'تعديل الباقة',
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Lockdown Mode Banner
        AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: state.lockdownMode
                ? AppColors.red.withValues(alpha: isDark ? 0.16 : 0.10)
                : AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: state.lockdownMode
                  ? AppColors.red.withValues(alpha: 0.65)
                  : AppColors.border(context),
              width: state.lockdownMode ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: (state.lockdownMode ? AppColors.red : AppColors.emerald)
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  state.lockdownMode
                      ? Icons.gpp_maybe_rounded
                      : Icons.shield_rounded,
                  color: state.lockdownMode ? AppColors.red : AppColors.emerald,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.lockdownMode
                          ? 'وضع الحماية مُفعّل الآن!'
                          : 'وضع الحماية القصوى (Lockdown)',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: state.lockdownMode
                            ? AppColors.red
                            : AppColors.textPrimary(context),
                      ),
                    ),
                    Text(
                      state.lockdownMode
                          ? 'الأجهزة المهمة فقط (${state.importantCount}) شغالة حالياً'
                          : 'زرار واحد يقفل النت على كل الأجهزة ما عدا المهمة',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: state.lockdownMode,
                activeThumbColor: Colors.white,
                activeTrackColor: AppColors.red,
                onChanged: (v) async {
                  await state.toggleLockdownMode(v);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(v
                            ? 'تم تفعيل وضع الحماية القصوى وإيقاف الأجهزة غير المهمة.'
                            : 'تم إيقاف وضع الحماية وإعادة الأجهزة.'),
                      ),
                    );
                  }
                },
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Quick Stats Grid
        Row(
          children: [
            Expanded(
              child: _MiniStatCard(
                label: 'متصل',
                value: '${state.onlineCount}',
                icon: Icons.wifi_rounded,
                color: AppColors.emerald,
                onTap: () => onSwitchTab(1),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MiniStatCard(
                label: 'محظور',
                value: '${state.blockedCount}',
                icon: Icons.block_rounded,
                color: AppColors.red,
                onTap: () => onSwitchTab(1),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MiniStatCard(
                label: 'غريب',
                value: '${state.intruders.length}',
                icon: Icons.warning_amber_rounded,
                color: AppColors.amber,
                onTap: () => onSwitchTab(1),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MiniStatCard(
                label: 'الخط',
                value: state.lineStats.snrScore >= 2 ? 'ممتاز' : 'ضعيف',
                icon: Icons.monitor_heart_rounded,
                color: state.lineStats.snrScore >= 2
                    ? AppColors.cyan
                    : AppColors.amber,
                onTap: () => onSwitchTab(2),
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // Live Bandwidth Radar Card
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
                  const Icon(Icons.show_chart_rounded,
                      color: AppColors.cyan, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'رادار الاستهلاك الحي',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  _SpeedPill(
                    label:
                        '↓ ${(state.routerConfig.liveMode ? state.phoneDownMbps : state.totalDownMbps).toStringAsFixed(1)}',
                    color: AppColors.cyan,
                  ),
                  const SizedBox(width: 6),
                  _SpeedPill(
                    label:
                        '↑ ${(state.routerConfig.liveMode ? state.phoneUpMbps : state.totalUpMbps).toStringAsFixed(1)}',
                    color: AppColors.violet,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LiveBandwidthChart(samples: state.history, height: 140),
              if (top != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.cardHighBg(context),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.local_fire_department_rounded,
                          color: AppColors.amber, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'الأعلى سحباً الآن: ${top.name} (${top.totalMbps.toStringAsFixed(1)} Mbps)',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: () => onSwitchTab(1),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(0, 30),
                        ),
                        child: const Text('تحكم', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Smart Quota Forecast & Eco Saver Mode
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: (state.quotaWillLast ? AppColors.emerald : AppColors.amber)
                  .withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    state.quotaWillLast
                        ? Icons.trending_down_rounded
                        : Icons.trending_up_rounded,
                    color: state.quotaWillLast
                        ? AppColors.emerald
                        : AppColors.amber,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'توقع نفاذ الباقة واستهلاك الأسبوع',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.cyan.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${state.averageDailyBurnGb.toStringAsFixed(1)} GB/يوم',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppColors.cyan,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                state.quotaWillLast
                    ? 'بمعدل سحبك الحالي الباقة هتكفي معاك وهيتبقى حوالي ${state.projectedRemainingAtRenewalGb.toStringAsFixed(1)} جيجا يوم التجديد.'
                    : 'تحذير: بمعدل سحبك الحالي الباقة هتخلص بعد ${state.projectedDaysUntilEmpty} يوم (قبل التجديد بـ ${(state.quota.daysUntilRenewal - state.projectedDaysUntilEmpty).clamp(1, 30)} يوم)!',
                style: TextStyle(
                  fontSize: 12,
                  color: state.quotaWillLast
                      ? AppColors.emerald
                      : AppColors.amber,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              WeeklyUsageBarChart(
                dailyGb: state.weeklyDailyGb,
                labels: const ['س', 'ح', 'ن', 'ث', 'ر', 'خ', 'ج'],
                targetDailyGb: state.quota.dailyAllowanceGb.clamp(1.0, 40.0),
                height: 142,
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: () => state.toggleEcoSaverMode(!state.ecoSaverMode),
                  style: FilledButton.styleFrom(
                    backgroundColor: state.ecoSaverMode
                        ? AppColors.emerald.withValues(alpha: 0.22)
                        : null,
                  ),
                  icon: Icon(
                    state.ecoSaverMode
                        ? Icons.eco_rounded
                        : Icons.energy_savings_leaf_outlined,
                    color: AppColors.emerald,
                  ),
                  label: Text(
                    state.ecoSaverMode
                        ? 'وضع التوفير مُفعّل (الشاشات محددة بـ 1.5 Mbps)'
                        : 'تفعيل وضع التوفير التلقائي (Eco Saver)',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Focus / Sleep Lockdown Timer Card
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border(context)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.bedtime_rounded,
                      color: AppColors.violet, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.lockdownTimerRemaining != null
                          ? 'سيتم تفعيل الحماية خلال ${state.lockdownTimerRemaining!.inMinutes.toString().padLeft(2, '0')}:${state.lockdownTimerRemaining!.inSeconds.remainder(60).toString().padLeft(2, '0')}'
                          : 'مؤقت النوم والتركيز (فصل تلقائي)',
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (state.lockdownTimerRemaining != null)
                    TextButton(
                      onPressed: () => state.cancelLockdownTimer(),
                      child: const Text('إلغاء'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [15, 30, 60, 90].map((m) {
                  return ActionChip(
                    avatar: const Icon(Icons.timer_rounded, size: 15),
                    label: Text(m < 60 ? '$m دقيقة' : '${m ~/ 60}${m == 90 ? '.5' : ''} ساعة'),
                    onPressed: () => state.startLockdownTimer(m),
                  );
                }).toList(),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Quick Actions Grid
        const Text(
          'إجراءات سريعة',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.35,
          children: [
            _QuickActionTile(
              icon: Icons.speed_rounded,
              label: 'فحص السرعة وDNS',
              color: AppColors.emerald,
              onTap: () => onSwitchTab(2),
            ),
            _QuickActionTile(
              icon: Icons.qr_code_2_rounded,
              label: 'واي فاي الضيوف',
              color: AppColors.violet,
              onTap: () => onSwitchTab(3),
            ),
            _QuickActionTile(
              icon: Icons.settings_ethernet_rounded,
              label: 'صفحة الراوتر',
              color: AppColors.cyan,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => RouterWebViewScreen(
                    config: state.routerConfig,
                    state: state,
                  ),
                ),
              ),
            ),
            _QuickActionTile(
              icon: Icons.notification_important_rounded,
              label: 'تجربة تنبيه غريب',
              color: AppColors.amber,
              onTap: () async {
                await state.simulateIntruderAlert();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('تم إرسال تنبيه جهاز غريب للاختبار!'),
                    ),
                  );
                }
              },
            ),
          ],
        ),

        const SizedBox(height: 18),
        // Subtle Developer Signature Footer
        Center(
          child: Text(
            'راوتر جارد Pro v2.0 • تطوير: المطور عبده هانى • 01003454792',
            style: TextStyle(
              fontSize: 11.5,
              color: AppColors.muted(context),
            ),
          ),
        ),
      ],
    );
  }

  void _showEditQuotaDialog(BuildContext context) {
    final nameCtrl = TextEditingController(text: state.quota.planName);
    final totalCtrl =
        TextEditingController(text: state.quota.totalGb.toStringAsFixed(0));
    final usedCtrl =
        TextEditingController(text: state.quota.usedGb.toStringAsFixed(1));
    final dayCtrl = TextEditingController(text: '${state.quota.renewalDay}');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل بيانات الباقة'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Quick Egyptian ISP plan presets
              Wrap(
                spacing: 6,
                children: [140, 200, 250, 400, 600].map((gb) {
                  return ActionChip(
                    label: Text('$gb GB'),
                    onPressed: () {
                      totalCtrl.text = '$gb';
                      nameCtrl.text = 'WE Space $gb GB';
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'اسم الباقة'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: totalCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'حجم الباقة (جيجابايت)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: usedCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'المستهلك حالياً (جيجابايت)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: dayCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'يوم التجديد في الشهر (1-28)'),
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
              final total = double.tryParse(totalCtrl.text) ?? state.quota.totalGb;
              final used = double.tryParse(usedCtrl.text) ?? state.quota.usedGb;
              final day = int.tryParse(dayCtrl.text) ?? state.quota.renewalDay;
              state.updateQuotaPlan(
                totalGb: total <= 0 ? 140 : total,
                usedGb: used < 0 ? 0 : used,
                renewalDay: day.clamp(1, 28),
                planName: nameCtrl.text,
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

class _QuotaMetricRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _QuotaMetricRow({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          '$label: ',
          style: TextStyle(fontSize: 12.5, color: AppColors.muted(context)),
        ),
        Flexible(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _IntruderStrip extends StatelessWidget {
  final NetworkDevice device;
  final int extraCount;
  final VoidCallback onAllow;
  final VoidCallback onBlock;

  const _IntruderStrip({
    required this.device,
    required this.extraCount,
    required this.onAllow,
    required this.onBlock,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.red.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.red.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.security_rounded, color: AppColors.red, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  extraCount > 0
                      ? 'تنبيه: جهاز غريب متصل (+$extraCount أجهزة أخرى)!'
                      : 'تنبيه: جهاز جديد غير موثوق متصل!',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppColors.red,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${device.name} • MAC: ${device.mac} • IP: ${device.ip}',
            style: TextStyle(fontSize: 12, color: AppColors.textPrimary(context)),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onBlock,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.red,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  icon: const Icon(Icons.block_rounded, size: 17),
                  label: const Text('حظر فوراً'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onAllow,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.emerald,
                    side: const BorderSide(color: AppColors.emerald),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                  label: const Text('السماح'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _MiniStatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: AppColors.cardBg(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(height: 5),
            Text(
              value,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpeedPill extends StatelessWidget {
  final String label;
  final Color color;

  const _SpeedPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: AppColors.cardBg(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border(context)),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
