import 'package:flutter/material.dart';

Future<void> clearTwin3dCookies() async {}

class Twin3DPlatformView extends StatelessWidget {
  final String url;

  const Twin3DPlatformView({super.key, required this.url});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          '3D görünüm bu platformda desteklenmiyor.\nTarayıcıdan açın:\n$url',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70, fontSize: 15),
        ),
      ),
    );
  }
}
