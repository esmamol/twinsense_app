import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../services/admin_session_service.dart';

Future<void> clearTwin3dCookies() async {
  try {
    await WebViewCookieManager().clearCookies();
  } catch (_) {}
}

class Twin3DPlatformView extends StatefulWidget {
  final String url;

  const Twin3DPlatformView({super.key, required this.url});

  @override
  State<Twin3DPlatformView> createState() => _Twin3DPlatformViewState();
}

class _Twin3DPlatformViewState extends State<Twin3DPlatformView> {
  late final WebViewController _controller;
  int _progress = 0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF040A16))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (mounted) {
              setState(() => _progress = progress);
            }
          },
          onPageStarted: (_) {
            if (mounted) {
              setState(() {
                _errorMessage = null;
                _progress = 10;
              });
            }
          },
          onPageFinished: (_) {
            if (mounted) {
              setState(() => _progress = 100);
            }
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() {
                _errorMessage =
                    '3D sahneye bağlanılamadı (${error.description}). Render sunucusu uyanıyor olabilir.';
              });
            }
          },
        ),
      );

    _injectCookieAndLoad();
  }

  Future<void> _injectCookieAndLoad() async {
    final uri = Uri.parse(widget.url);
    final sessionCookie = AdminSessionService.instance.sessionCookie;

    if (sessionCookie != null && sessionCookie.isNotEmpty) {
      try {
        await WebViewCookieManager().setCookie(
          WebViewCookie(
            name: 'session',
            value: sessionCookie,
            domain: uri.host,
            path: '/',
          ),
        );
      } catch (e) {
        debugPrint('WebView cookie hatası: $e');
      }
    }

    if (!mounted) return;
    await _controller.loadRequest(uri);
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, color: Color(0xFFF59E0B), size: 52),
              const SizedBox(height: 14),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() {
                    _errorMessage = null;
                    _progress = 5;
                  });
                  _injectCookieAndLoad();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Tekrar Dene'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: [
        WebViewWidget(controller: _controller),
        if (_progress < 100)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              value: _progress > 0 ? _progress / 100.0 : null,
              backgroundColor: const Color(0xFF0F172A),
              color: const Color(0xFF38BDF8),
              minHeight: 3,
            ),
          ),
      ],
    );
  }
}
