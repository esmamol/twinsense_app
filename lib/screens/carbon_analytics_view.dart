import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/admin_session_service.dart';

class CarbonAnalyticsView extends StatefulWidget {
  final Future<void> Function(bool turnOn) onToggleLight;
  final VoidCallback onSessionExpired;

  const CarbonAnalyticsView({
    super.key,
    required this.onToggleLight,
    required this.onSessionExpired,
  });

  @override
  State<CarbonAnalyticsView> createState() => _CarbonAnalyticsViewState();
}

class _CarbonAnalyticsViewState extends State<CarbonAnalyticsView> {
  String _range = '7d';
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _analytics;

  int _simRooms = 33;
  String _loadProfile = '360'; // '360', '1200', 'measured'
  double _wastePct = 20;
  double _measuredAvgPowerW = 110.0;
  bool _userTouchedWaste = false;
  bool _sendingLight = false;
  String _lightStatusText = 'Durum: Komut Bekleniyor';
  Color _lightStatusColor = Colors.white70;

  @override
  void initState() {
    super.initState();
    _loadAnalytics();
  }

  Future<void> _loadAnalytics() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final data =
          await AdminSessionService.instance.fetchCarbonAnalytics(_range);
      if (!mounted) return;
      if (data == null) {
        setState(() {
          _loading = false;
          _error = 'Karbon analitiği verisi alınamadı.';
        });
        return;
      }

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
    } on SessionExpiredException {
      widget.onSessionExpired();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Sunucuya bağlanılamadı.';
      });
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
    final latestRate =
        (summary['latest_co2_rate_g_per_h'] as num?)?.toDouble() ?? 0.0;
    final latestPowerW = (summary['latest_power_w'] as num?)?.toDouble() ?? 0.0;
    final wasteCo2G = (summary['waste_co2_g'] as num?)?.toDouble() ?? 0.0;
    final wastePct = (summary['waste_ratio_pct'] as num?)?.toDouble() ?? 0.0;
    final costTl = (summary['cost_tl'] as num?)?.toDouble() ?? 0.0;

    final treeDays = totalCo2G / (22000.0 / 365.0);
    final ecoText = treeDays >= 365
        ? '${(treeDays / 365).toStringAsFixed(2)} Ağaç-yıl'
        : '${treeDays.toStringAsFixed(2)} Ağaç-gün';

    // 33-Room / Campus Simulator Calculations (same as index.html)
    final double loadW = _loadProfile == 'measured'
        ? _measuredAvgPowerW
        : double.tryParse(_loadProfile) ?? 360.0;
    const double annualHours = 8 * 220; // 1760 saat/yıl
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
                    'Pilot Sınıf: LAB 1 (oda_06) • ETKB 0.442 kg CO₂e/kWh',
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
            _rangeChip('all', 'Tümü'),
          ],
        ),

        const SizedBox(height: 14),

        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: CircularProgressIndicator(color: Color(0xFF38BDF8)),
            ),
          )
        else if (_error != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: _cardDecoration(
              borderColor: Colors.redAccent.withValues(alpha: 0.4),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline, color: Colors.redAccent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
                TextButton(
                  onPressed: _loadAnalytics,
                  child: const Text('Tekrar Dene'),
                ),
              ],
            ),
          )
        else ...[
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
                        '$sampleCount ölçüm • ${monitoredHours.toStringAsFixed(2)} saat izleme',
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

          // Karbon Salım Kırılımı (Stacked Bar Chart)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: _cardDecoration(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Karbon Salım Kırılımı',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    _LegendItem(
                      color: Color(0xFF22C55E),
                      label: 'Verimli Kullanım (Sınıf Dolu)',
                    ),
                    _LegendItem(
                      color: Color(0xFFF97316),
                      label: 'İsraf Karbonu (Boş Sınıf)',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _buildStackedChart(series),
                const SizedBox(height: 10),
                const Text(
                  'P = 220V × I(ACS712) × 0.95 • T.C. ETKB Ulusal Şebeke Faktörü (0.442 kg CO₂e/kWh)',
                  style: TextStyle(color: Colors.white38, fontSize: 11),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 33 Sınıf & Kampüs Yıllık Ölçekleme Simülatörü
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
                        'LAB 1 Ölçülen Ortalama (${_measuredAvgPowerW.toStringAsFixed(0)} W)',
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
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 13),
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
                      child: _simResultBox(
                        'Önlenen Karbon',
                        savedCo2Text,
                      ),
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
      ],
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

  Widget _buildStackedChart(List<dynamic> series) {
    if (series.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: Text(
            'Seçilen aralıkta henüz karbon verisi bulunmuyor.',
            style: TextStyle(color: Colors.white54, fontSize: 13),
          ),
        ),
      );
    }

    final visible =
        series.length > 14 ? series.sublist(series.length - 14) : series;
    double maxVal = 0.001;
    for (final item in visible) {
      if (item is Map) {
        final tot = ((item['active_co2_g'] as num?)?.toDouble() ?? 0) +
            ((item['waste_co2_g'] as num?)?.toDouble() ?? 0);
        maxVal = math.max(maxVal, tot);
      }
    }

    return SizedBox(
      height: 175,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: visible.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, idx) {
          final item = visible[idx] as Map;
          final act = (item['active_co2_g'] as num?)?.toDouble() ?? 0.0;
          final wst = (item['waste_co2_g'] as num?)?.toDouble() ?? 0.0;
          final label = (item['label'] ?? '').toString();

          const double maxBarH = 128.0;
          final double actH = (act / maxVal).clamp(0.0, 1.0) * maxBarH;
          final double wstH = (wst / maxVal).clamp(0.0, 1.0) * maxBarH;

          return Tooltip(
            message:
                '$label\nVerimli: ${act.toStringAsFixed(2)} g\nİsraf: ${wst.toStringAsFixed(2)} g CO₂e',
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Container(
                  width: 24,
                  height: maxBarH,
                  alignment: Alignment.bottomCenter,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(6),
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (wstH > 0)
                        Container(
                          width: 24,
                          height: math.max(2, wstH),
                          decoration: const BoxDecoration(
                            color: Color(0xFFF97316),
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(4),
                            ),
                          ),
                        ),
                      if (actH > 0)
                        Container(
                          width: 24,
                          height: math.max(2, actH),
                          color: const Color(0xFF22C55E),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: const TextStyle(color: Colors.white60, fontSize: 10.5),
                ),
              ],
            ),
          );
        },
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
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    );
  }
}
