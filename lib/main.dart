import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:fl_chart/fl_chart.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';
import 'screens/admins_screen.dart';
import 'screens/carbon_analytics_view.dart';
import 'screens/login_screen.dart';
import 'screens/twin_3d_screen.dart';
import 'services/admin_session_service.dart';

String? fcmToken;
const supabaseUrl = String.fromEnvironment("SUPABASE_URL");
const supabaseAnonKey = String.fromEnvironment("SUPABASE_ANON_KEY");

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await AdminSessionService.instance.restore();

  if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty) {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        anonKey: supabaseAnonKey,
      );
    } catch (e) {
      debugPrint("Supabase init atlandı: $e");
    }
  }

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    await FirebaseMessaging.instance.requestPermission();
    fcmToken = await FirebaseMessaging.instance.getToken();
    debugPrint("FCM TOKEN: $fcmToken");

    if (fcmToken != null) {
      http
          .post(
            Uri.parse("${AdminSessionService.baseUrl}/api/token"),
            headers: const {"Content-Type": "application/json"},
            body: jsonEncode({"token": fcmToken}),
          )
          .catchError((_) => http.Response('', 500));
    }

    FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
      fcmToken = newToken;
      try {
        await http.post(
          Uri.parse("${AdminSessionService.baseUrl}/api/token"),
          headers: const {"Content-Type": "application/json"},
          body: jsonEncode({"token": newToken}),
        );
      } catch (_) {}
    });

    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      debugPrint("BILDIRIM GELDI: ${message.notification?.title}");
    });

    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      debugPrint("BILDIRIME TIKLANDI");
    });
  } catch (e) {
    debugPrint("Firebase init hatası: $e");
  }

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TwinSense',
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF020617),
      ),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  @override
  Widget build(BuildContext context) {
    if (AdminSessionService.instance.isLoggedIn) {
      return const CampusScreen();
    }

    return LoginScreen(
      onSuccess: () {
        if (mounted) setState(() {});
      },
    );
  }
}

class CampusScreen extends StatefulWidget {
  const CampusScreen({super.key});

  @override
  State<CampusScreen> createState() => _CampusScreenState();
}

class _CampusScreenState extends State<CampusScreen> {
  bool? _bridgeActive;
  bool _bridgeBusy = false;
  Map<String, dynamic> _liveSummary = {};

  final List<Map<String, dynamic>> rooms = const [
    {
      "name": "Lab 1 (oda_06)",
      "type": "IoT Pilot Laboratuvarı",
      "icon": Icons.science,
      "active": true,
      "status": "Canlı veri",
      "color": Color(0xFF38BDF8),
    },
    {
      "name": "Lab 2 (oda_07)",
      "type": "Bilgisayar Laboratuvarı",
      "icon": Icons.computer,
      "active": false,
      "status": "3D Simülasyon",
      "color": Color(0xFF64748B),
    },
    {
      "name": "Derslik 401",
      "type": "4. Kat Sınıfı",
      "icon": Icons.school,
      "active": false,
      "status": "3D Simülasyon",
      "color": Color(0xFF64748B),
    },
    {
      "name": "Derslik 402",
      "type": "4. Kat Sınıfı",
      "icon": Icons.menu_book,
      "active": false,
      "status": "3D Simülasyon",
      "color": Color(0xFF64748B),
    },
    {
      "name": "Koridor",
      "type": "Ortak Alan",
      "icon": Icons.meeting_room,
      "active": false,
      "status": "Pasif",
      "color": Color(0xFF64748B),
    },
    {
      "name": "Teknik Oda",
      "type": "Enerji / Sistem",
      "icon": Icons.electrical_services,
      "active": false,
      "status": "Pasif",
      "color": Color(0xFF64748B),
    },
  ];

  @override
  void initState() {
    super.initState();
    _loadInitialState();
  }

  Future<void> _handleSessionExpired() async {
    await AdminSessionService.instance.clearLocalSession();
    await clearTwin3dSessionCookies();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Oturum süresi doldu, lütfen tekrar giriş yapın."),
      ),
    );
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const AuthGate()),
      (route) => false,
    );
  }

  Future<void> _loadInitialState() async {
    final valid = await AdminSessionService.instance.refreshProfile();
    if (!mounted) return;
    if (!valid) {
      await _handleSessionExpired();
      return;
    }
    setState(() {});

    try {
      final results = await Future.wait([
        AdminSessionService.instance.fetchBridgeStatus(),
        AdminSessionService.instance.fetchLive(),
      ]);
      if (!mounted) return;
      setState(() {
        _bridgeActive = results[0] as bool?;
        _liveSummary = results[1] as Map<String, dynamic>;
      });
    } on SessionExpiredException {
      await _handleSessionExpired();
    } catch (_) {}
  }

  Future<void> _toggleBridge() async {
    if (_bridgeBusy) return;
    final nextState = !(_bridgeActive ?? false);
    setState(() => _bridgeBusy = true);
    try {
      final updated = await AdminSessionService.instance.toggleBridge(nextState);
      if (!mounted) return;
      if (updated != null) {
        setState(() => _bridgeActive = updated);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              updated
                  ? "Veri akışı (ThingsBoard Köprüsü) BAŞLATILDI."
                  : "Veri akışı (ThingsBoard Köprüsü) DURDURULDU.",
            ),
          ),
        );
      }
    } on SessionExpiredException {
      await _handleSessionExpired();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Köprü durumu güncellenemedi.")),
        );
      }
    } finally {
      if (mounted) setState(() => _bridgeBusy = false);
    }
  }

  (String, Color) _overallStatus() {
    if (_liveSummary.isEmpty) {
      return ("Bağlanıyor...", const Color(0xFF94A3B8));
    }
    final gas = (_liveSummary["gas"] as num?)?.toDouble() ?? 0;
    final gasAlarm = _liveSummary["gas_alarm"] == true;
    final flame = _liveSummary["flame_detected"] == true;
    final temp = (_liveSummary["temperature"] as num?)?.toDouble() ?? 0;
    final current = (_liveSummary["current"] as num?)?.toDouble() ?? 0;

    if (flame || gasAlarm || gas > 2000) {
      return ("TEHLİKELİ", const Color(0xFFEF4444));
    }
    if (temp > 35 || current > 3.0) {
      return ("RİSKLİ", const Color(0xFFF59E0B));
    }
    return ("GÜVENLİ", const Color(0xFF22C55E));
  }

  @override
  Widget build(BuildContext context) {
    final session = AdminSessionService.instance;
    final roleLabel = session.isSuperAdmin ? "Ana Yönetici" : "Yönetici";
    final subtitle = session.email != null && session.email!.isNotEmpty
        ? "$roleLabel • ${session.email}"
        : roleLabel;

    final (statusLabel, statusCol) = _overallStatus();

    return Scaffold(
      backgroundColor: const Color(0xFF020617),
      appBar: AppBar(
        backgroundColor: const Color(0xFF020617),
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              session.fullName == 'Yönetici'
                  ? "TwinSense"
                  : "TwinSense • ${session.fullName}",
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 17,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 11.5, color: Colors.white60),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: "3D Kampüs Modeli",
            icon: const Icon(Icons.view_in_ar, color: Color(0xFF38BDF8)),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const Twin3DScreen()),
              );
            },
          ),
          if (session.isSuperAdmin)
            IconButton(
              tooltip: "Yönetici Hesapları",
              icon: const Icon(
                Icons.manage_accounts_outlined,
                color: Color(0xFF93C5FD),
              ),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AdminsScreen(
                      onSessionExpired: _handleSessionExpired,
                    ),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: "Oturumu Kapat",
            icon: const Icon(Icons.logout, color: Color(0xFFFCA5A5)),
            onPressed: () async {
              await AdminSessionService.instance.logout();
              await clearTwin3dSessionCookies();
              if (!context.mounted) return;

              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => const AuthGate()),
                (route) => false,
              );
            },
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF020617), Color(0xFF0F172A), Color(0xFF111827)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: RefreshIndicator(
          onRefresh: _loadInitialState,
          color: const Color(0xFF38BDF8),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _heroPanel(context, statusLabel, statusCol),
                    const SizedBox(height: 24),
                    const Text(
                      "4. Kat Alanları (33 Oda)",
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      "Pilot sınıf LAB 1 (oda_06) gerçek ESP32 sensörlerine ve Supabase veritabanına bağlıdır. Diğer 32 oda 3D sahnede izlenebilir.",
                      style: TextStyle(color: Colors.white60, fontSize: 13.5),
                    ),
                    const SizedBox(height: 18),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: rooms.length,
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 240,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        childAspectRatio: 1.12,
                      ),
                      itemBuilder: (context, index) {
                        return _roomCard(context, rooms[index]);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _heroPanel(
    BuildContext context,
    String statusLabel,
    Color statusColor,
  ) {
    final bool isBridgeOn = _bridgeActive == true;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          colors: [Color(0xFF0EA5E9), Color(0xFF2563EB), Color(0xFF1E1B4B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withValues(alpha: 0.25),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Icon(Icons.apartment, color: Colors.white, size: 38),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: statusColor.withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      "Sistem: $statusLabel",
                      style: TextStyle(
                        color: statusColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            "ISUBÜ Kampüs Dijital İkizi",
            style: TextStyle(
              color: Colors.white,
              fontSize: 25,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            "Teknoloji Fakültesi 4. Kat 3D Mat Hologram, canlı IoT telemetri ve Kapsam-2 karbon analizi",
            style: TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const Twin3DScreen()),
                  );
                },
                icon: const Icon(Icons.view_in_ar),
                label: const Text(
                  "3D Dijital İkizi Aç",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF0F172A),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const Twin3DScreen(
                        title: 'ThingsBoard Canlı Panosu',
                        icon: Icons.satellite_alt,
                        url: AdminSessionService.thingsBoardUrl,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.satellite_alt),
                label: const Text(
                  "ThingsBoard",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              ElevatedButton.icon(
                onPressed: _bridgeBusy ? null : _toggleBridge,
                icon: Icon(
                  _bridgeActive == null
                      ? Icons.sync
                      : (isBridgeOn ? Icons.stop_circle : Icons.play_arrow),
                ),
                label: Text(
                  _bridgeBusy
                      ? "Güncelleniyor..."
                      : (_bridgeActive == null
                          ? "Köprü Kontrol..."
                          : (isBridgeOn
                              ? "Veri Akışını Durdur"
                              : "Veri Akışını Başlat")),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _bridgeActive == null
                      ? const Color(0xFF475569)
                      : (isBridgeOn
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF16A34A)),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _roomCard(BuildContext context, Map<String, dynamic> room) {
    final bool active = room["active"] == true;
    final Color roomColor = room["color"] as Color;

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () {
        if (active) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const SensorDetailScreen(roomName: "Lab 1"),
            ),
          );
        } else {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const Twin3DScreen()),
          );
        }
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B).withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active
                ? const Color(0xFF38BDF8)
                : Colors.white.withValues(alpha: 0.08),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              backgroundColor: roomColor.withValues(alpha: 0.18),
              child: Icon(room["icon"] as IconData, color: roomColor),
            ),
            const Spacer(),
            Text(
              room["name"] as String,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 3),
            Text(
              room["type"] as String,
              style: const TextStyle(color: Colors.white60, fontSize: 12.5),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: active
                    ? Colors.green.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                room["status"] as String,
                style: TextStyle(
                  color: active ? Colors.greenAccent : Colors.white54,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SensorDetailScreen extends StatefulWidget {
  final String roomName;

  const SensorDetailScreen({super.key, required this.roomName});

  @override
  State<SensorDetailScreen> createState() => _SensorDetailScreenState();
}

class _SensorDetailScreenState extends State<SensorDetailScreen> {
  Map<String, dynamic> data = {};
  int selectedMenu = 0;
  String eventFilter = 'all'; // 'all', 'security', 'energy'
  Timer? _pollTimer;

  List<Map<String, dynamic>> events = [];
  List<double> gasHistory = [];
  List<double> tempHistory = [];
  List<double> currentHistory = [];

  final menuItems = const [
    {"title": "Genel İzleme", "icon": Icons.dashboard},
    {"title": "Enerji & Karbon", "icon": Icons.energy_savings_leaf},
    {"title": "Sistem Olayları", "icon": Icons.notifications_active},
  ];

  @override
  void initState() {
    super.initState();
    _loadHistoryAndStart();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadHistoryAndStart() async {
    try {
      final hist = await AdminSessionService.instance.fetchHistory();
      if (mounted && hist.isNotEmpty) {
        final recent = hist.length > 20 ? hist.sublist(hist.length - 20) : hist;
        setState(() {
          gasHistory = recent
              .map((r) => (r["gas"] as num?)?.toDouble() ?? 0.0)
              .toList();
          tempHistory = recent
              .map((r) => (r["temperature"] as num?)?.toDouble() ?? 0.0)
              .toList();
          currentHistory = recent
              .map((r) => (r["current"] as num?)?.toDouble() ?? 0.0)
              .toList();
          data = recent.last;
        });
      }
    } on SessionExpiredException {
      await _handleSessionExpired();
      return;
    } catch (_) {}

    await fetchData();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted) fetchData();
    });
  }

  Future<void> _handleSessionExpired() async {
    _pollTimer?.cancel();
    await AdminSessionService.instance.clearLocalSession();
    await clearTwin3dSessionCookies();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Oturum süresi doldu, lütfen tekrar giriş yapın."),
      ),
    );
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const AuthGate()),
      (route) => false,
    );
  }

  Future<void> fetchData() async {
    try {
      final liveData = await AdminSessionService.instance.fetchLive();
      final eventList = await AdminSessionService.instance.fetchEvents();

      if (!mounted) return;
      setState(() {
        if (liveData.isNotEmpty) {
          data = liveData;
          gasHistory.add((data["gas"] as num?)?.toDouble() ?? 0.0);
          tempHistory.add((data["temperature"] as num?)?.toDouble() ?? 0.0);
          currentHistory.add((data["current"] as num?)?.toDouble() ?? 0.0);

          if (gasHistory.length > 24) {
            gasHistory.removeAt(0);
            tempHistory.removeAt(0);
            currentHistory.removeAt(0);
          }
        }
        events = eventList;
      });
    } on SessionExpiredException {
      await _handleSessionExpired();
    } catch (e) {
      debugPrint("Hata: $e");
    }
  }

  Color statusColor() {
    final gas = (data["gas"] as num?)?.toDouble() ?? 0;
    final gasAlarm = data["gas_alarm"] == true;
    final flame = data["flame_detected"] == true;
    final temp = (data["temperature"] as num?)?.toDouble() ?? 0;
    final current = (data["current"] as num?)?.toDouble() ?? 0;

    if (flame || gasAlarm || gas > 2000) return Colors.redAccent;
    if (temp > 35 || current > 3.0) return Colors.orangeAccent;
    return Colors.greenAccent;
  }

  String statusText() {
    final gas = (data["gas"] as num?)?.toDouble() ?? 0;
    final gasAlarm = data["gas_alarm"] == true;
    final flame = data["flame_detected"] == true;
    final temp = (data["temperature"] as num?)?.toDouble() ?? 0;
    final current = (data["current"] as num?)?.toDouble() ?? 0;

    if (flame || gasAlarm || gas > 2000) return "TEHLİKELİ";
    if (temp > 35 || current > 3.0) return "RİSKLİ";
    return "GÜVENLİ";
  }

  Future<void> toggleLight(bool turnOn) async {
    try {
      final ok = await AdminSessionService.instance.toggleLight(turnOn);
      if (ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(turnOn ? "Işık açıldı" : "Işık kapatıldı"),
          ),
        );
        fetchData();
      }
    } on SessionExpiredException {
      await _handleSessionExpired();
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  Widget menuButton(int index) {
    final selected = selectedMenu == index;
    final item = menuItems[index];

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() => selectedMenu = index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF38BDF8) : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? const Color(0xFF38BDF8)
                : Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              item["icon"] as IconData,
              size: 19,
              color: selected ? Colors.black : Colors.white70,
            ),
            const SizedBox(width: 8),
            Text(
              item["title"] as String,
              style: TextStyle(
                color: selected ? Colors.black : Colors.white70,
                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget metric(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.15),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label, style: const TextStyle(color: Colors.white54)),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget sensorChart(String title, List<double> values, Color color) {
    return Container(
      height: 230,
      padding: const EdgeInsets.all(18),
      decoration: panelStyle(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: values.isEmpty
                ? const Center(
                    child: Text(
                      "Sensör verisi bekleniyor...",
                      style: TextStyle(color: Colors.white54),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      minY: 0,
                      titlesData: const FlTitlesData(show: false),
                      borderData: FlBorderData(show: false),
                      gridData: const FlGridData(show: true),
                      lineBarsData: [
                        LineChartBarData(
                          spots: List.generate(
                            values.length,
                            (i) => FlSpot(i.toDouble(), values[i]),
                          ),
                          isCurved: true,
                          color: color,
                          barWidth: 3,
                          dotData: const FlDotData(show: false),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  BoxDecoration panelStyle() {
    return BoxDecoration(
      color: const Color(0xFF1E293B),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
    );
  }

  Widget generalPage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        statusHeader(),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: MediaQuery.of(context).size.width < 900 ? 1 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 3.6,
          crossAxisSpacing: 14,
          mainAxisSpacing: 12,
          children: [
            metric(
              "Sıcaklık",
              "${data["temperature"] ?? 0} °C",
              Icons.thermostat,
              Colors.orangeAccent,
            ),
            metric(
              "Nem",
              "${data["humidity"] ?? 0} %",
              Icons.water_drop,
              Colors.lightBlueAccent,
            ),
            metric(
              "Gaz",
              "${data["gas"] ?? 0}",
              Icons.warning_amber,
              Colors.greenAccent,
            ),
            metric(
              "Akım",
              "${data["current"] ?? 0} A",
              Icons.electric_bolt,
              Colors.yellowAccent,
            ),
            metric(
              "Işık",
              data["light_detected"] == true ? "Açık" : "Kapalı",
              Icons.lightbulb,
              Colors.amberAccent,
            ),
            metric(
              "Alev",
              data["flame_detected"] == true ? "VAR (ALARM)" : "Yok",
              Icons.local_fire_department,
              Colors.redAccent,
            ),
            metric(
              "Hareket (PIR)",
              data["motion_detected"] == true ? "VAR" : "YOK",
              Icons.directions_walk,
              Colors.purpleAccent,
            ),
          ],
        ),
        const SizedBox(height: 16),
        sensorChart("Gaz Sensörü", gasHistory, Colors.redAccent),
        const SizedBox(height: 14),
        sensorChart("Sıcaklık (°C)", tempHistory, Colors.orangeAccent),
        const SizedBox(height: 14),
        sensorChart("Akım (A)", currentHistory, Colors.yellowAccent),
      ],
    );
  }

  Widget statusHeader() {
    final color = statusColor();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: panelStyle(),
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: color.withValues(alpha: 0.16),
            child: Icon(Icons.sensors, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Genel Sistem Durumu",
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                ),
                Text(
                  statusText(),
                  style: TextStyle(
                    color: color,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const Text(
            "CANLI",
            style: TextStyle(
              color: Colors.greenAccent,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  String _formatEventDate(dynamic raw) {
    if (raw == null) return '-';
    final parsed = DateTime.tryParse(raw.toString());
    if (parsed == null) return raw.toString();
    final tr = parsed.isUtc ? parsed.add(const Duration(hours: 3)) : parsed;
    return "${tr.day.toString().padLeft(2, '0')}/"
        "${tr.month.toString().padLeft(2, '0')}/"
        "${tr.year} "
        "${tr.hour.toString().padLeft(2, '0')}:"
        "${tr.minute.toString().padLeft(2, '0')}";
  }

  Widget logsPage() {
    final filtered = events.where((ev) {
      final t = (ev["type"] ?? "").toString().toLowerCase();
      if (eventFilter == 'security') return t == 'gas' || t == 'flame';
      if (eventFilter == 'energy') return t == 'light' || t == 'control';
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "Sistem Olay Günlüğü",
          style: TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _eventFilterChip('all', 'Tümü'),
            _eventFilterChip('security', 'Gaz & Alev'),
            _eventFilterChip('energy', 'Aydınlatma & Kontrol'),
          ],
        ),
        const SizedBox(height: 16),
        if (filtered.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: panelStyle(),
            child: const Text(
              "Bu filtrede henüz olay kaydı bulunmuyor.",
              style: TextStyle(color: Colors.white70),
            ),
          ),
        ...filtered.map((event) {
          final type = (event["type"] ?? "").toString().toLowerCase();
          final message = (event["message"] ?? "Sistem olayı").toString();
          final value = event["sensor_value"];
          final time = _formatEventDate(event["created_at"]);

          IconData icon = Icons.info_outline;
          Color color = Colors.blueAccent;
          String badge = "SİSTEM";

          if (type == "gas") {
            icon = Icons.warning_amber;
            color = Colors.orangeAccent;
            badge = "GAZ";
          } else if (type == "flame") {
            icon = Icons.local_fire_department;
            color = Colors.redAccent;
            badge = "ALEV";
          } else if (type == "light") {
            icon = Icons.lightbulb;
            color = Colors.amberAccent;
            badge = "TASARRUF";
          } else if (type == "control") {
            icon = Icons.tune;
            color = const Color(0xFF38BDF8);
            badge = "KONTROL";
          }

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Icon(icon, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        message,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        value != null ? "$time • Değer: $value" : time,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      color: color,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _eventFilterChip(String key, String label) {
    final active = eventFilter == key;
    return ChoiceChip(
      label: Text(label),
      selected: active,
      onSelected: (_) => setState(() => eventFilter = key),
      selectedColor: const Color(0xFF0284C7),
      backgroundColor: const Color(0xFF0F172A),
      labelStyle: TextStyle(
        color: active ? Colors.white : Colors.white70,
        fontSize: 12.5,
        fontWeight: active ? FontWeight.bold : FontWeight.normal,
      ),
      side: BorderSide(
        color: active
            ? const Color(0xFF38BDF8)
            : Colors.white.withValues(alpha: 0.12),
      ),
    );
  }

  Widget selectedPage() {
    if (selectedMenu == 1) {
      return CarbonAnalyticsView(
        onToggleLight: toggleLight,
        onSessionExpired: _handleSessionExpired,
      );
    }
    if (selectedMenu == 2) return logsPage();
    return generalPage();
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 850;

    return Scaffold(
      backgroundColor: const Color(0xFF020617),
      appBar: AppBar(
        backgroundColor: const Color(0xFF020617),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          "${widget.roomName} Paneli",
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            tooltip: "3D Dijital İkiz",
            icon: const Icon(Icons.view_in_ar, color: Color(0xFF38BDF8)),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const Twin3DScreen()),
              );
            },
          ),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF020617), Color(0xFF0F172A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: isMobile
              ? Column(
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: List.generate(menuItems.length, (i) {
                          return Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: menuButton(i),
                          );
                        }),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: SingleChildScrollView(child: selectedPage()),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Container(
                      width: 245,
                      padding: const EdgeInsets.all(18),
                      decoration: panelStyle(),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "TwinSense",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            "Dijital İkiz Yönetimi",
                            style: TextStyle(color: Colors.white54),
                          ),
                          const SizedBox(height: 24),
                          ...List.generate(menuItems.length, (i) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: SizedBox(
                                width: double.infinity,
                                child: menuButton(i),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: SingleChildScrollView(child: selectedPage()),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
