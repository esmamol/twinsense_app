import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../firebase_options.dart';
import 'admin_session_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    debugPrint(
      'ARKA PLAN BILDIRIMI: ${message.notification?.title ?? message.data['title']} - ${message.notification?.body ?? message.data['body']}',
    );
  } catch (e) {
    debugPrint('Arka plan bildirim hatası: $e');
  }
}

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  static const String alertChannelId = 'twinsense_alerts';
  static const String alertChannelName = 'TwinSense Güvenlik & Enerji Alarmları';
  static const String alertChannelDescription =
      'Gaz, alev ve açık kalan ışık uyarı bildirimleri';

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _localReady = false;
  bool _initialized = false;
  String? fcmToken;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }

      if (!kIsWeb) {
        FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler,
        );
      }

      await _initLocalNotifications();

      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      debugPrint('FCM izin durumu: ${settings.authorizationStatus}');

      if (!kIsWeb) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      }

      messaging.onTokenRefresh.listen((newToken) {
        fcmToken = newToken;
        debugPrint('FCM TOKEN YENILENDI: $newToken');
        unawaited(AdminSessionService.instance.registerFcmToken(newToken));
      });

      FirebaseMessaging.onMessage.listen(_handleForegroundMessage);

      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        debugPrint(
          'BILDIRIME TIKLANDI: ${message.notification?.title ?? message.data}',
        );
      });

      // Uygulama açılışını bloklamadan FCM token'ı al ve backend'e kaydet
      unawaited(syncTokenWithBackend());
    } catch (e) {
      debugPrint('Firebase/Notification init hatası: $e');
    }
  }

  Future<void> _initLocalNotifications() async {
    if (kIsWeb) return;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.macOS) {
      return;
    }

    try {
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );

      await _localNotifications.initialize(
        settings: const InitializationSettings(
          android: androidSettings,
          iOS: darwinSettings,
          macOS: darwinSettings,
        ),
      );

      if (defaultTargetPlatform == TargetPlatform.android) {
        final androidPlugin = _localNotifications
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();

        await androidPlugin?.requestNotificationsPermission();

        const channel = AndroidNotificationChannel(
          alertChannelId,
          alertChannelName,
          description: alertChannelDescription,
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
        );
        await androidPlugin?.createNotificationChannel(channel);
      }

      _localReady = true;
    } catch (e) {
      debugPrint('Local notifications init hatası: $e');
    }
  }

  Future<void> syncTokenWithBackend() async {
    try {
      if (fcmToken == null || fcmToken!.isEmpty) {
        fcmToken = await FirebaseMessaging.instance.getToken();
      }
      if (fcmToken != null && fcmToken!.isNotEmpty) {
        debugPrint('FCM TOKEN: $fcmToken');
        await AdminSessionService.instance.registerFcmToken(fcmToken!);
      }
    } catch (e) {
      debugPrint('FCM token senkronizasyon hatası: $e');
    }
  }

  void _handleForegroundMessage(RemoteMessage message) {
    final title = message.notification?.title ??
        message.data['title']?.toString() ??
        'TwinSense Bildirimi';
    final body = message.notification?.body ??
        message.data['body']?.toString() ??
        '';
    final type = (message.data['type'] ?? '').toString().toLowerCase();

    debugPrint('ON PLAN BILDIRIMI GELDI: $title | $body');

    unawaited(_showLocalNotification(title: title, body: body, type: type));
    _showInAppBanner(title: title, body: body, type: type);
  }

  Future<void> _showLocalNotification({
    required String title,
    required String body,
    required String type,
  }) async {
    if (!_localReady) return;
    try {
      final isDanger = type == 'gas' || type == 'flame';
      final androidDetails = AndroidNotificationDetails(
        alertChannelId,
        alertChannelName,
        channelDescription: alertChannelDescription,
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        color: isDanger ? const Color(0xFFEF4444) : const Color(0xFF0EA5E9),
        icon: '@mipmap/ic_launcher',
      );
      const darwinDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      final notificationId =
          DateTime.now().millisecondsSinceEpoch.remainder(100000);
      await _localNotifications.show(
        id: notificationId,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: darwinDetails,
          macOS: darwinDetails,
        ),
        payload: type,
      );
    } catch (e) {
      debugPrint('Yerel bildirim gösterim hatası: $e');
    }
  }

  void _showInAppBanner({
    required String title,
    required String body,
    required String type,
  }) {
    final messenger = scaffoldMessengerKey.currentState;
    if (messenger == null) return;

    final isDanger = type == 'gas' || type == 'flame';
    final bgColor =
        isDanger ? const Color(0xFFDC2626) : const Color(0xFF0284C7);

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        backgroundColor: bgColor,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 6),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(body, style: const TextStyle(color: Colors.white)),
            ],
          ],
        ),
      ),
    );
  }
}
