import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

Future<void> clearTwin3dCookies() async {}

class Twin3DPlatformView extends StatefulWidget {
  final String url;

  const Twin3DPlatformView({super.key, required this.url});

  @override
  State<Twin3DPlatformView> createState() => _Twin3DPlatformViewState();
}

class _Twin3DPlatformViewState extends State<Twin3DPlatformView> {
  late final String _viewType;

  @override
  void initState() {
    super.initState();
    _viewType = 'twinsense-3d-${DateTime.now().microsecondsSinceEpoch}';
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final iframe = web.HTMLIFrameElement()
        ..src = widget.url
        ..style.border = 'none'
        ..style.width = '100%'
        ..style.height = '100%'
        ..allowFullscreen = true;
      return iframe;
    });
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewType);
  }
}
