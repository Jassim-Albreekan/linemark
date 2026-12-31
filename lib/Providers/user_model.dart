import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class UserModel {
  UserModel({
    required this.userName,
    required this.userEmail,
    // required this.userPassword,
    required this.userId,
  });
  final String userName, userEmail, userId;
  final _auth = FirebaseAuth.instance;

  Map<String, dynamic> toMap() {
    return {
      'userName': userName,
      'userEmail': userEmail,
      'userId': userId,
      // 'userPassword': userPassword,
    };
  }

  factory UserModel.fromMap(Map<String, dynamic> map) {
    return UserModel(
      userName: map['userName'] ?? '',
      userEmail: map['userEmail'] ?? '',
      userId: map['userId'] ?? '',
      // userPassword: map['userPassword'] ?? '',
    );
  }

  Stream<UserModel> userData(String userId) {
    userId = _auth.currentUser!.uid;
    return FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .snapshots()
        .map((event) => UserModel.fromMap(event.data()!));
  }
}
