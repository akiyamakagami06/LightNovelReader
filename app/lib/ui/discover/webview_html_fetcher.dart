import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Fetches a page using a live mounted 1x1 native WebView (Android WebView / iOS WKWebView),
/// sharing the exact browser cookie jar (including HttpOnly Cloudflare/session cookies)
/// established by the user in [WebLoginPage].
class WebViewHtmlFetcher {
  WebViewController? _controller;
  Future<void> _queue = Future.value();

  WebViewController get controller => _controller ??= WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted);

  /// Must be mounted in the widget tree on Android/iOS so the native WebView
  /// reliably executes page loads and JS queries.
  Widget buildHostWidget() => IgnorePointer(
    child: Opacity(
      opacity: 0.01,
      child: SizedBox(
        width: 1,
        height: 1,
        child: WebViewWidget(controller: controller),
      ),
    ),
  );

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
    final ctrl = controller;

    await ctrl.setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (url) {
          if (!loaded.isCompleted) loaded.complete(url);
        },
        onWebResourceError: (_) {
          if (!loaded.isCompleted) loaded.complete(uri.toString());
        },
      ),
    );

    await ctrl.loadRequest(uri);
    final finalUrl = await loaded.future.timeout(
      const Duration(seconds: 18),
      onTimeout: () => uri.toString(),
    );
    // Allow brief settle time for client-side redirects if any.
    await Future<void>.delayed(const Duration(milliseconds: 250));

    final rawHtml = await ctrl.runJavaScriptReturningResult(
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
