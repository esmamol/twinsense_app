import 'package:flutter/material.dart';
import '../services/admin_session_service.dart';
import 'twin_3d_view_stub.dart'
    if (dart.library.js_interop) 'twin_3d_view_web.dart'
    if (dart.library.io) 'twin_3d_view_mobile.dart';

Future<void> clearTwin3dSessionCookies() => clearTwin3dCookies();

class Twin3DScreen extends StatefulWidget {
  final String? url;
  final String title;
  final IconData icon;

  const Twin3DScreen({
    super.key,
    this.url,
    this.title = '3D Kampüs Dijital İkizi',
    this.icon = Icons.view_in_ar,
  });

  @override
  State<Twin3DScreen> createState() => _Twin3DScreenState();
}

class _Twin3DScreenState extends State<Twin3DScreen> {
  int _reloadKey = 0;

  void _reload() {
    setState(() {
      _reloadKey++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final targetUrl = widget.url ?? AdminSessionService.instance.twin3dUrl;

    return Scaffold(
      backgroundColor: const Color(0xFF040A16),
      appBar: AppBar(
        backgroundColor: const Color(0xFF020617),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          children: [
            Icon(widget.icon, color: const Color(0xFF38BDF8), size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            icon: const Icon(Icons.refresh, color: Color(0xFF38BDF8)),
            onPressed: _reload,
          ),
        ],
      ),
      body: Twin3DPlatformView(
        key: ValueKey(_reloadKey),
        url: targetUrl,
      ),
    );
  }
}
