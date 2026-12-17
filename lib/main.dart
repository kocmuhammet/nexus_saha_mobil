import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'firebase_options.dart';
import 'models/nexus_models.dart';
import 'providers/nexus_providers.dart';
import 'services/notification_service.dart';

void main() async {
  WidgetsBinding widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  FlutterNativeSplash.remove();
  runApp(const ProviderScope(child: NexusSahaApp()));
}

/// Görev devralındığı anda yeniden başlatmaya gerek kalmadan anlık etiketleme sağlar.
final localAssigneesProvider = StateProvider((ref) => <String, dynamic>{});

/// Rapor bazında görevi devralan personellerin isim ve sicil bilgilerini canlı dinler.
final reportAssigneesProvider = StreamProvider((ref) {
  return FirebaseFirestore.instance
      .collection('nexus_reports')
      .snapshots(includeMetadataChanges: true)
      .map((snap) {
    final map = <String, dynamic>{};
    for (final doc in snap.docs) {
      final data = doc.data();
      final rawList = data['assignedNames'];
      if (rawList is List && rawList.isNotEmpty) {
        map[doc.id] = rawList
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList();
      } else if (data['assignedTo'] != null &&
          data['assignedTo'].toString().trim().isNotEmpty) {
        map[doc.id] = [data['assignedTo'].toString().trim()];
      }
    }
    return map;
  });
});

/// Firestore verisi ile anlık yerel devralma bilgisini birleştirir ve sicil numarasını ekler.
List<String> _resolveReportAssignees({
  required String reportId,
  required Map<String, dynamic> remoteMap,
  required Map<String, dynamic> localMap,
  required List<AppUser> allUsers,
}) {
  final remoteRaw = remoteMap[reportId];
  final localRaw = localMap[reportId];

  final combined = <String>[
    if (remoteRaw is List) ...remoteRaw.map((e) => e.toString()),
    if (localRaw is List) ...localRaw.map((e) => e.toString()),
  ];

  final result = <String>[];
  for (final raw in combined) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;

    String formatted = trimmed;
    if (!trimmed.contains('•')) {
      for (final u in allUsers) {
        if (u.fullName.trim() == trimmed && u.badgeNo.trim().isNotEmpty) {
          formatted = '${u.fullName.trim()} • ${u.badgeNo.trim()}';
          break;
        }
      }
    }

    if (!result.contains(formatted)) {
      result.add(formatted);
    }
  }
  return result;
}

Color _moduleColor(String mod) {
  switch (mod) {
    case 'm1':
      return const Color(0xFF1D4ED8);
    case 'm2':
      return const Color(0xFF047857);
    case 'm3':
      return const Color(0xFFB91C1C);
    case 'm4':
      return const Color(0xFF0E7490);
    default:
      return const Color(0xFF334155);
  }
}

class NexusSahaApp extends ConsumerWidget {
  const NexusSahaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authStateProvider);

    return MaterialApp(
      title: 'Nexus Saha',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0F172A),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF1F5F9),
        useMaterial3: true,
      ),
      home: authState.when(
        data: (user) => user != null ? const DashboardScreen() : const LoginScreen(),
        loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (e, _) => Scaffold(body: Center(child: Text('Bağlantı hatası: $e'))),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  Future<void> _login() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _emailCtrl.text.trim(),
        password: _passCtrl.text.trim(),
      );
    } on FirebaseAuthException catch (e) {
      setState(() => _error = e.message ?? 'Giriş yapılamadı.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Card(
            elevation: 8,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Image.asset(
                      'assets/icon/nexus_logo.png',
                      width: 84,
                      height: 84,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'NEXUS SAHA',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Karar Destek & Saha Operasyon Terminali',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.blueGrey, fontSize: 13),
                  ),
                  const SizedBox(height: 24),
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Personel E-posta',
                      prefixIcon: Icon(Icons.alternate_email),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _passCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Şifre',
                      prefixIcon: Icon(Icons.lock_outline),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 13)),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _loading ? null : _login,
                      child: _loading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : const Text('Sisteme Giriş Yap', style: TextStyle(fontSize: 16)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  String? _listeningUserKey;

  Future<void> _openReportById(String reportId) async {
    final doc = await FirebaseFirestore.instance
        .collection('nexus_reports')
        .doc(reportId)
        .get();
    if (doc.exists && mounted) {
      final report = NexusReport.fromFirestore(doc);
      final currentRole = ref.read(userProfileProvider).value?.role;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ReportDetailScreen(
            report: report,
            accentColor: _moduleColor(report.module),
            isAdmin: currentRole == 'admin',
          ),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    NotificationService.instance.init(onTapReport: _openReportById);
    NotificationService.instance.consumeInitialReportId().then((reportId) {
      if (reportId != null) _openReportById(reportId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileProvider);

    return profileAsync.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Profil hatası: $e'))),
      data: (profile) {
        if (profile == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Nexus Saha')),
            body: const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Firestore "users" koleksiyonunda bu UID için rol kaydı bulunamadı.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }

        final userKey = '${profile.uid}_${profile.role}';
        if (_listeningUserKey != userKey) {
          _listeningUserKey = userKey;
          NotificationService.instance.startListeningForUser(profile);
        }

        final isAdmin = profile.role == 'admin';

        if (isAdmin) {
          return DefaultTabController(
            length: 2,
            child: Scaffold(
              appBar: _buildAppBar(context, profile, showTabs: true),
              body: TabBarView(
                children: [
                  _ReportsTab(profile: profile),
                  const _UserManagementTab(),
                ],
              ),
            ),
          );
        }

        return Scaffold(
          appBar: _buildAppBar(context, profile, showTabs: false),
          body: _ReportsTab(profile: profile),
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, AppUser profile, {required bool showTabs}) {
    final shortRole = profile.role == 'admin'
        ? 'Admin'
        : profile.roleLabel.replaceAll(' Personeli', '').replaceAll(' Operatörü', '');

    return AppBar(
      backgroundColor: const Color(0xFF0F172A),
      foregroundColor: Colors.white,
      titleSpacing: 10,
      title: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.asset(
              'assets/icon/nexus_logo.png',
              width: 28,
              height: 28,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'Nexus Saha',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => _ProfileSheet(user: profile),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 12,
                        backgroundColor: const Color(0xFF38BDF8),
                        child: Text(
                          profile.fullName.isNotEmpty ? profile.fullName[0].toUpperCase() : 'N',
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${profile.fullName} • ${profile.badgeNo}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 11,
                              ),
                            ),
                            Text(
                              shortRole,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF7DD3FC),
                                fontSize: 9.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(Icons.keyboard_arrow_down, size: 15, color: Colors.white70),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottom: showTabs
          ? const TabBar(
              indicatorColor: Color(0xFF38BDF8),
              indicatorWeight: 3,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white60,
              tabs: [
                Tab(icon: Icon(Icons.analytics_outlined), text: 'Operasyonlar'),
                Tab(icon: Icon(Icons.manage_accounts_outlined), text: 'Personel Yönetimi'),
              ],
            )
          : null,
    );
  }
}

/// 1. SEKME: DURUM FİLTRELİ (YENİ GÖREVLER / SAHADA / TAMAMLANAN) OPERASYON LİSTESİ
class _ReportsTab extends ConsumerStatefulWidget {
  final AppUser profile;
  const _ReportsTab({required this.profile});

  @override
  ConsumerState<_ReportsTab> createState() => _ReportsTabState();
}

class _ReportsTabState extends ConsumerState<_ReportsTab> {
  // 'aktif' -> sadece yeni | 'sahada' -> sadece sahada | 'tamamlandi' -> sadece tamamlananlar
  String _statusFilter = 'aktif';

  IconData _moduleIcon(String mod) {
    switch (mod) {
      case 'm1':
        return Icons.local_shipping_rounded;
      case 'm2':
        return Icons.route_rounded;
      case 'm3':
        return Icons.emergency_share_rounded;
      case 'm4':
        return Icons.ac_unit_rounded;
      default:
        return Icons.analytics_rounded;
    }
  }

  Future<void> _confirmDeleteReport(BuildContext context, NexusReport report) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Raporu Sil'),
        content: Text('"${report.title}" raporunu kalıcı olarak silmek istediğinize emin misiniz?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('İptal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await FirebaseFirestore.instance.collection('nexus_reports').doc(report.id).delete();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Rapor kalıcı olarak silindi.')),
        );
      }
    }
  }

  Future<void> _confirmClearCompleted(
    BuildContext context,
    List<NexusReport> completedReports,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tamamlandıları Temizle'),
        content: Text(
          'Tamamlandı durumundaki ${completedReports.length} adet rapor kalıcı olarak silinecek. Onaylıyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Tümünü Sil'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final batch = FirebaseFirestore.instance.batch();
      final col = FirebaseFirestore.instance.collection('nexus_reports');
      for (final r in completedReports) {
        batch.delete(col.doc(r.id));
      }
      await batch.commit();

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${completedReports.length} tamamlanan rapor temizlendi.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final reportsAsync = ref.watch(liveReportsProvider);
    final remoteAssigneesMap =
        ref.watch(reportAssigneesProvider).value ?? const <String, dynamic>{};
    final localAssigneesMap = ref.watch(localAssigneesProvider);
    final allUsers = ref.watch(allUsersProvider).value ?? const <AppUser>[];
    final selectedModuleFilter = ref.watch(moduleFilterProvider);
    final isAdmin = widget.profile.role == 'admin';

    return reportsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Akış hatası: $e')),
      data: (reports) {
        final moduleFiltered = (!isAdmin || selectedModuleFilter == 'tumu')
            ? reports
            : reports.where((r) => r.module == selectedModuleFilter).toList();

        // Sadece 'yeni' durumundaki (sahada veya tamamlandi olmayan) görevleri say ve listele
        final activeCount = moduleFiltered
            .where((r) => r.status != 'sahada' && r.status != 'tamamlandi')
            .length;
        final sahadaCount = moduleFiltered.where((r) => r.status == 'sahada').length;
        final completedList = moduleFiltered.where((r) => r.status == 'tamamlandi').toList();
        final completedCount = completedList.length;

        List<NexusReport> visibleList;
        if (_statusFilter == 'sahada') {
          visibleList = moduleFiltered.where((r) => r.status == 'sahada').toList();
        } else if (_statusFilter == 'tamamlandi') {
          visibleList = completedList;
        } else {
          visibleList = moduleFiltered
              .where((r) => r.status != 'sahada' && r.status != 'tamamlandi')
              .toList();
        }

        visibleList.sort((a, b) {
          final ta = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final tb = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return tb.compareTo(ta);
        });

        return Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      _StatusFilterTab(
                        label: 'Yeni Görevler',
                        count: activeCount,
                        icon: Icons.bolt_rounded,
                        color: const Color(0xFF0F172A),
                        selected: _statusFilter == 'aktif',
                        onTap: () => setState(() => _statusFilter = 'aktif'),
                      ),
                      const SizedBox(width: 8),
                      _StatusFilterTab(
                        label: 'Sahada',
                        count: sahadaCount,
                        icon: Icons.directions_run_rounded,
                        color: const Color(0xFFD97706),
                        selected: _statusFilter == 'sahada',
                        onTap: () => setState(() => _statusFilter = 'sahada'),
                      ),
                      const SizedBox(width: 8),
                      _StatusFilterTab(
                        label: 'Tamamlanan',
                        count: completedCount,
                        icon: Icons.check_circle_rounded,
                        color: const Color(0xFF047857),
                        selected: _statusFilter == 'tamamlandi',
                        onTap: () => setState(() => _statusFilter = 'tamamlandi'),
                      ),
                    ],
                  ),
                  if (isAdmin) ...[
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final entry in const {
                            'tumu': 'Tüm Modüller',
                            'm1': 'Makro Lojistik',
                            'm2': 'Şehir İçi',
                            'm3': 'Afet Lojistiği',
                            'm4': 'Soğuk Zincir',
                          }.entries)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(
                                  entry.value,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                visualDensity: VisualDensity.compact,
                                selected: selectedModuleFilter == entry.key,
                                onSelected: (_) =>
                                    ref.read(moduleFilterProvider.notifier).state = entry.key,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            if (isAdmin && _statusFilter == 'tamamlandi' && completedList.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${completedList.length} tamamlanan operasyon arşivde',
                      style: const TextStyle(fontSize: 12, color: Colors.blueGrey),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.red.shade700,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: const Text('Arşivi Temizle'),
                      onPressed: () => _confirmClearCompleted(context, completedList),
                    ),
                  ],
                ),
              ),

            Expanded(
              child: visibleList.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _statusFilter == 'tamamlandi'
                                  ? Icons.task_alt_rounded
                                  : (_statusFilter == 'sahada'
                                      ? Icons.directions_run_rounded
                                      : Icons.inbox_rounded),
                              size: 48,
                              color: Colors.blueGrey.shade300,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _statusFilter == 'tamamlandi'
                                  ? 'Henüz tamamlanan görev bulunmuyor.'
                                  : (_statusFilter == 'sahada'
                                      ? 'Şu anda sahada yürütülen görev yok.'
                                      : 'Bekleyen yeni görev bulunmuyor.'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.blueGrey,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: visibleList.length,
                      itemBuilder: (context, index) {
                        final r = visibleList[index];
                        final color = _moduleColor(r.module);
                        final timeText = r.createdAt != null
                            ? DateFormat('dd.MM HH:mm').format(r.createdAt!)
                            : 'Canlı';
                        final isInField = r.status == 'sahada';
                        final assignees = _resolveReportAssignees(
                          reportId: r.id,
                          remoteMap: remoteAssigneesMap,
                          localMap: localAssigneesMap,
                          allUsers: allUsers,
                        );
                        final showAssignees = assignees.isNotEmpty &&
                            (r.status == 'sahada' || r.status == 'tamamlandi');

                        return Card(
                          elevation: isInField ? 2.5 : 1.2,
                          margin: const EdgeInsets.only(bottom: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: isInField
                                ? const BorderSide(color: Color(0xFFF59E0B), width: 1.4)
                                : BorderSide.none,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ReportDetailScreen(
                                  report: r,
                                  accentColor: color,
                                  isAdmin: isAdmin,
                                ),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Üst Satır: Modül İkon + Modül Adı (tek satır) + SAHADA rozeti + Saat + Sil
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: color.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Icon(_moduleIcon(r.module), color: color, size: 18),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          r.moduleName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: color,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      _StatusBadge(status: r.status),
                                      const SizedBox(width: 6),
                                      Text(
                                        timeText,
                                        style: const TextStyle(color: Colors.grey, fontSize: 11.5),
                                      ),
                                      if (isAdmin) ...[
                                        const SizedBox(width: 6),
                                        IconButton(
                                          icon: Icon(
                                            Icons.delete_outline,
                                            color: Colors.red.shade600,
                                            size: 20,
                                          ),
                                          tooltip: 'Raporu Sil',
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          onPressed: () => _confirmDeleteReport(context, r),
                                        ),
                                      ],
                                    ],
                                  ),
                                  // Alt Satır: SAHADA rozetinin hemen altında devralan personel isimleri
                                  if (showAssignees) ...[
                                    const SizedBox(height: 6),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: _AssigneeChipList(
                                        assignees: assignees,
                                        isInField: isInField,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  Text(
                                    r.title,
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.location_on_outlined,
                                        size: 14,
                                        color: Colors.blueGrey,
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: Text(
                                          r.region,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.blueGrey,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: r.metrics.entries.take(4).map((m) {
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: color.withValues(alpha: 0.08),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '${m.key}: ${m.value}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: color,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _StatusFilterTab extends StatelessWidget {
  final String label;
  final int count;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _StatusFilterTab({
    required this.label,
    required this.count,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? color : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? color : Colors.grey.shade300,
            ),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 15,
                    color: selected ? Colors.white : color,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: selected ? Colors.white : color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : Colors.blueGrey.shade700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 2. SEKME: KULLANICI YÖNETİMİ (EKLEME, DÜZENLEME, ŞİFRE DEĞİŞTİRME VE SİLME)
class _UserManagementTab extends ConsumerWidget {
  const _UserManagementTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usersAsync = ref.watch(allUsersProvider);
    final currentAdminUid = FirebaseAuth.instance.currentUser?.uid;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Yeni Personel'),
        onPressed: () => _showAddUserDialog(context),
      ),
      body: usersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Kullanıcı listesi yüklenemedi: $e')),
        data: (users) {
          if (users.isEmpty) {
            return const Center(child: Text('Kayıtlı personel bulunamadı.'));
          }

          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
            itemCount: users.length,
            itemBuilder: (context, index) {
              final u = users[index];
              final isUserAdmin = u.role == 'admin';
              final isSelf = u.uid == currentAdminUid;

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  leading: CircleAvatar(
                    backgroundColor: isUserAdmin
                        ? const Color(0xFF0F172A)
                        : const Color(0xFF1D4ED8).withValues(alpha: 0.15),
                    child: Text(
                      u.fullName.isNotEmpty ? u.fullName[0].toUpperCase() : 'P',
                      style: TextStyle(
                        color: isUserAdmin ? Colors.white : const Color(0xFF1D4ED8),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          u.fullName,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.blueGrey.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          u.badgeNo,
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text(u.email, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Chip(
                            label: Text(u.roleLabel, style: const TextStyle(fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                            backgroundColor: isUserAdmin
                                ? Colors.amber.withValues(alpha: 0.2)
                                : Colors.blue.withValues(alpha: 0.08),
                          ),
                          Chip(
                            avatar: const Icon(Icons.location_on_outlined, size: 14),
                            label: Text(u.region, style: const TextStyle(fontSize: 11)),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.lock_reset_rounded, color: Color(0xFFD97706)),
                        tooltip: 'Personel Şifresini Değiştir / Sıfırla',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _showStaffPasswordDialog(context, u),
                      ),
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, color: Color(0xFF0F172A)),
                        tooltip: 'Bilgileri Düzenle',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _showEditUserDialog(context, u),
                      ),
                      if (!isSelf)
                        IconButton(
                          icon: Icon(Icons.delete_outline, color: Colors.red.shade700),
                          tooltip: 'Personeli Sil',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _confirmDeleteUser(context, u),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteUser(BuildContext context, AppUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Personeli Sil'),
        content: Text(
          '"${user.fullName}" (${user.email}) personelini sistemden kalıcı olarak silmek istediğinize emin misiniz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Personeli Sil'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).delete();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${user.fullName} sistemden silindi.')),
        );
      }
    }
  }

  void _showStaffPasswordDialog(BuildContext context, AppUser user) {
    final oldPassCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    bool directMode = true;
    bool obscureOld = true;
    bool obscureNew = true;
    bool processing = false;
    String? errorMsg;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text('${user.fullName} • Şifre İşlemi', style: const TextStyle(fontSize: 17)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.email,
                  style: const TextStyle(fontSize: 12.5, color: Colors.blueGrey),
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Doğrudan Değiştir')),
                    ButtonSegment(value: false, label: Text('Sıfırlama Maili')),
                  ],
                  selected: {directMode},
                  onSelectionChanged: processing
                      ? null
                      : (val) => setState(() {
                            directMode = val.first;
                            errorMsg = null;
                          }),
                ),
                const SizedBox(height: 14),
                if (directMode) ...[
                  TextField(
                    controller: oldPassCtrl,
                    obscureText: obscureOld,
                    decoration: InputDecoration(
                      labelText: 'Personelin Mevcut Şifresi',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(obscureOld ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => obscureOld = !obscureOld),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: newPassCtrl,
                    obscureText: obscureNew,
                    decoration: InputDecoration(
                      labelText: 'Yeni Şifre (En az 6 karakter)',
                      prefixIcon: const Icon(Icons.vpn_key_outlined),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(obscureNew ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => obscureNew = !obscureNew),
                      ),
                    ),
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Mevcut şifre bilinmiyorsa ${user.email} adresine şifre sıfırlama bağlantısı gönderilir.',
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF334155)),
                    ),
                  ),
                ],
                if (errorMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(errorMsg!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: processing ? null : () => Navigator.pop(ctx),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F172A)),
              onPressed: processing
                  ? null
                  : () async {
                      if (directMode) {
                        if (oldPassCtrl.text.trim().isEmpty ||
                            newPassCtrl.text.trim().length < 6) {
                          setState(() => errorMsg =
                              'Mevcut şifreyi ve en az 6 karakterli yeni şifreyi girin.');
                          return;
                        }
                        setState(() {
                          processing = true;
                          errorMsg = null;
                        });

                        FirebaseApp? secondaryApp;
                        try {
                          secondaryApp = await Firebase.initializeApp(
                            name: 'SecondaryPassUpdater_${DateTime.now().millisecondsSinceEpoch}',
                            options: DefaultFirebaseOptions.currentPlatform,
                          );
                          final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
                          final cred = await secondaryAuth.signInWithEmailAndPassword(
                            email: user.email,
                            password: oldPassCtrl.text.trim(),
                          );
                          await cred.user!.updatePassword(newPassCtrl.text.trim());
                          await secondaryAuth.signOut();

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('${user.fullName} şifresi başarıyla güncellendi.'),
                              ),
                            );
                          }
                        } on FirebaseAuthException catch (e) {
                          setState(() {
                            processing = false;
                            if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
                              errorMsg = 'Girilen mevcut şifre hatalı.';
                            } else if (e.code == 'weak-password') {
                              errorMsg = 'Yeni şifre en az 6 karakter olmalıdır.';
                            } else {
                              errorMsg = e.message ?? 'Şifre güncellenemedi.';
                            }
                          });
                        } catch (e) {
                          setState(() {
                            processing = false;
                            errorMsg = 'Hata: $e';
                          });
                        } finally {
                          await secondaryApp?.delete();
                        }
                      } else {
                        setState(() {
                          processing = true;
                          errorMsg = null;
                        });
                        try {
                          await FirebaseAuth.instance.sendPasswordResetEmail(email: user.email);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  '${user.email} adresine şifre sıfırlama bağlantısı gönderildi.',
                                ),
                              ),
                            );
                          }
                        } on FirebaseAuthException catch (e) {
                          setState(() {
                            processing = false;
                            errorMsg = e.message ?? 'Sıfırlama e-postası gönderilemedi.';
                          });
                        }
                      }
                    },
              child: processing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : Text(directMode ? 'Şifreyi Güncelle' : 'Bağlantı Gönder'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditUserDialog(BuildContext context, AppUser user) {
    final nameCtrl = TextEditingController(text: user.fullName);
    String selectedRole =
        AppUser.roleLabels.containsKey(user.role) ? user.role : 'sehir_ici_kurye';
    final regionCtrl = TextEditingController(text: user.region);
    final badgeCtrl = TextEditingController(text: user.badgeNo);
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Personel Bilgilerini Düzenle', style: TextStyle(fontSize: 17)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Kullanıcı Adı / Ad Soyad',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedRole,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Atanan Saha Rolü',
                    border: OutlineInputBorder(),
                  ),
                  items: AppUser.roleLabels.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => selectedRole = val);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: regionCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Sorumlu Bölge',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: badgeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Sicil No',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('İptal'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setState(() => saving = true);
                      final updatedName = nameCtrl.text.trim();
                      await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
                        if (updatedName.isNotEmpty) 'fullName': updatedName,
                        'role': selectedRole,
                        'region': regionCtrl.text.trim(),
                        'badgeNo': badgeCtrl.text.trim(),
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '${updatedName.isNotEmpty ? updatedName : user.fullName} bilgileri güncellendi.',
                            ),
                          ),
                        );
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Kaydet'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddUserDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final badgeCtrl = TextEditingController(text: 'NX-');
    final regionCtrl = TextEditingController(text: 'Muğla / Ege');
    String selectedRole = 'sehir_ici_kurye';
    bool creating = false;
    String? errText;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Yeni Saha Personeli Ekle', style: TextStyle(fontSize: 18)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Ad Soyad',
                    prefixIcon: Icon(Icons.person_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: badgeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Sicil No (Örn: NX-105)',
                    prefixIcon: Icon(Icons.badge_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Kurumsal E-posta',
                    prefixIcon: Icon(Icons.email_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Geçici Şifre (En az 6 karakter)',
                    prefixIcon: Icon(Icons.lock_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: selectedRole,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Saha Görev Rolü',
                    border: OutlineInputBorder(),
                  ),
                  items: AppUser.roleLabels.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => selectedRole = val);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: regionCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Sorumlu Bölge / Hat',
                    prefixIcon: Icon(Icons.map_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                if (errText != null) ...[
                  const SizedBox(height: 10),
                  Text(errText!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: creating ? null : () => Navigator.pop(ctx),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F172A)),
              onPressed: creating
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty ||
                          emailCtrl.text.trim().isEmpty ||
                          passCtrl.text.trim().length < 6) {
                        setState(() => errText = 'Ad, e-posta ve en az 6 haneli şifre zorunludur.');
                        return;
                      }
                      setState(() {
                        creating = true;
                        errText = null;
                      });

                      FirebaseApp? secondaryApp;
                      try {
                        secondaryApp = await Firebase.initializeApp(
                          name: 'SecondaryUserCreator_${DateTime.now().millisecondsSinceEpoch}',
                          options: DefaultFirebaseOptions.currentPlatform,
                        );
                        final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
                        final cred = await secondaryAuth.createUserWithEmailAndPassword(
                          email: emailCtrl.text.trim(),
                          password: passCtrl.text.trim(),
                        );

                        final newUid = cred.user!.uid;
                        await FirebaseFirestore.instance.collection('users').doc(newUid).set({
                          'fullName': nameCtrl.text.trim(),
                          'email': emailCtrl.text.trim(),
                          'role': selectedRole,
                          'region': regionCtrl.text.trim(),
                          'badgeNo': badgeCtrl.text.trim(),
                          'createdAt': FieldValue.serverTimestamp(),
                        });

                        await secondaryAuth.signOut();
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content:
                                  Text('${nameCtrl.text.trim()} başarıyla eklendi ve rolü atandı.'),
                            ),
                          );
                        }
                      } on FirebaseAuthException catch (e) {
                        setState(() {
                          creating = false;
                          errText = e.message ?? 'Kullanıcı oluşturulamadı.';
                        });
                      } catch (e) {
                        setState(() {
                          creating = false;
                          errText = 'Hata: $e';
                        });
                      } finally {
                        await secondaryApp?.delete();
                      }
                    },
              child: creating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Text('Personeli Oluştur'),
            ),
          ],
        ),
      ),
    );
  }
}

/// KOMPAKT DURUM ROZETİ (YENİ / SAHADA / TAMAMLANDI)
class _StatusBadge extends StatelessWidget {
  final String status;
  const _StatusBadge({required this.status});

  @override
  Widget build(BuildContext context) {
    Color bg;
    String label;
    switch (status) {
      case 'sahada':
        bg = const Color(0xFFD97706);
        label = 'SAHADA';
        break;
      case 'tamamlandi':
        bg = const Color(0xFF047857);
        label = 'TAMAMLANDI';
        break;
      default:
        bg = const Color(0xFF1D4ED8);
        label = 'YENİ';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(
        label,
        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
      ),
    );
  }
}

/// SAHADA ROZETİNİN HEMEN ALTINDA GÖRÜNEN DEVRALAN PERSONEL ETİKETLERİ
class _AssigneeChipList extends StatelessWidget {
  final List<String> assignees;
  final bool isInField;

  const _AssigneeChipList({
    required this.assignees,
    required this.isInField,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 6,
      runSpacing: 4,
      children: assignees.map((person) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: isInField ? const Color(0xFFFEF3C7) : const Color(0xFFECFDF5),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isInField ? const Color(0xFFF59E0B) : const Color(0xFF10B981),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.person_rounded,
                size: 12,
                color: isInField ? const Color(0xFFB45309) : const Color(0xFF047857),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  person,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isInField ? const Color(0xFF92400E) : const Color(0xFF065F46),
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class ReportDetailScreen extends ConsumerWidget {
  final NexusReport report;
  final Color accentColor;
  final bool isAdmin;

  const ReportDetailScreen({
    super.key,
    required this.report,
    required this.accentColor,
    this.isAdmin = false,
  });

  Color _parseHexColor(String hex, Color fallback) {
    try {
      final cleaned = hex.replaceAll('#', '').trim();
      if (cleaned.length == 6) {
        return Color(int.parse('FF$cleaned', radix: 16));
      }
      if (cleaned.length == 8) {
        return Color(int.parse(cleaned, radix: 16));
      }
    } catch (_) {}
    return fallback;
  }

  Future<String> _resolveCurrentWorkerLabel(WidgetRef ref) async {
    final profile = ref.read(userProfileProvider).value;
    if (profile != null && profile.fullName.trim().isNotEmpty) {
      final name = profile.fullName.trim();
      final badge = profile.badgeNo.trim();
      return badge.isNotEmpty ? '$name • $badge' : name;
    }
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(currentUser.uid)
          .get();
      final data = userDoc.data();
      final dbName = data?['fullName']?.toString().trim() ?? '';
      final dbBadge = data?['badgeNo']?.toString().trim() ?? '';
      if (dbName.isNotEmpty) {
        return dbBadge.isNotEmpty ? '$dbName • $dbBadge' : dbName;
      }
      if (currentUser.email != null && currentUser.email!.isNotEmpty) {
        return currentUser.email!;
      }
    }
    return 'Saha Personeli';
  }

  Future<void> _setStatus(BuildContext context, WidgetRef ref, String newStatus) async {
    final workerLabel = await _resolveCurrentWorkerLabel(ref);

    // Yeniden başlatmaya gerek kalmadan yerel önbelleği anında güncelle
    if (newStatus == 'sahada' && workerLabel.isNotEmpty) {
      final currentLocal = ref.read(localAssigneesProvider);
      final existingRaw = currentLocal[report.id];
      final existing = existingRaw is List
          ? existingRaw.map((e) => e.toString()).toList()
          : <String>[];
      if (!existing.contains(workerLabel)) {
        existing.add(workerLabel);
      }
      ref.read(localAssigneesProvider.notifier).state = {
        ...currentLocal,
        report.id: existing,
      };
    }

    final updateData = <String, dynamic>{
      'status': newStatus,
      if (newStatus == 'sahada' && workerLabel.isNotEmpty) ...{
        'assignedTo': workerLabel,
        'assignedNames': FieldValue.arrayUnion([workerLabel]),
      },
    };

    await FirebaseFirestore.instance
        .collection('nexus_reports')
        .doc(report.id)
        .update(updateData);

    if (context.mounted) {
      final msg = newStatus == 'tamamlandi'
          ? 'Görev tamamlandı olarak işaretlendi ve arşivlendi.'
          : 'Görev $workerLabel tarafından devralındı, durum SAHADA olarak güncellendi.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      Navigator.pop(context);
    }
  }

  Future<void> _deleteFromDetail(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Raporu Sil'),
        content: Text('"${report.title}" raporunu kalıcı olarak silmek istiyor musunuz?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('İptal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await FirebaseFirestore.instance.collection('nexus_reports').doc(report.id).delete();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Rapor silindi.')),
        );
        Navigator.pop(context);
      }
    }
  }

  Widget _buildInteractiveMap() {
    final allPoints = <LatLng>[
      for (final p in report.mapPaths)
        for (final c in p.coords) LatLng(c.lat, c.lon),
      for (final m in report.mapMarkers) LatLng(m.lat, m.lon),
    ];

    if (allPoints.isEmpty) return const SizedBox.shrink();

    final mapOptions = allPoints.length >= 2
        ? MapOptions(
            initialCameraFit: CameraFit.bounds(
              bounds: LatLngBounds.fromPoints(allPoints),
              padding: const EdgeInsets.all(36),
            ),
          )
        : MapOptions(
            initialCenter: allPoints.first,
            initialZoom: 12,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Operasyon Rota & Saha Haritası',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 260,
            child: FlutterMap(
              options: mapOptions,
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.nexuskds.saha',
                ),
                PolylineLayer(
                  polylines: report.mapPaths.map((p) {
                    return Polyline(
                      points: p.coords.map((c) => LatLng(c.lat, c.lon)).toList(),
                      color: _parseHexColor(p.colorHex, accentColor),
                      strokeWidth: 4.0,
                    );
                  }).toList(),
                ),
                MarkerLayer(
                  markers: report.mapMarkers.map((m) {
                    final pinColor = _parseHexColor(m.colorHex, accentColor);
                    return Marker(
                      point: LatLng(m.lat, m.lon),
                      width: 130,
                      height: 54,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (m.label.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F172A).withValues(alpha: 0.88),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                m.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          Icon(Icons.location_on, color: pinColor, size: 28),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remoteAssigneesMap =
        ref.watch(reportAssigneesProvider).value ?? const <String, dynamic>{};
    final localAssigneesMap = ref.watch(localAssigneesProvider);
    final allUsers = ref.watch(allUsersProvider).value ?? const <AppUser>[];
    final assignees = _resolveReportAssignees(
      reportId: report.id,
      remoteMap: remoteAssigneesMap,
      localMap: localAssigneesMap,
      allUsers: allUsers,
    );
    final showAssignees = assignees.isNotEmpty &&
        (report.status == 'sahada' || report.status == 'tamamlandi');

    final currentUserName = ref.watch(userProfileProvider).value?.fullName.trim() ?? '';
    final alreadyTakenByMe = report.status == 'sahada' &&
        currentUserName.isNotEmpty &&
        assignees.any((a) => a == currentUserName || a.startsWith('$currentUserName •'));

    return Scaffold(
      appBar: AppBar(
        backgroundColor: accentColor,
        foregroundColor: Colors.white,
        title: Text(report.moduleName),
        actions: [
          if (isAdmin)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Raporu Sil',
              onPressed: () => _deleteFromDetail(context),
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    report.title,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 8),
                _StatusBadge(status: report.status),
              ],
            ),
            if (showAssignees) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: _AssigneeChipList(
                  assignees: assignees,
                  isInField: report.status == 'sahada',
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(report.region, style: const TextStyle(color: Colors.blueGrey, fontSize: 13)),
            const Divider(height: 24),
            Expanded(
              child: ListView(
                children: [
                  if (report.hasMap) _buildInteractiveMap(),
                  const Text(
                    'Hesaplanan KDS Metrikleri',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ...report.metrics.entries.map(
                    (e) => Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(e.key, style: const TextStyle(fontSize: 14)),
                        trailing: Text(
                          e.value,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: accentColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (report.fieldNote.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.amber.shade700),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_outline, color: Colors.amber),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              report.fieldNote,
                              style: const TextStyle(fontWeight: FontWeight.w500),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.directions_run),
                    label: Text(alreadyTakenByMe ? 'Devralındı' : 'Görevi Devral'),
                    onPressed: (report.status == 'tamamlandi' || alreadyTakenByMe)
                        ? null
                        : () => _setStatus(context, ref, 'sahada'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: accentColor),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text('Tamamlandı'),
                    onPressed: report.status == 'tamamlandi'
                        ? null
                        : () => _setStatus(context, ref, 'tamamlandi'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// MODERN PROFİL BİLGİLERİ, TÜM PERSONELLER İÇİN ŞİFRE DEĞİŞTİRME VE ÇIKIŞ PANELİ
class _ProfileSheet extends StatelessWidget {
  final AppUser user;
  const _ProfileSheet({required this.user});

  void _showChangeOwnPasswordDialog(BuildContext context) {
    final currentPassCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    final confirmPassCtrl = TextEditingController();
    bool obscureCurrent = true;
    bool obscureNew = true;
    bool saving = false;
    String? errorMsg;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Şifremi Değiştir', style: TextStyle(fontSize: 18)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: currentPassCtrl,
                  obscureText: obscureCurrent,
                  decoration: InputDecoration(
                    labelText: 'Mevcut Şifre',
                    prefixIcon: const Icon(Icons.lock_outline),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(obscureCurrent ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => obscureCurrent = !obscureCurrent),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: newPassCtrl,
                  obscureText: obscureNew,
                  decoration: InputDecoration(
                    labelText: 'Yeni Şifre (En az 6 karakter)',
                    prefixIcon: const Icon(Icons.vpn_key_outlined),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(obscureNew ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => obscureNew = !obscureNew),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: confirmPassCtrl,
                  obscureText: obscureNew,
                  decoration: const InputDecoration(
                    labelText: 'Yeni Şifre (Tekrar)',
                    prefixIcon: Icon(Icons.check_circle_outline),
                    border: OutlineInputBorder(),
                  ),
                ),
                if (errorMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(errorMsg!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0F172A)),
              onPressed: saving
                  ? null
                  : () async {
                      final curr = currentPassCtrl.text.trim();
                      final next = newPassCtrl.text.trim();
                      final conf = confirmPassCtrl.text.trim();

                      if (curr.isEmpty || next.length < 6) {
                        setState(() =>
                            errorMsg = 'Mevcut şifreyi ve en az 6 haneli yeni şifreyi girin.');
                        return;
                      }
                      if (next != conf) {
                        setState(() => errorMsg = 'Yeni şifreler birbiriyle eşleşmiyor.');
                        return;
                      }

                      setState(() {
                        saving = true;
                        errorMsg = null;
                      });

                      try {
                        final authUser = FirebaseAuth.instance.currentUser;
                        if (authUser == null || authUser.email == null) {
                          throw Exception('Aktif oturum bulunamadı.');
                        }
                        final credential = EmailAuthProvider.credential(
                          email: authUser.email!,
                          password: curr,
                        );
                        await authUser.reauthenticateWithCredential(credential);
                        await authUser.updatePassword(next);

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Şifreniz başarıyla güncellendi.')),
                          );
                        }
                      } on FirebaseAuthException catch (e) {
                        setState(() {
                          saving = false;
                          if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
                            errorMsg = 'Mevcut şifreniz hatalı.';
                          } else if (e.code == 'weak-password') {
                            errorMsg = 'Yeni şifre çok zayıf (en az 6 karakter olmalı).';
                          } else {
                            errorMsg = e.message ?? 'Şifre değiştirilemedi.';
                          }
                        });
                      } catch (e) {
                        setState(() {
                          saving = false;
                          errorMsg = 'Hata: $e';
                        });
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Text('Şifreyi Kaydet'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = user.role == 'admin';

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewPadding.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(bottom: 18),
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(10),
            ),
          ),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: const Color(0xFF38BDF8),
                  child: Text(
                    user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : 'N',
                    style: const TextStyle(
                      color: Color(0xFF0F172A),
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.fullName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: isAdmin
                              ? const Color(0xFFF59E0B).withValues(alpha: 0.22)
                              : const Color(0xFF38BDF8).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isAdmin
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF38BDF8),
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          user.roleLabel,
                          style: TextStyle(
                            color: isAdmin ? const Color(0xFFFCD34D) : const Color(0xFF7DD3FC),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Column(
              children: [
                _ProfileInfoTile(
                  icon: Icons.badge_outlined,
                  label: 'Sicil / Yaka Numarası',
                  value: user.badgeNo,
                ),
                Divider(height: 1, color: Colors.grey.shade200),
                _ProfileInfoTile(
                  icon: Icons.alternate_email_rounded,
                  label: 'Kurumsal E-posta',
                  value: user.email,
                ),
                Divider(height: 1, color: Colors.grey.shade200),
                _ProfileInfoTile(
                  icon: Icons.location_on_outlined,
                  label: 'Sorumlu Operasyon Bölgesi',
                  value: user.region,
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0F172A),
                side: const BorderSide(color: Color(0xFF0F172A), width: 1.3),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.lock_reset_rounded),
              label: const Text(
                'Şifremi Değiştir',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
              onPressed: () => _showChangeOwnPasswordDialog(context),
            ),
          ),

          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.logout_rounded),
              label: const Text(
                'Oturumu Kapat',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
              onPressed: () async {
                await NotificationService.instance.stopListening();
                if (context.mounted) Navigator.pop(context);
                await FirebaseAuth.instance.signOut();
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileInfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _ProfileInfoTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A).withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: const Color(0xFF0F172A)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}