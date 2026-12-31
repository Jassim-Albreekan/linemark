import 'dart:async';

import 'package:flutter/widgets.dart';

import 'phone_ai.dart';
import 'voice.dart';

/// True while another app is in front.
bool get appIsAway => switch (WidgetsBinding.instance.lifecycleState) {
  AppLifecycleState.hidden || AppLifecycleState.paused => true,
  _ => false,
};

/// What happens when the user leaves the app and comes back.
class AppLife {
  AppLife({required this.phone, required this.voice, required this.isBusy, this.now = DateTime.now}) {
    _listener = AppLifecycleListener(onHide: _left, onShow: _back);
  }

  /// A short look at another app must not cost the seconds that loading the AI takes.
  static const wait = Duration(seconds: 30);

  /// Later the user may be away from Wi-Fi, and 3 GB of mobile data can cost money. Then it waits for a tap.
  static const resumeWithin = Duration(minutes: 10);

  final PhoneAi phone;
  final Voice voice;
  final bool Function() isBusy;
  final DateTime Function() now;

  late final AppLifecycleListener _listener;
  Timer? _timer;
  DateTime? _leftAt;

  void _left() {
    _leftAt = now();
    unawaited(voice.quiet());
    _timer?.cancel();
    _timer = Timer.periodic(wait, (timer) {
      if (isBusy()) return; // asked again after the next wait
      timer.cancel();
      unawaited(phone.release());
    });
  }

  void _back() {
    _timer?.cancel();
    final leftAt = _leftAt;
    if (leftAt == null || now().difference(leftAt) > resumeWithin) return;
    // Android cuts the connection of an app that is not visible.
    if (phone.broken case final models?) unawaited(phone.download(models));
  }

  void dispose() {
    _listener.dispose();
    _timer?.cancel();
  }
}
