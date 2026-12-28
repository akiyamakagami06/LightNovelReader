import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

/// Fetches a page using the device's native WebView (Android WebView / iOS WKWebView),
/// sharing the exact browser cookie jar (including HttpOnly Cloudflare/session cookies)
/// that the user established in [WebLoginPage].
class WebViewHtmlFetcher {
  WebViewController? _controller;
  Future<void> _queue = Future.value();

  Future<({String url, String html})?> fetch(Uri uri) {
    final completer = Completer<({String url, String html})?>();
    _queue = _queue.then((_) async {
      try {
        final result = await _fetchSerial(uri);
        if (!completer.isCompleted) completer.complete(result);
      } catch (_) {
        if (!completer.isCompleted) completer.complete(null);
      }
    });
    return completer.future;
  }

  Future<({String url, String html})?> _fetchSerial(Uri uri) async {
    final loaded = Completer<String>();
    final controller = _controller ??= WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted);

    await controller.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (url) {
          if (!loaded.isCompleted) loaded.complete(url);
        },
        onWebResourceError: (_) {
          if (!loaded.isCompleted) loaded.complete(uri.toString());
        },
      ),
    );

    await controller.loadRequest(uri);
    final finalUrl = await loaded.future.timeout(
      const Duration(seconds: 18),
      onTimeout: () => uri.toString(),
    );

    final rawHtml = await controller.runJavaScriptReturningResult(
      'document.documentElement ? document.documentElement.outerHTML : ""',
    );
    final html = _decodeJsString(rawHtml);
    if (html.isEmpty) return null;
    return (url: finalUrl, html: html);
  }

  String _decodeJsString(Object raw) {
    final text = raw.toString();
    try {
      final decoded = jsonDecode(text);
      if (decoded is String) return decoded;
    } catch (_) {}
    return text;
  }
}
