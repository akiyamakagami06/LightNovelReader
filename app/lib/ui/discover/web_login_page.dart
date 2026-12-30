import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

class WebLoginResult {
  const WebLoginResult({required this.cookie, required this.userAgent});

  final String cookie;
  final String userAgent;
}

class WebLoginPage extends StatefulWidget {
  const WebLoginPage({
    super.key,
    required this.title,
    required this.initialUrl,
  });

  final String title;
  final String initialUrl;

  @override
  State<WebLoginPage> createState() => _WebLoginPageState();
}

class _WebLoginPageState extends State<WebLoginPage> {
  late final WebViewController _controller;
  int _progress = 0;
  String _currentUrl = '';
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.initialUrl;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            setState(() => _currentUrl = url);
            await _presetLongCookieIfLoginPage(url);
            await _checkAutoLoginSuccess(url);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.initialUrl));
  }

  String _decodeJsResult(Object raw) {
    final text = raw.toString();
    try {
      final decoded = jsonDecode(text);
      if (decoded is String) return decoded;
    } catch (_) {}
    return text.replaceAll(RegExp(r'^"|"$'), '');
  }

  Future<WebLoginResult> _readSession() async {
    var cookie = '';
    var ua = '';
    try {
      final rawCookie = await _controller.runJavaScriptReturningResult(
        'document.cookie',
      );
      cookie = _decodeJsResult(rawCookie).trim();
    } catch (_) {}

    try {
      final rawUa = await _controller.runJavaScriptReturningResult(
        'navigator.userAgent',
      );
      ua = _decodeJsResult(rawUa).trim();
    } catch (_) {}

    return WebLoginResult(cookie: cookie, userAgent: ua);
  }

  /// On Wenku8's login page, default the Cookie lifetime dropdown to the
  /// longest option ("保存一年") so sessions survive app restarts.
  Future<void> _presetLongCookieIfLoginPage(String url) async {
    if (!url.toLowerCase().contains('login.php')) return;
    try {
      await _controller.runJavaScript('''
        (function() {
          var sel = document.querySelector('select[name="usecookie"]');
          if (sel && sel.options && sel.options.length > 0) {
            sel.selectedIndex = sel.options.length - 1;
          }
        })();
      ''');
    } catch (_) {}
  }

  Future<void> _checkAutoLoginSuccess(String url) async {
    if (_completed) return;
    final lowerUrl = url.toLowerCase();
    // Wait until user leaves login.php (or passes Cloudflare and logs in).
    if (lowerUrl.contains('login.php')) return;
    final session = await _readSession();
    if (!mounted || _completed) return;
    if (session.cookie.contains('jieqiUserInfo=')) {
      _completed = true;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('检测到登录成功，已自动同步本地会话')),
      );
      Navigator.of(context).pop(session);
    }
  }

  Future<void> _finishAndSync() async {
    if (_completed) return;
    _completed = true;
    final session = await _readSession();
    if (!mounted) return;
    Navigator.of(context).pop(session);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: const TextStyle(fontSize: 15)),
            Text(
              _currentUrl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '刷新网页',
            onPressed: () => _controller.reload(),
            icon: const Icon(Icons.refresh_rounded),
          ),
          FilledButton(
            onPressed: _finishAndSync,
            child: const Text('完成'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (_progress < 100)
            LinearProgressIndicator(value: _progress / 100.0),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Text(
              '请在下方正常通过验证并登录；登录成功会自动返回（也可随时点右上角「完成」）。会话仅保存在你的手机本地，绝不上传。',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
            ),
          ),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}
