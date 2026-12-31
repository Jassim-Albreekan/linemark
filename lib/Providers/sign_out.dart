import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Signs out everywhere. Without this, the next person on this phone who taps "Google" gets the old account.
Future<void> signOut() =>
    signOutOf([GoogleSignIn().signOut, FacebookAuth.instance.logOut], FirebaseAuth.instance.signOut);

/// Signs out and deletes the copy of the user's data on this phone, but only if Firebase has everything.
/// Otherwise the copy stays, and Firestore sends the rest after the next sign-in. A note in the folder [notes]
/// remembers that, because the copy holds the changes of every person who used this phone.
Future<void> leaveApp({
  required String uid,
  required Future<Directory> Function() notes,
  required Future<void> Function() stop,
  required Future<void> Function() sent,
  required Future<void> Function() signOut,
  required Future<void> Function() forget,
}) async {
  const wait = Duration(seconds: 3); // without internet it takes forever
  var complete = false;
  try {
    await stop().timeout(wait);
    await sent().timeout(wait);
    complete = true;
  } on Exception {
    // Signing out matters more.
  }
  try {
    const prefix = 'unsent_';
    final folder = await notes();
    final note = File('${folder.path}/$prefix$uid');
    if (!complete) {
      note.writeAsStringSync('');
    } else {
      if (note.existsSync()) note.deleteSync();
      complete = !folder.listSync().any((f) => f.uri.pathSegments.last.startsWith(prefix));
    }
  } on Exception {
    complete = false;
  }
  await signOut();
  if (!complete) return;
  try {
    await forget();
  } on Exception {
    // The next sign-out tries again.
  }
}

/// Firebase comes last, because it closes the screen. A problem with the others must not keep the user signed in.
Future<void> signOutOf(List<Future<void> Function()> services, Future<void> Function() firebase) async {
  for (final service in services) {
    try {
      await service().timeout(const Duration(seconds: 5));
    } catch (_) {
      // For example a phone without Google services.
    }
  }
  await firebase();
}
