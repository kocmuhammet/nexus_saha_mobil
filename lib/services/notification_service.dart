import 'dart:async';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../firebase_options.dart';
import '../models/nexus_models.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (message.notification == null) {
    await NotificationService.instance.init();
    await NotificationService.instance.showFromRemoteMessage(message);
  }
}

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;
  StreamSubscription<QuerySnapshot>? _firestoreSub;
  StreamSubscription<String>? _tokenRefreshSub;
  final Set<String> _shownReportIds = {};
  bool _initialized = false;
  bool _isFirstSnapshot = true;
  void Function(String reportId)? _onTapReport;

  Future<void> init({void Function(String reportId)? onTapReport}) async {
    if (onTapReport != null) {
      _onTapReport = onTapReport;
    }
    if (_initialized) return;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    await _plugin.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (details) {
        final payload = details.payload;
        if (payload != null && payload.isNotEmpty && _onTapReport != null) {
          _onTapReport!(payload);
        }
      },
    );

    final androidImpl = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.requestNotificationsPermission();
    await _fcm.requestPermission(alert: true, badge: true, sound: true);

    if (androidImpl != null) {
      await androidImpl.createNotificationChannel(
        AndroidNotificationChannel(
          'nexus_afet_acil_v1',
          'Afet Lojistiği Acil Durum',
          description: 'AFAD ve afet müdahale operasyonları için acil durum uyarıları',
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
          vibrationPattern: Int64List.fromList([0, 600, 200, 600, 200, 800]),
        ),
      );
      await androidImpl.createNotificationChannel(
        AndroidNotificationChannel(
          'nexus_saglik_soguk_v1',
          'Sağlık & Soğuk Zincir Sevkiyatı',
          description: 'Aşı, medikal ve soğuk zincir ısı kritik sevkiyat bildirimleri',
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
          vibrationPattern: Int64List.fromList([0, 400, 200, 400]),
        ),
      );
      await androidImpl.createNotificationChannel(
        const AndroidNotificationChannel(
          'nexus_sehir_ici_v1',
          'Şehir İçi Kurye Dağıtımı',
          description: 'Kurye kümeleme ve şehir içi dağıtım rota görevleri',
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
        ),
      );
      await androidImpl.createNotificationChannel(
        const AndroidNotificationChannel(
          'nexus_makro_lojistik_v1',
          'Makro Lojistik Sevkiyat',
          description: 'Şehirler arası filo ve makro rota optimizasyon raporları',
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
        ),
      );
    }

    await _foregroundSub?.cancel();
    _foregroundSub = FirebaseMessaging.onMessage.listen((message) {
      showFromRemoteMessage(message);
    });

    await _openedAppSub?.cancel();
    _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final reportId = (message.data['report_id'] ?? message.data['reportId'] ?? '').toString();
      if (reportId.isNotEmpty && _onTapReport != null) {
        _onTapReport!(reportId);
      }
    });

    _initialized = true;
  }

  Future<String?> consumeInitialReportId() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details != null && details.didNotificationLaunchApp) {
      final payload = details.notificationResponse?.payload;
      if (payload != null && payload.isNotEmpty) {
        return payload;
      }
    }

    final initialMessage = await _fcm.getInitialMessage();
    if (initialMessage != null) {
      final reportId =
          (initialMessage.data['report_id'] ?? initialMessage.data['reportId'] ?? '').toString();
      if (reportId.isNotEmpty) {
        return reportId;
      }
    }
    return null;
  }

  Future<void> startListeningForUser(AppUser user) async {
    // 1. Ön plan için Firestore anlık dinleyicisini başlat
    await _firestoreSub?.cancel();
    _isFirstSnapshot = true;

    _firestoreSub = FirebaseFirestore.instance
        .collection('nexus_reports')
        .snapshots()
        .listen((snapshot) {
      if (_isFirstSnapshot) {
        for (final doc in snapshot.docs) {
          _shownReportIds.add(doc.id);
        }
        _isFirstSnapshot = false;
        return;
      }

      for (final change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.added &&
            !_shownReportIds.contains(change.doc.id)) {
          _shownReportIds.add(change.doc.id);
          final report = NexusReport.fromFirestore(change.doc);
          if (user.role == 'admin' || report.targetRole == user.role) {
            _showModuleNotification(
              reportId: report.id,
              module: report.module,
              title: report.title,
              region: report.region,
              fieldNote: report.fieldNote,
            );
          }
        }
      }
    });

    // 2. Arka plan ve kapalı durum için FCM topic aboneliği + cihaz fcmToken kaydı
    try {
      final allRoles = {...AppUser.roleLabels.keys, 'admin'};
      for (final roleKey in allRoles) {
        final topic = 'role_$roleKey';
        if (roleKey == user.role) {
          await _fcm.subscribeToTopic(topic);
        } else {
          await _fcm.unsubscribeFromTopic(topic);
        }
      }

      final token = await _fcm.getToken();
      if (token != null && token.isNotEmpty) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .set({'fcmToken': token}, SetOptions(merge: true));
      }

      await _tokenRefreshSub?.cancel();
      _tokenRefreshSub = _fcm.onTokenRefresh.listen((newToken) {
        if (newToken.isNotEmpty) {
          FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .set({'fcmToken': newToken}, SetOptions(merge: true));
        }
      });
    } catch (e) {
      debugPrint('FCM abonelik / token kayit hatasi: $e');
    }
  }

  Future<void> stopListening() async {
    await _firestoreSub?.cancel();
    _firestoreSub = null;
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    try {
      final allRoles = {...AppUser.roleLabels.keys, 'admin'};
      for (final roleKey in allRoles) {
        await _fcm.unsubscribeFromTopic('role_$roleKey');
      }
    } catch (_) {}
  }

  Future<void> showFromRemoteMessage(RemoteMessage message) async {
    final data = message.data;
    final reportId =
        (data['report_id'] ?? data['reportId'] ?? message.messageId ?? '').toString();
    if (reportId.isEmpty || _shownReportIds.contains(reportId)) return;
    _shownReportIds.add(reportId);

    final module = (data['module'] ?? 'm1').toString();
    final title = (data['title'] ?? message.notification?.title ?? 'Yeni Saha Görevi').toString();
    final region = (data['region'] ?? '').toString();
    final fieldNote = (data['field_note'] ?? '').toString();

    await _showModuleNotification(
      reportId: reportId,
      module: module,
      title: title,
      region: region,
      fieldNote: fieldNote,
    );
  }

  Future<void> _showModuleNotification({
    required String reportId,
    required String module,
    required String title,
    required String region,
    required String fieldNote,
  }) async {
    late final String channelId;
    late final String channelName;
    late final String channelDesc;
    late final String notifTitle;
    late final Importance importance;
    late final Priority priority;
    late final Color ledColor;
    Int64List? vibration;

    switch (module) {
      case 'm3':
        channelId = 'nexus_afet_acil_v1';
        channelName = 'Afet Lojistiği Acil Durum';
        channelDesc = 'AFAD ve afet müdahale operasyonları için acil durum uyarıları';
        notifTitle = '🚨 ACİL DURUM • Afet Müdahale Planı';
        importance = Importance.max;
        priority = Priority.max;
        ledColor = const Color(0xFFDC2626);
        vibration = Int64List.fromList([0, 600, 200, 600, 200, 800]);
        break;

      case 'm4':
        channelId = 'nexus_saglik_soguk_v1';
        channelName = 'Sağlık & Soğuk Zincir Sevkiyatı';
        channelDesc = 'Aşı, medikal ve soğuk zincir ısı kritik sevkiyat bildirimleri';
        notifTitle = '❄️ SAĞLIK & SOĞUK ZİNCİR • Yeni Sevkiyat';
        importance = Importance.high;
        priority = Priority.high;
        ledColor = const Color(0xFF0E7490);
        vibration = Int64List.fromList([0, 400, 200, 400]);
        break;

      case 'm2':
        channelId = 'nexus_sehir_ici_v1';
        channelName = 'Şehir İçi Kurye Dağıtımı';
        channelDesc = 'Kurye kümeleme ve şehir içi dağıtım rota görevleri';
        notifTitle = '📦 ŞEHİR İÇİ DAĞITIM • Yeni Rota Görevi';
        importance = Importance.high;
        priority = Priority.high;
        ledColor = const Color(0xFFD97706);
        break;

      case 'm1':
      default:
        channelId = 'nexus_makro_lojistik_v1';
        channelName = 'Makro Lojistik Sevkiyat';
        channelDesc = 'Şehirler arası filo ve makro rota optimizasyon raporları';
        notifTitle = '🚚 MAKRO LOJİSTİK • Yeni Sevkiyat Planı';
        importance = Importance.high;
        priority = Priority.high;
        ledColor = const Color(0xFF00C896);
        break;
    }

    final noteSuffix = fieldNote.trim().isNotEmpty ? '\nNot: ${fieldNote.trim()}' : '';
    final regionLine = region.trim().isNotEmpty ? '\nBölge: ${region.trim()}' : '';
    final bodyText = '$title$regionLine$noteSuffix';

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDesc,
      importance: importance,
      priority: priority,
      playSound: true,
      enableVibration: true,
      vibrationPattern: vibration,
      color: ledColor,
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
      styleInformation: BigTextStyleInformation(
        bodyText,
        contentTitle: notifTitle,
      ),
    );

    await _plugin.show(
      id: reportId.hashCode & 0x7FFFFFFF,
      title: notifTitle,
      body: bodyText,
      notificationDetails: NotificationDetails(android: androidDetails),
      payload: reportId,
    );
  }
}