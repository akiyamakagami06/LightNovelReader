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
          onPageFinished: (url) {
            if (mounted) setState(() => _currentUrl = url);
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

  Future<void> _finishAndSync() async {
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

    if (!mounted) return;
    Navigator.of(context).pop(WebLoginResult(cookie: cookie, userAgent: ua));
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
            child: const Text('完成并同步'),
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
              '请像平时浏览器一样在下方完成验证或登录；看到网站正常打开后，点右上角「完成并同步」。',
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
