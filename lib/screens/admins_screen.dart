import 'package:flutter/material.dart';
import '../services/admin_session_service.dart';

class AdminsScreen extends StatefulWidget {
  final VoidCallback onSessionExpired;

  const AdminsScreen({
    super.key,
    required this.onSessionExpired,
  });

  @override
  State<AdminsScreen> createState() => _AdminsScreenState();
}

class _AdminsScreenState extends State<AdminsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _admins = [];
  int? _currentId;

  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  String _selectedRole = 'admin';
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _loadAdmins();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAdmins() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final data = await AdminSessionService.instance.fetchAdmins();
      if (!mounted) return;
      if (data['ok'] == true) {
        final rawList = (data['admins'] as List?) ?? [];
        setState(() {
          _admins = rawList
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _currentId = (data['current_id'] as num?)?.toInt();
          _loading = false;
        });
      } else {
        setState(() {
          _error = (data['error'] ?? 'Yönetici listesi alınamadı.').toString();
          _loading = false;
        });
      }
    } on SessionExpiredException {
      widget.onSessionExpired();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Sunucu bağlantı hatası.';
        _loading = false;
      });
    }
  }

  Future<void> _createAdmin() async {
    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (name.length < 2 || email.isEmpty || password.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ad Soyad, geçerli e-posta ve en az 6 haneli şifre girin.'),
        ),
      );
      return;
    }

    setState(() => _creating = true);
    try {
      final res = await AdminSessionService.instance.createAdmin(
        fullName: name,
        email: email,
        password: password,
        role: _selectedRole,
      );
      if (!mounted) return;
      if (res['ok'] == true) {
        _nameCtrl.clear();
        _emailCtrl.clear();
        _passwordCtrl.clear();
        setState(() => _selectedRole = 'admin');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Yeni yönetici hesabı oluşturuldu.'),
            backgroundColor: Color(0xFF16A34A),
          ),
        );
        await _loadAdmins();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text((res['error'] ?? 'Hesap oluşturulamadı.').toString()),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } on SessionExpiredException {
      widget.onSessionExpired();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sunucu bağlantı hatası.')),
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _confirmDelete(int id, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text(
          'Yönetici Hesabını Sil',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          '"$name" adlı yönetici hesabını silmek istediğinize emin misiniz?',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Sil', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final res = await AdminSessionService.instance.deleteAdmin(id);
      if (!mounted) return;
      if (res['ok'] == true) {
        await _loadAdmins();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text((res['error'] ?? 'Silinemedi.').toString()),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } on SessionExpiredException {
      widget.onSessionExpired();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sunucu bağlantı hatası.')),
        );
      }
    }
  }

  InputDecoration _fieldDeco(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.white54),
      prefixIcon: Icon(icon, color: Colors.white54, size: 20),
      filled: true,
      fillColor: const Color(0xFF0F172A),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF38BDF8)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF020617),
      appBar: AppBar(
        backgroundColor: const Color(0xFF020617),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Yönetici Hesapları',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Color(0xFF38BDF8)),
            onPressed: _loadAdmins,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Yeni Yönetici Ekleme Kartı
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(20),
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Yeni Yönetici Hesabı Ekle',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Hesaplar doğrudan Supabase admin_users tablosuna güvenli hash ile kaydedilir.',
                        style: TextStyle(color: Colors.white60, fontSize: 12.5),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _nameCtrl,
                        style: const TextStyle(color: Colors.white),
                        decoration:
                            _fieldDeco('Ad Soyad', Icons.person_outline),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        style: const TextStyle(color: Colors.white),
                        decoration:
                            _fieldDeco('E-posta Adresi', Icons.email_outlined),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _passwordCtrl,
                        obscureText: true,
                        style: const TextStyle(color: Colors.white),
                        decoration: _fieldDeco(
                          'Başlangıç Şifresi (en az 6 karakter)',
                          Icons.lock_outline,
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedRole,
                        dropdownColor: const Color(0xFF0F172A),
                        style: const TextStyle(color: Colors.white),
                        decoration: _fieldDeco(
                          'Yetki Seviyesi',
                          Icons.admin_panel_settings_outlined,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'admin',
                            child: Text('Yönetici (Admin)'),
                          ),
                          DropdownMenuItem(
                            value: 'super_admin',
                            child: Text('Ana Yönetici (Super Admin)'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _selectedRole = v);
                        },
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: _creating ? null : _createAdmin,
                          icon: _creating
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.black,
                                  ),
                                )
                              : const Icon(Icons.person_add_alt_1),
                          label: Text(
                            _creating
                                ? 'Oluşturuluyor...'
                                : 'Yönetici Hesabını Oluştur',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF38BDF8),
                            foregroundColor: Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                const Text(
                  'Kayıtlı Yönetici Hesapları',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),

                if (_loading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child:
                          CircularProgressIndicator(color: Color(0xFF38BDF8)),
                    ),
                  )
                else if (_error != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.redAccent.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  )
                else
                  ..._admins.map((admin) {
                    final id = (admin['id'] as num?)?.toInt();
                    final fullName = (admin['full_name'] ?? 'Yönetici').toString();
                    final email = (admin['email'] ?? '').toString();
                    final isSuper = admin['role'] == 'super_admin';
                    final isSelf = id != null && id == _currentId;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isSuper
                              ? const Color(0xFF38BDF8).withValues(alpha: 0.35)
                              : Colors.white.withValues(alpha: 0.08),
                        ),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: isSuper
                                ? const Color(0xFF0284C7)
                                : const Color(0xFF334155),
                            child: Text(
                              fullName.isNotEmpty
                                  ? fullName.substring(0, 1).toUpperCase()
                                  : 'Y',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        fullName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (isSelf) ...[
                                      const SizedBox(width: 6),
                                      const Text(
                                        '(Siz)',
                                        style: TextStyle(
                                          color: Color(0xFF38BDF8),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  email,
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12.5,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSuper
                                        ? const Color(0xFF38BDF8)
                                            .withValues(alpha: 0.16)
                                        : Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    isSuper ? 'Ana Yönetici' : 'Yönetici',
                                    style: TextStyle(
                                      color: isSuper
                                          ? const Color(0xFF38BDF8)
                                          : Colors.white70,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!isSelf && id != null)
                            IconButton(
                              tooltip: 'Yöneticiyi Sil',
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.redAccent,
                              ),
                              onPressed: () => _confirmDelete(id, fullName),
                            ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
