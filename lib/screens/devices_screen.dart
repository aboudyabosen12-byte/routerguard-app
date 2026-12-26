import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/network_diag_service.dart';
import '../services/wol_service.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'router_webview_screen.dart';

enum _DeviceFilter { all, online, blocked, intruder, important }

class DevicesScreen extends StatefulWidget {
  final AppState state;

  const DevicesScreen({super.key, required this.state});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  _DeviceFilter _filter = _DeviceFilter.all;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<NetworkDevice> _filtered() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return widget.state.devices.where((d) {
      if (q.isNotEmpty) {
        final match = d.name.toLowerCase().contains(q) ||
            d.ip.contains(q) ||
            d.mac.toLowerCase().contains(q) ||
            d.vendor.toLowerCase().contains(q);
        if (!match) return false;
      }
      switch (_filter) {
        case _DeviceFilter.all:
          return true;
        case _DeviceFilter.online:
          return d.isOnline && !d.isBlocked;
        case _DeviceFilter.blocked:
          return d.isBlocked;
        case _DeviceFilter.intruder:
          return d.isIntruder && !d.isBlocked;
        case _DeviceFilter.important:
          return d.isImportant;
      }
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final list = _filtered();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'الأجهزة المتصلة',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${state.onlineCount} متصل • ${state.blockedCount} محظور • ${state.devices.length} إجمالي',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                onPressed: () => _showAddDeviceDialog(context),
                icon: const Icon(Icons.add_rounded, size: 20),
                tooltip: 'إضافة جهاز يدوياً',
              ),
              const SizedBox(width: 6),
              FilledButton.tonalIcon(
                onPressed: state.isScanning
                    ? null
                    : () async {
                        final res = await state.runRealLanScan();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(res.messageAr)),
                          );
                        }
                      },
                icon: state.isScanning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.radar_rounded, size: 19),
                label: Text(state.isScanning
                    ? '${(state.scanProgress * 100).toInt()}%'
                    : 'فحص'),
              ),
            ],
          ),
        ),

        if (state.isScanning)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: state.scanProgress,
                    minHeight: 4,
                  ),
                ),
                if (state.scanPhaseAr.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    state.scanPhaseAr,
                    style: TextStyle(fontSize: 11, color: AppColors.cyan),
                  ),
                ],
              ],
            ),
          ),

        // Direct Import from Router Action Strip
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: InkWell(
            onTap: () async {
              if (state.routerConfig.brand.supportsDirectApi) {
                final res = await state.fetchClientsFromRouterApi();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(res.messageAr)),
                  );
                }
              } else {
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
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppColors.cyan.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.cyan.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.router_rounded,
                      color: AppColors.cyan, size: 19),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.routerConfig.brand.supportsDirectApi
                          ? 'جلب كل الأجهزة مباشرة من ${state.routerConfig.brand.shortLabel} API'
                          : 'لقراءة 100% من الأجهزة بالـ MAC: استيراد من صفحة الراوتر',
                      style: const TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w700,
                        color: AppColors.cyan,
                      ),
                    ),
                  ),
                  const Icon(Icons.arrow_back_ios_new_rounded,
                      color: AppColors.cyan, size: 14),
                ],
              ),
            ),
          ),
        ),

        // Search
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'ابحث بالاسم أو IP أو MAC...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
            ),
          ),
        ),

        // Filter Chips
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _chip(_DeviceFilter.all, 'الكل (${state.devices.length})'),
              _chip(_DeviceFilter.online, 'متصل (${state.onlineCount})'),
              _chip(_DeviceFilter.blocked, 'محظور (${state.blockedCount})'),
              _chip(
                _DeviceFilter.intruder,
                'غريب (${state.intruders.length})',
                alert: state.intruders.isNotEmpty,
              ),
              _chip(_DeviceFilter.important, 'مهم (${state.importantCount})'),
            ],
          ),
        ),

        const SizedBox(height: 8),

        // Device List
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: Text(
                    'لا توجد أجهزة مطابقة للفلتر الحالي',
                    style: TextStyle(color: AppColors.muted(context)),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (ctx, i) => _DeviceCard(
                    device: list[i],
                    onTap: () => _openControlSheet(context, list[i]),
                    onToggleBlock: (block) async {
                      final dev = list[i];
                      final res = await state.setDeviceBlocked(dev.id, block);
                      if (!context.mounted) return;
                      if (state.routerConfig.liveMode && !res.appliedOnRouter && block) {
                        await Clipboard.setData(ClipboardData(text: dev.mac));
                        if (!context.mounted) return;
                        showDialog<void>(
                          context: context,
                          builder: (dCtx) => AlertDialog(
                            title: const Text('تطبيق الحظر على الراوتر'),
                            content: Text(
                              'راوتر ${state.routerConfig.brand.shortLabel} لا يسمح بقطع النت في الخلفية بدون جلسة دخول.\n\n'
                              '✓ تم نسخ MAC الجهاز (${dev.mac}) تلقائياً.\n'
                              'المسار: ${state.routerConfig.brand.macFilterPathAr}',
                              style: const TextStyle(fontSize: 13, height: 1.5),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dCtx),
                                child: const Text('لاحقاً'),
                              ),
                              FilledButton.icon(
                                onPressed: () {
                                  Navigator.pop(dCtx);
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
                                },
                                icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                                label: const Text('افتح صفحة الحظر'),
                              ),
                            ],
                          ),
                        );
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(res.messageAr)),
                        );
                      }
                    },
                    onAllowIntruder: () => state.allowIntruder(list[i].id),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _chip(_DeviceFilter f, String label, {bool alert = false}) {
    final selected = _filter == f;
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        selectedColor: alert
            ? AppColors.red.withValues(alpha: 0.22)
            : AppColors.emerald.withValues(alpha: 0.20),
        onSelected: (_) => setState(() => _filter = f),
      ),
    );
  }

  void _openControlSheet(BuildContext context, NetworkDevice device) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _DeviceControlSheet(
        state: widget.state,
        device: device,
      ),
    );
  }

  void _showAddDeviceDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final ipCtrl = TextEditingController(text: '192.168.1.');
    final macCtrl = TextEditingController();
    var category = DeviceCategory.pc;
    var important = true;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('إضافة جهاز يدوياً'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم الجهاز (مثال: كمبيوتر الاستوديو)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ipCtrl,
                  decoration: const InputDecoration(labelText: 'عنوان IP'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: macCtrl,
                  decoration: const InputDecoration(
                    labelText: 'عنوان MAC',
                    hintText: '00:1B:21:8F:32:A1',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<DeviceCategory>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'نوع الجهاز'),
                  items: DeviceCategory.values
                      .map((c) => DropdownMenuItem(value: c, child: Text(c.labelAr)))
                      .toList(),
                  onChanged: (c) {
                    if (c != null) setLocal(() => category = c);
                  },
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: important,
                  title: const Text('تصنيف كجهاز مهم (محمي)'),
                  onChanged: (v) => setLocal(() => important = v ?? true),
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
                if (nameCtrl.text.trim().isEmpty || macCtrl.text.trim().isEmpty) {
                  return;
                }
                widget.state.addManualDevice(
                  name: nameCtrl.text,
                  ip: ipCtrl.text,
                  mac: macCtrl.text,
                  category: category,
                  isImportant: important,
                );
                Navigator.pop(ctx);
              },
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final NetworkDevice device;
  final VoidCallback onTap;
  final void Function(bool block) onToggleBlock;
  final VoidCallback onAllowIntruder;

  const _DeviceCard({
    required this.device,
    required this.onTap,
    required this.onToggleBlock,
    required this.onAllowIntruder,
  });

  @override
  Widget build(BuildContext context) {
    final isIntruder = device.isIntruder && !device.isBlocked;
    final accent = device.isBlocked
        ? AppColors.red
        : isIntruder
            ? AppColors.amber
            : AppColors.emerald;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.cardBg(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isIntruder
                ? AppColors.red.withValues(alpha: 0.65)
                : device.isBlocked
                    ? AppColors.red.withValues(alpha: 0.35)
                    : AppColors.border(context),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(device.category.icon, color: accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.name,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          decoration: device.isBlocked
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${device.vendor} • ${device.ip}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.muted(context),
                        ),
                      ),
                      Text(
                        'MAC: ${device.mac}',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: AppColors.muted(context),
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Switch.adaptive(
                      value: !device.isBlocked,
                      activeThumbColor: Colors.white,
                      activeTrackColor: AppColors.emerald,
                      onChanged: (allow) => onToggleBlock(!allow),
                    ),
                    Text(
                      device.isBlocked ? 'محظور' : 'مسموح',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: device.isBlocked ? AppColors.red : AppColors.emerald,
                      ),
                    ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 10),

            // Status Badges
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (device.isBlocked && device.appliedOnRouter)
                  _badge('محظور على الراوتر ✓', AppColors.red, Icons.verified_rounded),
                if (device.isBlocked && !device.appliedOnRouter && device.source != 'demo')
                  _badge('حظر محلي فقط (اضغط للتطبيق)', AppColors.amber, Icons.warning_amber_rounded),
                if (device.isImportant)
                  _badge('مهم (محمي)', AppColors.emerald, Icons.star_rounded),
                if (isIntruder)
                  _badge('جهاز غريب', AppColors.red, Icons.warning_rounded),
                if (device.source == 'router')
                  _badge('مستورد من الراوتر', AppColors.cyan, Icons.router_rounded),
                if (device.source == 'lan')
                  _badge('فحص فعلي LAN', AppColors.cyan, Icons.radar_rounded),
                if (device.speedLimitMbps != null)
                  _badge(
                    'حد: ${device.speedLimitMbps!.toStringAsFixed(1)} Mbps',
                    AppColors.amber,
                    Icons.speed_rounded,
                  ),
                if (device.schedule.enabled)
                  _badge(
                    'مجدول ${device.schedule.formatWindow()}',
                    AppColors.violet,
                    Icons.schedule_rounded,
                  ),
                if (device.blockedByQuota)
                  _badge('انتهت الكوتا اليومية', AppColors.red,
                      Icons.data_saver_off_rounded),
                if (device.blockedByLockdown)
                  _badge('موقوف بالحماية', AppColors.red, Icons.shield_rounded),
              ],
            ),

            if (isIntruder) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: onAllowIntruder,
                      icon: const Icon(Icons.verified_user_rounded, size: 17),
                      label: const Text('إضافة للموثوقين'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => onToggleBlock(true),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.red,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.block_rounded, size: 17),
                      label: const Text('حظر فوراً'),
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 10),

            // Speed & Daily usage row
            Row(
              children: [
                Text(
                  '↓ ${device.isBlocked ? '0.0' : device.downMbps.toStringAsFixed(1)}  ↑ ${device.isBlocked ? '0.0' : device.upMbps.toStringAsFixed(1)} Mbps',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: device.isBlocked ? AppColors.muted(context) : AppColors.cyan,
                  ),
                ),
                const Spacer(),
                Text(
                  device.dailyLimitGb != null
                      ? 'اليوم: ${device.todayUsedGb.toStringAsFixed(2)} / ${device.dailyLimitGb!.toStringAsFixed(1)} GB'
                      : 'اليوم: ${device.todayUsedGb.toStringAsFixed(2)} GB',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.muted(context),
                  ),
                ),
              ],
            ),
            if (device.dailyLimitGb != null) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: device.dailyQuotaProgress,
                  minHeight: 5,
                  backgroundColor: AppColors.border(context),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    AppColors.quotaColor(device.dailyQuotaProgress),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _badge(String text, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceControlSheet extends StatefulWidget {
  final AppState state;
  final NetworkDevice device;

  const _DeviceControlSheet({
    required this.state,
    required this.device,
  });

  @override
  State<_DeviceControlSheet> createState() => _DeviceControlSheetState();
}

class _DeviceControlSheetState extends State<_DeviceControlSheet> {
  late TextEditingController _nameCtrl;
  late DeviceCategory _category;
  late bool _isTrusted;
  late bool _isImportant;
  late bool _isBlocked;
  double? _speedLimit;
  double? _dailyLimit;
  late DeviceSchedule _schedule;

  @override
  void initState() {
    super.initState();
    final d = widget.device;
    _nameCtrl = TextEditingController(text: d.name);
    _category = d.category;
    _isTrusted = d.isTrusted;
    _isImportant = d.isImportant;
    _isBlocked = d.isBlocked;
    _speedLimit = d.speedLimitMbps;
    _dailyLimit = d.dailyLimitGb;
    _schedule = d.schedule;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (ctx, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border(context),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(_category.icon, color: AppColors.emerald, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'تحكم متقدم في الجهاز',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${widget.device.ip} • ${widget.device.mac}',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'اسم الجهاز'),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: DeviceCategory.values.map((c) {
              return ChoiceChip(
                avatar: Icon(c.icon, size: 16),
                label: Text(c.labelAr, style: const TextStyle(fontSize: 11.5)),
                selected: _category == c,
                onSelected: (_) => setState(() => _category = c),
              );
            }).toList(),
          ),
          const Divider(height: 28),

          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('السماح بالاتصال بالإنترنت'),
            subtitle: Text(_isBlocked ? 'الجهاز محظور حالياً' : 'الجهاز متصل ويعمل'),
            value: !_isBlocked,
            onChanged: (v) => setState(() => _isBlocked = !v),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('جهاز موثوق (Trusted)'),
            subtitle: const Text('لن يظهر له تنبيه أجهزة غريبة'),
            value: _isTrusted,
            onChanged: (v) => setState(() => _isTrusted = v),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('جهاز مهم (محمي في وضع Lockdown)'),
            subtitle: const Text('يبقى متصلاً عند تفعيل وضع الحماية القصوى'),
            value: _isImportant,
            onChanged: (v) => setState(() => _isImportant = v),
          ),

          const Divider(height: 28),
          // Bandwidth Limiter
          const Text(
            'تحديد السرعة القصوى (Bandwidth Limiter)',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [null, 0.5, 1.0, 2.0, 4.0, 8.0, 15.0].map((v) {
              final selected = _speedLimit == v;
              return ChoiceChip(
                label: Text(v == null ? 'بلا حد' : '$v Mbps'),
                selected: selected,
                selectedColor: AppColors.amber.withValues(alpha: 0.22),
                onSelected: (_) => setState(() => _speedLimit = v),
              );
            }).toList(),
          ),

          const Divider(height: 28),
          // Per-Device Daily Limit
          Row(
            children: [
              const Expanded(
                child: Text(
                  'كوتا يومية للجهاز (Per-Device Limit)',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
              ),
              Switch.adaptive(
                value: _dailyLimit != null,
                onChanged: (on) =>
                    setState(() => _dailyLimit = on ? 2.0 : null),
              ),
            ],
          ),
          if (_dailyLimit != null) ...[
            Text(
              'الحد الأقصى اليومي: ${_dailyLimit!.toStringAsFixed(1)} جيجا (يفصل تلقائياً عند الوصول للحد)',
              style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
            ),
            Slider(
              value: _dailyLimit!.clamp(0.5, 20.0),
              min: 0.5,
              max: 20.0,
              divisions: 39,
              label: '${_dailyLimit!.toStringAsFixed(1)} GB',
              onChanged: (v) =>
                  setState(() => _dailyLimit = double.parse(v.toStringAsFixed(1))),
            ),
          ],

          const Divider(height: 28),
          // Internet Schedule
          Row(
            children: [
              const Expanded(
                child: Text(
                  'جدولة قطع / تشغيل الإنترنت',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
              ),
              Switch.adaptive(
                value: _schedule.enabled,
                onChanged: (on) =>
                    setState(() => _schedule = _schedule.copyWith(enabled: on)),
              ),
            ],
          ),
          if (_schedule.enabled) ...[
            const SizedBox(height: 6),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('قطع في هذا الوقت')),
                ButtonSegment(value: false, label: Text('تشغيل فقط في هذا الوقت')),
              ],
              selected: {_schedule.blockDuringWindow},
              onSelectionChanged: (s) => setState(
                () => _schedule = _schedule.copyWith(blockDuringWindow: s.first),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: _schedule.startTime,
                      );
                      if (picked != null) {
                        setState(() => _schedule = _schedule.copyWith(
                            startMinutes: picked.hour * 60 + picked.minute));
                      }
                    },
                    icon: const Icon(Icons.access_time_rounded, size: 18),
                    label: Text('من: ${_schedule.startTime.format(context)}'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: _schedule.endTime,
                      );
                      if (picked != null) {
                        setState(() => _schedule = _schedule.copyWith(
                            endMinutes: picked.hour * 60 + picked.minute));
                      }
                    },
                    icon: const Icon(Icons.access_time_filled_rounded, size: 18),
                    label: Text('إلى: ${_schedule.endTime.format(context)}'),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: () async {
              final speedChanged = _speedLimit != widget.device.speedLimitMbps;
              final updated = widget.device.copyWith(
                name: _nameCtrl.text.trim().isEmpty
                    ? widget.device.name
                    : _nameCtrl.text.trim(),
                category: _category,
                isTrusted: _isTrusted,
                isImportant: _isImportant,
                isIntruder: _isTrusted ? false : widget.device.isIntruder,
                isBlocked: _isBlocked,
                blockedByLockdown: false,
                blockedByQuota: _isBlocked ? widget.device.blockedByQuota : false,
                speedLimitMbps: _speedLimit,
                dailyLimitGb: _dailyLimit,
                schedule: _schedule,
                downMbps: _isBlocked ? 0 : widget.device.downMbps,
                upMbps: _isBlocked ? 0 : widget.device.upMbps,
              );
              await widget.state.updateDevice(updated, logSpeedLimit: speedChanged);
              if (context.mounted) {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم حفظ إعدادات الجهاز بنجاح')),
                );
              }
            },
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            icon: const Icon(Icons.save_rounded),
            label: const Text('حفظ التغييرات'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final ms = await NetworkDiagService.measureHostLatencyMs(
                      widget.device.ip,
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ms != null
                                ? 'الجهاز ${widget.device.ip} متصل ويستجيب خلال $ms ms ✓'
                                : 'لم يستجب ${widget.device.ip} لمنافذ الفحص الشائعة الآن.',
                          ),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.network_ping_rounded, size: 18),
                  label: const Text('Ping الجهاز'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: widget.device.mac));
                    Navigator.pop(context);
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => RouterWebViewScreen(
                          config: widget.state.routerConfig,
                          state: widget.state,
                          pendingDevice: widget.device,
                          pendingBlock: true,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.block_rounded, size: 18),
                  label: const Text('حظر بالراوتر'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (widget.device.category == DeviceCategory.pc ||
                  widget.device.category == DeviceCategory.laptop ||
                  widget.device.category == DeviceCategory.console)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final res = await WolService.wakeDevice(
                        macAddress: widget.device.mac,
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(res.messageAr)),
                        );
                      }
                    },
                    icon: const Icon(Icons.power_settings_new_rounded, size: 18),
                    label: const Text('تشغيل (WoL)'),
                  ),
                ),
              if (widget.device.category == DeviceCategory.pc ||
                  widget.device.category == DeviceCategory.laptop ||
                  widget.device.category == DeviceCategory.console)
                const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await widget.state.removeDevice(widget.device.id);
                    if (context.mounted) {
                      Navigator.pop(context);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('تم حذف الجهاز من القائمة')),
                      );
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.red,
                    side: BorderSide(color: AppColors.red.withValues(alpha: 0.5)),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('حذف'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
