import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final db = FirebaseFirestore.instance;
final auth = FirebaseAuth.instance;
final session = StreamProvider<User?>((ref) => auth.userChanges());
final rows = StreamProvider.autoDispose
    .family<QuerySnapshot<Map<String, dynamic>>, Query<Map<String, dynamic>>>(
      (ref, query) => query.snapshots(),
    );

Future<Map<String, dynamic>> call(
  String action, [
  Map<String, dynamic>? data,
]) async {
  final result = await FirebaseFunctions.instance.httpsCallable('portal')({
    'action': action,
    ...?data,
  });
  return Map<String, dynamic>.from(result.data as Map);
}

String errorText(Object error) {
  if (error is FirebaseFunctionsException) {
    // This will now show the exact error instead of just "internal"
    return error.message ?? error.code; 
  }
  return error.toString();
}

const reportStatuses = [
  'pending',
  'under_review',
  'needs_correction',
  'approved',
  'processing',
  'ready_for_claiming',
  'completed',
  'rejected',
  'cancelled',
];

final requestCounts = FutureProvider.autoDispose
    .family<Map<String, int>, Query<Map<String, dynamic>>>((ref, query) async {
      final counters = {
        'total': query,
        for (final status in [
          'pending',
          'processing',
          'ready_for_claiming',
          'completed',
          'rejected',
        ])
          status: query.where('status', isEqualTo: status),
      };
      final values = await Future.wait(
        counters.values.map((query) => query.count().get()),
      );
      return Map.fromIterables(
        counters.keys,
        values.map((result) => result.count ?? 0),
      );
    });

final authorization = FutureProvider.autoDispose.family<String?, User>((
  ref,
  user,
) async {
  final token = await user.getIdTokenResult();
  return token.claims?['role'] as String?;
});

final verificationCounts = FutureProvider.autoDispose<Map<String, int>>((
  ref,
) async {
  final users = db.collection('users').where('role', isEqualTo: 'resident');
  final results = await Future.wait([
    users.count().get(),
    users.where('verification', isEqualTo: 'pending').count().get(),
  ]);
  return {
    'registered residents': results[0].count ?? 0,
    'pending verifications': results[1].count ?? 0,
  };
});
