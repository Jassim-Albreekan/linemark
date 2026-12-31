import 'package:cloud_firestore/cloud_firestore.dart';

/// The profile that is saved when somebody creates an account.
class UserModel {
  const UserModel({required this.userName, required this.userEmail, required this.userId});

  final String userName, userEmail, userId;

  Map<String, dynamic> toMap() => {'userName': userName, 'userEmail': userEmail, 'userId': userId};
}

/// Used after every sign-in. Creates the user document only if it is missing.
Future<void> ensureUserProfile(
  FirebaseFirestore db, {
  required String uid,
  String? email,
  String? displayName,
}) async {
  final ref = db.collection('users').doc(uid);
  if ((await ref.get()).exists) return;
  final name = (displayName ?? '').trim();
  final user = UserModel(
    userId: uid,
    userEmail: email ?? '',
    userName: name.isNotEmpty ? name : (email ?? '').split('@').first,
  );
  await ref.set(user.toMap());
}
