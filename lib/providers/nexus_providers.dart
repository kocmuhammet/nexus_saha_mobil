import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/nexus_models.dart';

final authStateProvider = StreamProvider<User?>((ref) {
  return FirebaseAuth.instance.authStateChanges();
});

final userProfileProvider = StreamProvider<AppUser?>((ref) {
  final authUser = ref.watch(authStateProvider).value;
  if (authUser == null) return Stream.value(null);

  return FirebaseFirestore.instance
      .collection('users')
      .doc(authUser.uid)
      .snapshots()
      .map((snap) => snap.exists ? AppUser.fromMap(snap.id, snap.data()!) : null);
});

final moduleFilterProvider = StateProvider<String>((ref) => 'tumu');

final liveReportsProvider = StreamProvider<List<NexusReport>>((ref) {
  final profile = ref.watch(userProfileProvider).value;
  if (profile == null) return Stream.value([]);

  final col = FirebaseFirestore.instance.collection('nexus_reports');

  // Admin değilse bileşik indeks hatasını önlemek için önce role göre filtreleyip Dart içinde sıralıyoruz
  final Query query = profile.role == 'admin'
      ? col.orderBy('createdAt', descending: true)
      : col.where('targetRole', isEqualTo: profile.role);

  return query.snapshots().map((snapshot) {
    final list = snapshot.docs.map(NexusReport.fromFirestore).toList();
    list.sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    return list;
  });
});

final allUsersProvider = StreamProvider<List<AppUser>>((ref) {
  final profile = ref.watch(userProfileProvider).value;
  if (profile == null || profile.role != 'admin') return Stream.value([]);

  return FirebaseFirestore.instance
      .collection('users')
      .orderBy('fullName')
      .snapshots()
      .map((snapshot) => snapshot.docs
          .map((doc) => AppUser.fromMap(doc.id, doc.data()))
          .toList());
});