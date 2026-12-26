import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';

class RouterWebViewScreen extends StatefulWidget {
  final RouterConnectionConfig config;

  const RouterWebViewScreen({super.key, required this.config});

  @override
  State<RouterWebViewScreen> createState() => _RouterWebViewScreenState();
}

class _RouterWebViewScreenState extends State<RouterWebViewScreen> {
  late final WebViewController _controller;
  double _progress = 0;
  String _currentUrl = '';
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.config.baseUrl;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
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
          onWebResourceError: (err) {
            if (err.isForMainFrame == true && mounted) {
              setState(() {
                _loadError =
                    'تعذّر فتح صفحة الراوتر (${widget.config.baseUrl}).\n'
                    'تأكد أنك متصل بشبكة الواي فاي المنزلية وأن عنوان الـ IP صحيح.';
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.config.baseUrl));
  }

  Future<void> _tryAutoFillCredentials() async {
    final user = widget.config.username.replaceAll("'", "\\'");
    final pass = widget.config.password.replaceAll("'", "\\'");
    if (user.isEmpty && pass.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('أضف اسم المستخدم وكلمة مرور الراوتر في الإعدادات أولاً')),
      );
      return;
    }
    final js = """
      (function() {
        var passField = document.querySelector('input[type="password"]');
        var userField = document.querySelector('input[type="text"], input[name*="user" i], input[id*="user" i], input[id*="Frm_Username" i]');
        if (userField) { userField.value = '$user'; userField.dispatchEvent(new Event('input', {bubbles:true})); }
        if (passField) { passField.value = '$pass'; passField.dispatchEvent(new Event('input', {bubbles:true})); }
      })();
    """;
    try {
      await _controller.runJavaScript(js);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تمت تعبئة البيانات — اضغط تسجيل الدخول')),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('لوحة تحكم الراوتر', style: TextStyle(fontSize: 16)),
            Text(
              _currentUrl,
              style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'تعبئة تلقائية للدخول',
            onPressed: _tryAutoFillCredentials,
            icon: const Icon(Icons.auto_fix_high_rounded),
          ),
          IconButton(
            tooltip: 'نسخ كلمة مرور الراوتر',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: widget.config.password));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('تم نسخ كلمة مرور الراوتر')),
              );
            },
            icon: const Icon(Icons.key_rounded),
          ),
          IconButton(
            tooltip: 'تحديث',
            onPressed: () => _controller.reload(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: _progress < 1.0 && _loadError == null
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(value: _progress, minHeight: 3),
              )
            : null,
      ),
      body: _loadError != null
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
                      style: const TextStyle(fontSize: 14, height: 1.5),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: () {
                        setState(() => _loadError = null);
                        _controller.loadRequest(Uri.parse(widget.config.baseUrl));
                      },
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              ),
            )
          : WebViewWidget(controller: _controller),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.cardBg(context),
            border: Border(top: BorderSide(color: AppColors.border(context))),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              IconButton(
                onPressed: () async {
                  if (await _controller.canGoBack()) {
                    await _controller.goBack();
                  }
                },
                icon: const Icon(Icons.arrow_forward_rounded),
                tooltip: 'رجوع',
              ),
              IconButton(
                onPressed: () async {
                  if (await _controller.canGoForward()) {
                    await _controller.goForward();
                  }
                },
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: 'تقدم',
              ),
              TextButton.icon(
                onPressed: () =>
                    _controller.loadRequest(Uri.parse(widget.config.baseUrl)),
                icon: const Icon(Icons.home_rounded, size: 18),
                label: Text(widget.config.gatewayIp),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
