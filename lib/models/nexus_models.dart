import 'package:cloud_firestore/cloud_firestore.dart';

class AppUser {
  final String uid;
  final String fullName;
  final String email;
  final String role;
  final String region;
  final String badgeNo;

  AppUser({
    required this.uid,
    required this.fullName,
    required this.email,
    required this.role,
    required this.region,
    required this.badgeNo,
  });

  static const Map<String, String> roleLabels = {
    'admin': 'Sistem Yöneticisi (Admin)',
    'bolge_yoneticisi': 'Makro Lojistik Bölge Yöneticisi',
    'sehir_ici_kurye': 'Şehir İçi Dağıtım Personeli',
    'afet_ekibi': 'Afet Lojistiği Saha Ekibi',
    'soguk_zincir_soforu': 'Soğuk Zincir Operatörü',
  };

  String get roleLabel => roleLabels[role] ?? role;

  factory AppUser.fromMap(String uid, Map<String, dynamic> data) {
    return AppUser(
      uid: uid,
      fullName: data['fullName'] ?? 'Personel',
      email: data['email'] ?? '',
      role: data['role'] ?? 'sehir_ici_kurye',
      region: data['region'] ?? 'Genel',
      badgeNo: data['badgeNo'] ?? 'NX-00',
    );
  }
}

class ReportMapPoint {
  final double lat;
  final double lon;
  final String label;
  final String colorHex;

  ReportMapPoint({
    required this.lat,
    required this.lon,
    this.label = '',
    this.colorHex = '#00C896',
  });

  factory ReportMapPoint.fromMap(Map<String, dynamic> m) {
    return ReportMapPoint(
      lat: (m['lat'] as num?)?.toDouble() ?? 0.0,
      lon: (m['lon'] as num?)?.toDouble() ?? 0.0,
      label: m['label']?.toString() ?? '',
      colorHex: m['color']?.toString() ?? '#00C896',
    );
  }
}

class ReportMapPath {
  final String name;
  final String colorHex;
  final List<ReportMapPoint> coords;

  ReportMapPath({
    required this.name,
    required this.colorHex,
    required this.coords,
  });

  factory ReportMapPath.fromMap(Map<String, dynamic> m) {
    final rawCoords = (m['coords'] as List<dynamic>?) ?? [];
    return ReportMapPath(
      name: m['name']?.toString() ?? 'Rota',
      colorHex: m['color']?.toString() ?? '#00C896',
      coords: rawCoords
          .whereType()
          .map((e) => ReportMapPoint.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class NexusReport {
  final String id;
  final String module;
  final String moduleName;
  final String title;
  final String targetRole;
  final String region;
  final Map<String, String> metrics;
  final String fieldNote;
  final String status;
  final DateTime? createdAt;
  final List<ReportMapPath> mapPaths;
  final List<ReportMapPoint> mapMarkers;

  NexusReport({
    required this.id,
    required this.module,
    required this.moduleName,
    required this.title,
    required this.targetRole,
    required this.region,
    required this.metrics,
    required this.fieldNote,
    required this.status,
    this.createdAt,
    this.mapPaths = const [],
    this.mapMarkers = const [],
  });

  bool get hasMap => mapPaths.isNotEmpty || mapMarkers.isNotEmpty;

  factory NexusReport.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    final rawMetrics = data['metrics'] as Map<String, dynamic>? ?? {};
    final parsedMetrics = rawMetrics.map((k, v) => MapEntry(k, v.toString()));

    final rawMap = data['mapData'] as Map<String, dynamic>?;
    final paths = (rawMap?['paths'] as List<dynamic>?)
            ?.whereType()
            .map((e) => ReportMapPath.fromMap(Map<String, dynamic>.from(e)))
            .toList() ??
        [];
    final markers = (rawMap?['markers'] as List<dynamic>?)
            ?.whereType()
            .map((e) => ReportMapPoint.fromMap(Map<String, dynamic>.from(e)))
            .toList() ??
        [];

    return NexusReport(
      id: doc.id,
      module: data['module'] ?? 'm1',
      moduleName: data['moduleName'] ?? 'Karar Destek',
      title: data['title'] ?? 'Operasyon Raporu',
      targetRole: data['targetRole'] ?? 'admin',
      region: data['region'] ?? '',
      metrics: parsedMetrics,
      fieldNote: data['fieldNote'] ?? '',
      status: data['status'] ?? 'yeni',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      mapPaths: paths,
      mapMarkers: markers,
    );
  }
}