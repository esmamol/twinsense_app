import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/admin_session_service.dart';

class CarbonAnalyticsView extends StatefulWidget {
  final Future<void> Function(bool turnOn) onToggleLight;
  final VoidCallback onSessionExpired;
  final String roomCode;

  const CarbonAnalyticsView({
    super.key,
    required this.onToggleLight,
    required this.onSessionExpired,
    this.roomCode = 'oda_06',
  });

  @override
  State<CarbonAnalyticsView> createState() => _CarbonAnalyticsViewState();
}

class _CarbonAnalyticsViewState extends State<CarbonAnalyticsView> {
  String _range = '7d';
  String _chartMode = 'trend'; // 'trend' (2 panelli) veya 'combo' (sütun+çizgi)
  bool _loading = true;
  Map<String, dynamic>? _analytics;
  Map<String, dynamic>? _roomEnergy;

  int _simRooms = 33;
  String _loadProfile = '360'; // '360', '1200', 'measured'
  double _wastePct = 20;
  double _measuredAvgPowerW = 425.0;
  bool _userTouchedWaste = false;
  bool _sendingLight = false;
  String _lightStatusText = 'Durum: Komut Bekleniyor';
  Color _lightStatusColor = Colors.white70;

  @override
  void initState() {
    super.initState();
    _loadAnalytics();
  }

  /// Web paneli ile birebir aynı LAB 1 (oda_06) fiziksel mock profili
  (double currentA, bool motion, bool lightOn) _mockSlotProfile(DateTime d) {
    final wd = d.weekday - 1; // 0=Pzt .. 6=Paz
    final hm = d.hour + (d.minute >= 30 ? 0.5 : 0.0);
    final daySeed = d.year * 372 + d.month * 31 + d.day;
    final wave = 0.5 + 0.5 * math.sin(daySeed * 1.17 + hm * 0.83);
    final dayVar = 0.90 + 0.20 * (0.5 + 0.5 * math.cos(daySeed * 0.71));

    double currentA = 0.04;
    bool motion = false;
    bool lightOn = false;

    if (wd < 5) {
      if (hm >= 8.0 && hm < 8.5) {
        currentA = (1.55 + 0.16 * wave) * dayVar;
        motion = false;
        lightOn = true;
      } else if (hm >= 8.5 && hm < 12.0) {
        if (hm == 10.5 && (daySeed % 2 == 0)) {
          currentA = (1.62 + 0.14 * wave) * dayVar;
          motion = false;
          lightOn = true;
        } else {
          currentA = (2.05 + 0.38 * wave) * dayVar;
          motion = true;
          lightOn = true;
        }
      } else if (hm >= 12.0 && hm < 13.0) {
        if (hm == 12.5 && (daySeed % 4 == 0)) {
          currentA = 0.05;
          motion = false;
          lightOn = false;
        } else {
          currentA = (1.58 + 0.22 * wave) * dayVar;
          motion = false;
          lightOn = true;
        }
      } else if (hm >= 13.0 && hm < 17.0) {
        if (hm == 15.0 && (daySeed % 3 == 0)) {
          currentA = (1.60 + 0.15 * wave) * dayVar;
          motion = false;
          lightOn = true;
        } else {
          currentA = (2.14 + 0.42 * wave) * dayVar;
          motion = true;
          lightOn = true;
        }
      } else if (hm >= 17.0 && hm < 18.5) {
        if (hm < 18.0 || (daySeed % 2 == 1)) {
          currentA = (1.52 + 0.20 * wave) * dayVar;
          motion = false;
          lightOn = true;
        }
      } else if (hm >= 18.5 && hm < 19.5 && (wd == 1 || wd == 3)) {
        currentA = (1.88 + 0.22 * wave) * dayVar;
        motion = true;
        lightOn = true;
      }
    } else if (wd == 5) {
      if (hm >= 10.5 && hm < 13.5) {
        currentA = (1.82 + 0.25 * wave) * dayVar;
        motion = true;
        lightOn = true;
      } else if (hm >= 13.5 && hm < 15.0) {
        currentA = (1.48 + 0.15 * wave) * dayVar;
        motion = false;
        lightOn = true;
      }
    } else {
      if (hm >= 11.0 && hm < 12.5 && (daySeed % 2 == 0)) {
        currentA = (1.44 + 0.12 * wave) * dayVar;
        motion = false;
        lightOn = true;
      }
    }

    return (currentA, motion, lightOn);
  }

  Map<String, dynamic> _buildLocalMockCarbon(String rangeKey) {
    const trDaysShort = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
    final now = DateTime.now();
    final hourlyMode = rangeKey == '24h';
    const dtSec = 1800.0;
    final slots = <DateTime>[];

    if (hourlyMode) {
      final endHour = DateTime(now.year, now.month, now.day, now.hour);
      var cur = endHour.subtract(const Duration(hours: 23));
      final limit = endHour.add(const Duration(minutes: 30));
      while (!cur.isAfter(limit)) {
        slots.add(cur);
        cur = cur.add(const Duration(minutes: 30));
      }
    } else {
      final daysCount = switch (rangeKey) {
        '15d' => 15,
        'all' => 30,
        _ => 7,
      };
      var cur = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: daysCount - 1));
      final endSlot = DateTime(now.year, now.month, now.day, 23, 30);
      while (!cur.isAfter(endSlot)) {
        slots.add(cur);
        cur = cur.add(const Duration(minutes: 30));
      }
    }

    double totalKwh = 0;
    double wasteKwh = 0;
    double activeKwh = 0;
    double totalSec = 0;
    double weightedPowerSum = 0;
    double consumingSec = 0;
    final buckets = <String, Map<String, dynamic>>{};

    String p2(int n) => n.toString().padLeft(2, '0');

    for (final dt in slots) {
      final (currentA, motion, lightOn) = _mockSlotProfile(dt);
      final powerW = 220.0 * currentA * 0.95;
      final sliceKwh = (powerW / 1000.0) * (dtSec / 3600.0);
      final sliceCo2G = sliceKwh * 442.0;

      final isConsuming = currentA > 0.08 || lightOn;
      final isWaste = !motion && isConsuming;

      totalKwh += sliceKwh;
      totalSec += dtSec;
      if (isConsuming) {
        weightedPowerSum += powerW * dtSec;
        consumingSec += dtSec;
      }
      if (isWaste) {
        wasteKwh += sliceKwh;
      } else {
        activeKwh += sliceKwh;
      }

      final dd = p2(dt.day);
      final mm = p2(dt.month);
      final bKey = hourlyMode
          ? '${dt.year}-$mm-$dd ${p2(dt.hour)}:00'
          : '${dt.year}-$mm-$dd';
      final label = hourlyMode ? '${p2(dt.hour)}:00' : '$dd.$mm';
      final sublabel = hourlyMode
          ? (dt.day == now.day ? 'Bugün' : 'Dün')
          : trDaysShort[dt.weekday - 1];

      final bucket = buckets.putIfAbsent(
        bKey,
        () => {
          'label': label,
          'sublabel': sublabel,
          'is_weekend': dt.weekday >= 6,
          'active_co2_g': 0.0,
          'waste_co2_g': 0.0,
          'energy_wh': 0.0,
        },
      );
      if (isWaste) {
        bucket['waste_co2_g'] = (bucket['waste_co2_g'] as double) + sliceCo2G;
      } else {
        bucket['active_co2_g'] = (bucket['active_co2_g'] as double) + sliceCo2G;
      }
      bucket['energy_wh'] =
          (bucket['energy_wh'] as double) + (sliceKwh * 1000.0);
    }

    final nowSlot = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute >= 30 ? 30 : 0,
    );
    final (liveI, _, _) = _mockSlotProfile(nowSlot);
    final latestPowerW = 220.0 * liveI * 0.95;
    final avgPowerW =
        consumingSec > 0 ? weightedPowerSum / consumingSec : latestPowerW;

    return {
      'ok': true,
      'is_mock': true,
      'range': rangeKey,
      'sample_count': (totalSec / 60.0).round(),
      'monitored_hours': totalSec / 3600.0,
      'summary': {
        'energy_wh': totalKwh * 1000.0,
        'total_co2_g': totalKwh * 442.0,
        'waste_co2_g': wasteKwh * 442.0,
        'active_co2_g': activeKwh * 442.0,
        'waste_ratio_pct': totalKwh > 0 ? (wasteKwh / totalKwh) * 100.0 : 0.0,
        'latest_power_w': latestPowerW,
        'latest_co2_rate_g_per_h': (latestPowerW / 1000.0) * 442.0,
        'avg_consuming_power_w': avgPowerW,
        'cost_tl': totalKwh * 4.20,
      },
      'series': buckets.values.toList(),
    };
  }

  void _applyAnalyticsData(Map<String, dynamic> data) {
    final summary = (data['summary'] as Map?) ?? {};
    final avgW = (summary['avg_consuming_power_w'] as num?)?.toDouble() ?? 0;
    final realWaste = (summary['waste_ratio_pct'] as num?)?.toDouble() ?? 0;

    setState(() {
      _analytics = data;
      _loading = false;
      if (avgW > 0) {
        _measuredAvgPowerW = avgW;
      }
      if (!_userTouchedWaste && realWaste >= 5) {
        _wastePct = realWaste.clamp(5, 60).roundToDouble();
      }
    });
  }

  Future<void> _loadAnalytics() async {
    // Anında kesintisiz çizim için önce yerel mock veriyi uygula
    final localMock = _buildLocalMockCarbon(_range);
    _applyAnalyticsData(localMock);

    try {
      final results = await Future.wait([
        AdminSessionService.instance.fetchCarbonAnalytics(_range),
        AdminSessionService.instance.fetchRoomEnergy(widget.roomCode),
      ]);
      if (!mounted) return;

      final remoteCarbon = results[0];
      final remoteRoomEnergy = results[1];

      if (remoteCarbon != null &&
          remoteCarbon['series'] is List &&
          (remoteCarbon['series'] as List).isNotEmpty) {
        _applyAnalyticsData(remoteCarbon);
      }
      if (remoteRoomEnergy != null) {
        setState(() => _roomEnergy = remoteRoomEnergy);
      }
    } on SessionExpiredException {
      widget.onSessionExpired();
    } catch (_) {
      // Sunucu uyanıyorsa veya çevrimdışıysa yerel mock veri ekranda kalır
    }
  }

  Future<void> _handleLight(bool turnOn) async {
    setState(() {
      _sendingLight = true;
      _lightStatusText = 'MQTT komutu gönderiliyor...';
      _lightStatusColor = const Color(0xFFF59E0B);
    });

    await widget.onToggleLight(turnOn);

    if (!mounted) return;
    setState(() {
      _sendingLight = false;
      _lightStatusText = turnOn
          ? 'Komut İletildi: Aydınlatma AÇIK'
          : 'Komut İletildi: Aydınlatma KAPALI';
      _lightStatusColor =
          turnOn ? const Color(0xFF4ADE80) : const Color(0xFFF87171);
    });
  }

  String _fmtEnergy(double wh) {
    if (wh >= 1000) return '${(wh / 1000).toStringAsFixed(2)} kWh';
    return '${wh.toStringAsFixed(1)} Wh';
  }

  String _fmtCo2(double grams) {
    if (grams >= 1000) return '${(grams / 1000).toStringAsFixed(2)} kg CO₂e';
    return '${grams.toStringAsFixed(1)} g CO₂e';
  }

  BoxDecoration _cardDecoration({Color? borderColor, Gradient? gradient}) {
    return BoxDecoration(
      color: gradient == null ? const Color(0xFF1E293B) : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: borderColor ?? Colors.white.withValues(alpha: 0.08),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = (_analytics?['summary'] as Map?) ?? {};
    final series = (_analytics?['series'] as List?) ?? [];
    final sampleCount = (_analytics?['sample_count'] as num?)?.toInt() ?? 0;
    final monitoredHours =
        (_analytics?['monitored_hours'] as num?)?.toDouble() ?? 0.0;

    final energyWh = (summary['energy_wh'] as num?)?.toDouble() ?? 0.0;
    final totalCo2G = (summary['total_co2_g'] as num?)?.toDouble() ?? 0.0;
    final activeCo2G = (summary['active_co2_g'] as num?)?.toDouble() ?? 0.0;
    final latestRate =
        (summary['latest_co2_rate_g_per_h'] as num?)?.toDouble() ?? 0.0;
    final latestPowerW = (summary['latest_power_w'] as num?)?.toDouble() ?? 0.0;
    final wasteCo2G = (summary['waste_co2_g'] as num?)?.toDouble() ?? 0.0;
    final wastePct = (summary['waste_ratio_pct'] as num?)?.toDouble() ?? 0.0;
    final activePct = (100.0 - wastePct).clamp(0.0, 100.0);
    final costTl = (summary['cost_tl'] as num?)?.toDouble() ?? 0.0;

    final treeDays = totalCo2G / (22000.0 / 365.0);
    final ecoText = treeDays >= 365
        ? '${(treeDays / 365).toStringAsFixed(2)} Ağaç-yıl'
        : '${treeDays.toStringAsFixed(1)} Ağaç-gün';

    // 33-Room / Campus Simulator Calculations
    final double loadW = _loadProfile == 'measured'
        ? _measuredAvgPowerW
        : double.tryParse(_loadProfile) ?? 360.0;
    const double annualHours = 8 * 220;
    final double totalAnnualKwh = _simRooms * (loadW / 1000.0) * annualHours;
    final double savedKwh = totalAnnualKwh * (_wastePct / 100.0);
    final double savedCo2Kg = savedKwh * 0.442;
    final double savedTrees = savedCo2Kg / 22.0;
    final double savedTl = savedKwh * 4.20;

    final String savedCo2Text = savedCo2Kg >= 1000
        ? '${(savedCo2Kg / 1000).toStringAsFixed(2)} ton/yıl'
        : '${savedCo2Kg.round()} kg/yıl';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. LAB 1 Röle Kontrol Kartı
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: _cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.lightbulb, color: Color(0xFFFBBF24), size: 22),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'LAB 1 Aydınlatma Röle Kontrolü',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'HiveMQ MQTT protokolü üzerinden LAB 1 (oda_06) aydınlatmasına gerçek zamanlı komut gönderin.',
                style: TextStyle(color: Colors.white60, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: _lightStatusColor.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  _lightStatusText,
                  style: TextStyle(
                    color: _lightStatusColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _sendingLight ? null : () => _handleLight(true),
                      icon: const Icon(Icons.lightbulb),
                      label: const Text('Işığı Aç'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed:
                          _sendingLight ? null : () => _handleLight(false),
                      icon: const Icon(Icons.lightbulb_outline),
                      label: const Text('Işığı Kapat'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        // 2. Karbon Ayak İzi Başlık + Dönem Seçimi
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Karbon Ayak İzi & Enerji Analizi',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'LAB 1 (oda_06) Simülasyon Profili (Mock) • ETKB 0.442 kg CO₂e/kWh',
                    style: TextStyle(color: Color(0xFF4ADE80), fontSize: 12),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Analizi Yenile',
              onPressed: _loading ? null : _loadAnalytics,
              icon: const Icon(Icons.refresh, color: Color(0xFF38BDF8)),
            ),
          ],
        ),

        const SizedBox(height: 12),

        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _rangeChip('24h', 'Son 24 Saat'),
            _rangeChip('7d', '7 Gün'),
            _rangeChip('15d', '15 Gün'),
            _rangeChip('all', 'Tümü (30G)'),
          ],
        ),

        const SizedBox(height: 14),

        // 4 KPI Kartı
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth < 680 ? 1 : 2;
            return GridView.count(
              crossAxisCount: cols,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: cols == 1 ? 2.8 : 2.3,
              children: [
                _kpiCard(
                  title: 'TOPLAM ENERJİ TÜKETİMİ',
                  value: _fmtEnergy(energyWh),
                  sub:
                      '$sampleCount örneklem • ${monitoredHours.toStringAsFixed(1)} saat izleme',
                  icon: Icons.bolt,
                  accent: const Color(0xFF38BDF8),
                ),
                _kpiCard(
                  title: 'TOPLAM KARBON SALIMI',
                  value: _fmtCo2(totalCo2G),
                  sub:
                      'Anlık hız: ${latestRate.toStringAsFixed(1)} g CO₂/sa (${latestPowerW.toStringAsFixed(0)} W)',
                  icon: Icons.public,
                  accent: const Color(0xFF60A5FA),
                ),
                _kpiCard(
                  title: 'BOŞ SINIF İSRAF KARBONU',
                  value: _fmtCo2(wasteCo2G),
                  sub: wastePct > 0
                      ? 'Toplam salımın %${wastePct.toStringAsFixed(1)}\'i sınıf boşken oluştu'
                      : 'Boş sınıfta açık kalan yük israfı yok (%0)',
                  icon: Icons.warning_amber_rounded,
                  accent: const Color(0xFFFBBF24),
                  highlightBorder:
                      const Color(0xFFF59E0B).withValues(alpha: 0.45),
                ),
                _kpiCard(
                  title: 'EKOLOJİK & MALİ KARŞILIK',
                  value: ecoText,
                  sub: 'Tahmini tüketim bedeli: ₺ ${costTl.toStringAsFixed(2)}',
                  icon: Icons.park,
                  accent: const Color(0xFF4ADE80),
                  highlightBorder:
                      const Color(0xFF22C55E).withValues(alpha: 0.4),
                ),
              ],
            );
          },
        ),

        const SizedBox(height: 16),

        // 3. Çift Modlu Karbon Grafiği (Trend & Eşik  <->  Sütun+Çizgi)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: _cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      _chartMode == 'trend'
                          ? 'Karbon Trendi & İsraf Eşik Analizi'
                          : 'Karbon Salımı & İsraf Oranı',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Tek tıkla geçiş düğmesi
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.12),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _chartModeButton('combo', '📊 Sütun+Çizgi'),
                    const SizedBox(width: 4),
                    _chartModeButton('trend', '📈 Trend & Eşik'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_chartMode == 'combo')
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      _LegendItem(
                        color: Color(0xFF4F93E6),
                        label: 'Toplam Karbon (g CO₂e) — Sol',
                      ),
                      _LegendItem(
                        color: Color(0xFFF97316),
                        label: 'İsraf Oranı (%) — Sağ',
                      ),
                    ],
                  ),
                ),
              SizedBox(
                width: double.infinity,
                height: _chartMode == 'trend' ? 275 : 235,
                child: CustomPaint(
                  painter: _chartMode == 'trend'
                      ? _TrendThresholdChartPainter(
                          series: series,
                          isHourly: _range == '24h',
                        )
                      : _ComboBarLineChartPainter(
                          series: series,
                        ),
                ),
              ),
              const SizedBox(height: 12),
              // Verimli vs İsraf Yatay Kırılım Çubuğu
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            '🟢 Verimli: %${activePct.toStringAsFixed(1)} (${_fmtCo2(activeCo2G)})',
                            style: const TextStyle(
                              color: Color(0xFF4ADE80),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '🟠 İsraf: %${wastePct.toStringAsFixed(1)} (${_fmtCo2(wasteCo2G)})',
                            style: const TextStyle(
                              color: Color(0xFFFB923C),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        height: 8,
                        child: Row(
                          children: [
                            Expanded(
                              flex: math.max(1, activePct.round()),
                              child: Container(
                                color: const Color(0xFF22C55E),
                              ),
                            ),
                            Expanded(
                              flex: math.max(1, wastePct.round()),
                              child: Container(
                                color: const Color(0xFFF97316),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'P = 220V × I(ACS712) × 0.95 • T.C. ETKB Ulusal Şebeke Faktörü (0.442 kg CO₂e/kWh)',
                style: TextStyle(color: Colors.white38, fontSize: 11),
              ),
            ],
          ),
        ),

        // 4. Oda Cihazları 7 Günlük Enerji Kırılımı (Yeni device_energy_log Tablosu)
        if (_roomEnergy != null &&
            (_roomEnergy!['devices'] as List?)?.isNotEmpty == true) ...[
          const SizedBox(height: 16),
          _buildRoomDevicesEnergyCard(_roomEnergy!),
        ],

        const SizedBox(height: 16),

        // 5. 33 Sınıf & Kampüs Yıllık Ölçekleme Simülatörü
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: _cardDecoration(
            borderColor: const Color(0xFF38BDF8).withValues(alpha: 0.3),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '4. Kat (33 Sınıf) & Kampüs Ölçekleme Simülatörü',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'LAB 1 ölçümünü referans alarak sistem tüm kat/fakülteye yayıldığında yıllık önlenebilir karbon etkisini hesaplayın.',
                style: TextStyle(color: Colors.white60, fontSize: 12.5),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _presetChip(1, '1 Pilot Sınıf'),
                  _presetChip(33, '33 Sınıf (4. Kat)'),
                  _presetChip(120, '120 Sınıf (Fakülte)'),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Yaygınlaştırılan Sınıf Sayısı',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  Text(
                    '$_simRooms Sınıf',
                    style: const TextStyle(
                      color: Color(0xFF38BDF8),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _simRooms.toDouble(),
                min: 1,
                max: 200,
                divisions: 199,
                activeColor: const Color(0xFF38BDF8),
                inactiveColor: Colors.white12,
                onChanged: (v) => setState(() => _simRooms = v.round()),
              ),
              const SizedBox(height: 6),
              const Text(
                'Sınıf Başına Kurulu Yük Profili',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: _loadProfile,
                dropdownColor: const Color(0xFF0F172A),
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: const Color(0xFF0F172A),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                ),
                items: [
                  const DropdownMenuItem(
                    value: '360',
                    child: Text('Standart Derslik (360 W — 10×36W LED)'),
                  ),
                  const DropdownMenuItem(
                    value: '1200',
                    child: Text('Bilgisayar / Elektronik Lab (1200 W)'),
                  ),
                  DropdownMenuItem(
                    value: 'measured',
                    child: Text(
                      'LAB 1 Simüle Ortalama (${_measuredAvgPowerW.toStringAsFixed(0)} W)',
                    ),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _loadProfile = val);
                },
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _userTouchedWaste
                        ? 'Önlenen İsraf Oranı (Manuel)'
                        : 'Önlenen Boş Sınıf İsraf Oranı',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  Text(
                    '%${_wastePct.round()}',
                    style: const TextStyle(
                      color: Color(0xFFFBBF24),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _wastePct,
                min: 5,
                max: 60,
                divisions: 55,
                activeColor: const Color(0xFFF59E0B),
                inactiveColor: Colors.white12,
                onChanged: (v) {
                  setState(() {
                    _userTouchedWaste = true;
                    _wastePct = v.roundToDouble();
                  });
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _simResultBox('Önlenen Karbon', savedCo2Text),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _simResultBox(
                      'Ağaç Eşdeğeri',
                      '${savedTrees.toStringAsFixed(1)} Ağaç',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _simResultBox(
                      'Mali Tasarruf',
                      '₺ ${savedTl.round()}/yıl',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _chartModeButton(String mode, String label) {
    final active = _chartMode == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => setState(() => _chartMode = mode),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: active
              ? const LinearGradient(
                  colors: [Color(0xFF3B82F6), Color(0xFF0284C7)],
                )
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : Colors.white60,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildRoomDevicesEnergyCard(Map<String, dynamic> roomEnergy) {
    final devices = (roomEnergy['devices'] as List?) ?? [];
    final summary = (roomEnergy['summary'] as Map?) ?? {};
    final room = (roomEnergy['room'] as Map?) ?? {};
    final roomName = (room['name'] ?? 'LAB 1').toString();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(
        borderColor: const Color(0xFF22C55E).withValues(alpha: 0.28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.electrical_services,
                  color: Color(0xFF38BDF8), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$roomName • Cihaz Bazlı 7 Günlük Tüketim',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Toplam: ${(summary['total_kwh'] ?? 0)} kWh • ${(summary['total_co2_kg'] ?? 0)} kg CO₂e',
            style: const TextStyle(color: Color(0xFF4ADE80), fontSize: 12),
          ),
          const SizedBox(height: 12),
          ...devices.whereType<Map>().map((dev) {
            final name = (dev['device_name'] ?? 'Cihaz').toString();
            final powerW = (dev['rated_power_w'] as num?)?.toInt() ?? 0;
            final kwh = (dev['total_kwh'] as num?)?.toDouble() ?? 0;
            final co2 = (dev['total_co2_kg'] as num?)?.toDouble() ?? 0;
            final logs = (dev['device_energy_log'] as List?) ?? [];
            final isSim = logs.isEmpty || (logs.last['is_simulated'] != false);

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.06),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$powerW W • ${isSim ? "Demo Simülasyon" : "Gerçek Sensör"}',
                          style: TextStyle(
                            color: isSim
                                ? Colors.white54
                                : const Color(0xFF4ADE80),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${kwh.toStringAsFixed(2)} kWh',
                        style: const TextStyle(
                          color: Color(0xFF38BDF8),
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${co2.toStringAsFixed(2)} kg CO₂e',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _rangeChip(String key, String label) {
    final active = _range == key;
    return ChoiceChip(
      label: Text(label),
      selected: active,
      onSelected: (_) {
        if (_range != key) {
          setState(() => _range = key);
          _loadAnalytics();
        }
      },
      selectedColor: const Color(0xFF0284C7),
      backgroundColor: const Color(0xFF0F172A),
      labelStyle: TextStyle(
        color: active ? Colors.white : Colors.white70,
        fontWeight: active ? FontWeight.bold : FontWeight.normal,
        fontSize: 12.5,
      ),
      side: BorderSide(
        color: active
            ? const Color(0xFF38BDF8)
            : Colors.white.withValues(alpha: 0.12),
      ),
    );
  }

  Widget _presetChip(int count, String label) {
    final active = _simRooms == count;
    return ChoiceChip(
      label: Text(label),
      selected: active,
      onSelected: (_) => setState(() => _simRooms = count),
      selectedColor: const Color(0xFF2563EB),
      backgroundColor: const Color(0xFF0F172A),
      labelStyle: TextStyle(
        color: active ? Colors.white : Colors.white70,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(
        color: active
            ? const Color(0xFF38BDF8)
            : Colors.white.withValues(alpha: 0.12),
      ),
    );
  }

  Widget _kpiCard({
    required String title,
    required String value,
    required String sub,
    required IconData icon,
    required Color accent,
    Color? highlightBorder,
  }) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: _cardDecoration(borderColor: highlightBorder),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              color: highlightBorder != null ? accent : Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            sub,
            style: const TextStyle(color: Colors.white54, fontSize: 11.5),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _simResultBox(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white54, fontSize: 10.5),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF4ADE80),
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

/// 1. Grafik: İki Panelli Karbon Trendi & Kırmızı/Yeşil Eşik Bantlı İsraf Grafiği
class _TrendThresholdChartPainter extends CustomPainter {
  final List<dynamic> series;
  final bool isHourly;

  _TrendThresholdChartPainter({
    required this.series,
    required this.isHourly,
  });

  List<double> _rollingAvg(List<double> arr, int win) {
    return List.generate(arr.length, (i) {
      final start = math.max(0, i - win + 1);
      double sum = 0;
      for (int j = start; j <= i; j++) {
        sum += arr[j];
      }
      return sum / (i - start + 1);
    });
  }

  String _fmtShort(double g) {
    if (g >= 1000) return '${(g / 1000).toStringAsFixed(1)}kg';
    return '${g.round()}g';
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset,
    TextStyle style, {
    TextAlign align = TextAlign.left,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout();
    double dx = offset.dx;
    if (align == TextAlign.center) dx -= tp.width / 2;
    if (align == TextAlign.right) dx -= tp.width;
    tp.paint(canvas, Offset(dx, offset.dy));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty) return;

    final count = series.length;
    final totals = <double>[];
    final wastePcts = <double>[];
    for (final raw in series) {
      final m = raw as Map;
      final act = (m['active_co2_g'] as num?)?.toDouble() ?? 0.0;
      final wst = (m['waste_co2_g'] as num?)?.toDouble() ?? 0.0;
      final tot = act + wst;
      totals.add(tot);
      wastePcts.add(tot > 0 ? (wst / tot) * 100.0 : 0.0);
    }

    final ma3 = _rollingAvg(wastePcts, 3);
    final ma7 = _rollingAvg(wastePcts, 7);

    const padL = 6.0;
    const padR = 42.0;
    final plotW = math.max(40.0, size.width - padL - padR);

    const topY0 = 18.0;
    final topH = size.height * 0.31;
    final topY1 = topY0 + topH;

    final midLegendY = topY1 + 12.0;
    final botY0 = midLegendY + 18.0;
    final botH = math.max(60.0, size.height - botY0 - 26.0);
    final botY1 = botY0 + botH;

    final rawMaxCo2 = totals.reduce(math.max);
    final topMax = math.max(25.0, rawMaxCo2 * 1.15);
    final rawMaxPct = wastePcts.reduce(math.max);
    final oscMax = rawMaxPct > 60 ? 100.0 : 60.0;

    double xOf(int i) =>
        count == 1 ? padL + plotW / 2 : padL + (i / (count - 1)) * plotW;
    double yTopOf(double v) => topY1 - (v / topMax).clamp(0.0, 1.0) * topH;
    double yBotOf(double p) => botY1 - (p / oscMax).clamp(0.0, 1.0) * botH;

    // Üst başlık
    _drawText(
      canvas,
      'KARBON SALIMI • g CO₂e',
      const Offset(padL, 0),
      const TextStyle(
        color: Color(0xFF94A3B8),
        fontSize: 9,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
      ),
    );

    final gridPaint = Paint()
      ..color = const Color(0xFF475569).withValues(alpha: 0.35)
      ..strokeWidth = 1;

    for (int t = 0; t <= 3; t++) {
      final frac = t / 3;
      final y = topY1 - frac * topH;
      canvas.drawLine(Offset(padL, y), Offset(padL + plotW, y), gridPaint);
      _drawText(
        canvas,
        _fmtShort(topMax * frac),
        Offset(padL + plotW + 5, y - 5),
        const TextStyle(color: Color(0xFF94A3B8), fontSize: 8.5),
      );
    }

    // Üst panel alan dolgusu ve ana trend çizgisi
    final topLinePath = Path();
    final topAreaPath = Path();
    for (int i = 0; i < count; i++) {
      final pt = Offset(xOf(i), yTopOf(totals[i]));
      if (i == 0) {
        topLinePath.moveTo(pt.dx, pt.dy);
        topAreaPath.moveTo(pt.dx, topY1);
        topAreaPath.lineTo(pt.dx, pt.dy);
      } else {
        topLinePath.lineTo(pt.dx, pt.dy);
        topAreaPath.lineTo(pt.dx, pt.dy);
      }
    }
    topAreaPath.lineTo(xOf(count - 1), topY1);
    topAreaPath.close();

    final areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFF38BDF8).withValues(alpha: 0.24),
          const Color(0xFF38BDF8).withValues(alpha: 0.01),
        ],
      ).createShader(Rect.fromLTWH(padL, topY0, plotW, topH));
    canvas.drawPath(topAreaPath, areaPaint);

    canvas.drawPath(
      topLinePath,
      Paint()
        ..color = const Color(0xFFE2E8F0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeJoin = StrokeJoin.round,
    );

    // Orta Lejant (Anlık İsraf, MA-3, MA-7)
    _drawText(
      canvas,
      '— İsraf %${wastePcts.last.toStringAsFixed(1)}',
      Offset(padL, midLegendY),
      const TextStyle(
        color: Color(0xFFFBBF24),
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
      ),
    );
    _drawText(
      canvas,
      '— MA-3 %${ma3.last.toStringAsFixed(1)}',
      Offset(padL + 90, midLegendY),
      const TextStyle(
        color: Color(0xFF60A5FA),
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
      ),
    );
    _drawText(
      canvas,
      '— MA-7 %${ma7.last.toStringAsFixed(1)}',
      Offset(padL + 178, midLegendY),
      const TextStyle(
        color: Color(0xFFC084FC),
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
      ),
    );

    // Alt Panel Kırmızı (Kritik > %30) & Yeşil (İdeal < %15) Bantlar
    final yCrit = yBotOf(30);
    final yIdeal = yBotOf(15);

    canvas.drawRect(
      Rect.fromLTRB(padL, botY0, padL + plotW, yCrit),
      Paint()..color = const Color(0xFFEF4444).withValues(alpha: 0.14),
    );
    canvas.drawRect(
      Rect.fromLTRB(padL, yIdeal, padL + plotW, botY1),
      Paint()..color = const Color(0xFF22C55E).withValues(alpha: 0.13),
    );

    canvas.drawLine(
      Offset(padL, yCrit),
      Offset(padL + plotW, yCrit),
      Paint()
        ..color = const Color(0xFFF87171).withValues(alpha: 0.55)
        ..strokeWidth = 1,
    );
    canvas.drawLine(
      Offset(padL, yIdeal),
      Offset(padL + plotW, yIdeal),
      Paint()
        ..color = const Color(0xFF4ADE80).withValues(alpha: 0.55)
        ..strokeWidth = 1,
    );
    canvas.drawLine(
      Offset(padL, botY1),
      Offset(padL + plotW, botY1),
      Paint()
        ..color = const Color(0xFF475569)
        ..strokeWidth = 1,
    );

    _drawText(
      canvas,
      'KRİTİK İSRAF > %30',
      Offset(padL + 4, botY0 + 3),
      const TextStyle(
        color: Color(0xFFFCA5A5),
        fontSize: 8,
        fontWeight: FontWeight.w800,
      ),
    );
    _drawText(
      canvas,
      'İDEAL < %15',
      Offset(padL + 4, botY1 - 12),
      const TextStyle(
        color: Color(0xFF86EFAC),
        fontSize: 8,
        fontWeight: FontWeight.w800,
      ),
    );

    _drawText(
      canvas,
      '${oscMax.round()}%',
      Offset(padL + plotW + 5, botY0 - 4),
      const TextStyle(color: Color(0xFF94A3B8), fontSize: 8.5),
    );
    _drawText(
      canvas,
      '30%',
      Offset(padL + plotW + 5, yCrit - 5),
      const TextStyle(
        color: Color(0xFFFCA5A5),
        fontSize: 8.5,
        fontWeight: FontWeight.w700,
      ),
    );
    _drawText(
      canvas,
      '15%',
      Offset(padL + plotW + 5, yIdeal - 5),
      const TextStyle(
        color: Color(0xFF86EFAC),
        fontSize: 8.5,
        fontWeight: FontWeight.w700,
      ),
    );
    _drawText(
      canvas,
      '0%',
      Offset(padL + plotW + 5, botY1 - 6),
      const TextStyle(color: Color(0xFF94A3B8), fontSize: 8.5),
    );

    void drawSeriesLine(List<double> vals, Color color, double width) {
      final path = Path();
      for (int i = 0; i < vals.length; i++) {
        final pt = Offset(xOf(i), yBotOf(vals[i]));
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round,
      );
    }

    drawSeriesLine(ma7, const Color(0xFFA855F7), 1.5);
    drawSeriesLine(wastePcts, const Color(0xFFF59E0B), 1.7);
    drawSeriesLine(ma3, const Color(0xFF3B82F6), 2.2);

    // X Ekseni etiketleri
    final xStep = count >= 24 ? 5 : (count >= 14 ? 3 : 1);
    for (int i = 0; i < count; i++) {
      if (i % xStep == 0 || i == count - 1) {
        final lbl = ((series[i] as Map)['label'] ?? '').toString();
        _drawText(
          canvas,
          lbl,
          Offset(xOf(i), botY1 + 6),
          const TextStyle(color: Color(0xFF94A3B8), fontSize: 8.5),
          align: TextAlign.center,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendThresholdChartPainter oldDelegate) => true;
}

/// 2. Grafik: Çift Eksenli Kombinasyon (Mavi Sütun + Turuncu Çizgi ve Veri Etiketleri)
class _ComboBarLineChartPainter extends CustomPainter {
  final List<dynamic> series;

  _ComboBarLineChartPainter({required this.series});

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset,
    TextStyle style, {
    TextAlign align = TextAlign.left,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout();
    double dx = offset.dx;
    if (align == TextAlign.center) dx -= tp.width / 2;
    if (align == TextAlign.right) dx -= tp.width;
    tp.paint(canvas, Offset(dx, offset.dy));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty) return;

    final count = series.length;
    final totals = <double>[];
    final wastePcts = <double>[];
    for (final raw in series) {
      final m = raw as Map;
      final act = (m['active_co2_g'] as num?)?.toDouble() ?? 0.0;
      final wst = (m['waste_co2_g'] as num?)?.toDouble() ?? 0.0;
      final tot = act + wst;
      totals.add(tot);
      wastePcts.add(tot > 0 ? (wst / tot) * 100.0 : 0.0);
    }

    const padL = 38.0;
    const padR = 36.0;
    const padT = 18.0;
    const padB = 26.0;
    final plotW = math.max(40.0, size.width - padL - padR);
    final plotH = math.max(60.0, size.height - padT - padB);
    final baseY = padT + plotH;

    final scaleMaxCo2 = math.max(25.0, totals.reduce(math.max) * 1.15);
    final scaleMaxPct =
        math.min(100.0, math.max(40.0, wastePcts.reduce(math.max) * 1.2));

    final gridPaint = Paint()
      ..color = const Color(0xFF475569).withValues(alpha: 0.38)
      ..strokeWidth = 1;

    for (int t = 0; t <= 4; t++) {
      final frac = t / 4;
      final y = baseY - frac * plotH;
      canvas.drawLine(Offset(padL, y), Offset(padL + plotW, y), gridPaint);
      _drawText(
        canvas,
        '${(scaleMaxCo2 * frac).round()}',
        Offset(padL - 5, y - 5),
        const TextStyle(color: Color(0xFF94A3B8), fontSize: 8.5),
        align: TextAlign.right,
      );
      _drawText(
        canvas,
        '${(scaleMaxPct * frac).round()}%',
        Offset(padL + plotW + 5, y - 5),
        const TextStyle(color: Color(0xFFFB923C), fontSize: 8.5),
      );
    }

    final stepX = plotW / count;
    final barW = (stepX * 0.48).clamp(5.0, 26.0);
    final xStep = count >= 24 ? 4 : (count >= 14 ? 3 : 1);
    final dotLabelStep = count >= 20 ? 4 : (count >= 12 ? 2 : 1);

    final linePath = Path();
    final dotOffsets = <Offset>[];

    for (int i = 0; i < count; i++) {
      final cx = padL + stepX * (i + 0.5);
      final barH = math.max(2.0, (totals[i] / scaleMaxCo2) * plotH);
      final barRect = RRect.fromRectAndCorners(
        Rect.fromLTWH(cx - barW / 2, baseY - barH, barW, barH),
        topLeft: const Radius.circular(3),
        topRight: const Radius.circular(3),
      );
      final barPaint = Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF60A5FA), Color(0xFF2563EB)],
        ).createShader(barRect.outerRect);
      canvas.drawRRect(barRect, barPaint);

      if (count <= 10) {
        _drawText(
          canvas,
          '${totals[i].round()}',
          Offset(cx, baseY - 12),
          const TextStyle(
            color: Colors.white,
            fontSize: 8.5,
            fontWeight: FontWeight.w700,
          ),
          align: TextAlign.center,
        );
      }

      final ly = baseY - (wastePcts[i] / scaleMaxPct).clamp(0.0, 1.0) * plotH;
      final pt = Offset(cx, ly);
      dotOffsets.add(pt);
      if (i == 0) {
        linePath.moveTo(pt.dx, pt.dy);
      } else {
        linePath.lineTo(pt.dx, pt.dy);
      }

      if (i % xStep == 0 || i == count - 1) {
        final lbl = ((series[i] as Map)['label'] ?? '').toString();
        _drawText(
          canvas,
          lbl,
          Offset(cx, baseY + 6),
          const TextStyle(color: Color(0xFF94A3B8), fontSize: 8.5),
          align: TextAlign.center,
        );
      }
    }

    canvas.drawPath(
      linePath,
      Paint()
        ..color = const Color(0xFFF97316)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round,
    );

    final dotFill = Paint()..color = const Color(0xFFF97316);
    final dotStroke = Paint()
      ..color = const Color(0xFF0F172A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    for (int i = 0; i < dotOffsets.length; i++) {
      final pt = dotOffsets[i];
      canvas.drawCircle(pt, 3.8, dotFill);
      canvas.drawCircle(pt, 3.8, dotStroke);

      if (i % dotLabelStep == 0 || i == count - 1) {
        _drawText(
          canvas,
          '${wastePcts[i].toStringAsFixed(0)}%',
          Offset(pt.dx, math.max(2, pt.dy - 14)),
          const TextStyle(
            color: Color(0xFFFDBA74),
            fontSize: 8.5,
            fontWeight: FontWeight.w800,
          ),
          align: TextAlign.center,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ComboBarLineChartPainter oldDelegate) => true;
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendItem({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 11.5),
        ),
      ],
    );
  }
}
