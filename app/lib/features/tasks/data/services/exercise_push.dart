import 'dart:async';

import 'package:ai_tutor/core/service_config.dart';
import 'package:ai_tutor/core/service_providers.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'exercise_push.g.dart';

abstract interface class ExercisePush {
  Future<String?> requestInstallation();
}

@riverpod
Future<ExercisePush?> exercisePush(Ref ref) async {
  final config = await ref.watch(serviceConfigProvider.future);
  if (kIsWeb && config.webPushKey == null) return null;
  return FirebaseExercisePush(config);
}

@riverpod
Stream<RemoteMessage> exercisePushEvents(Ref ref) => FirebaseMessaging.onMessage
    .where((message) => message.data['kind'] == 'exercise-draft');

class FirebaseExercisePush implements ExercisePush {
  const FirebaseExercisePush(this.config);

  final ServiceConfig config;

  @override
  Future<String?> requestInstallation() async {
    try {
      if (!Firebase.apps.any((app) => app.name == '[DEFAULT]')) {
        await Firebase.initializeApp(options: config.firebase);
      }
      final messaging = FirebaseMessaging.instance;
      final permission = await messaging.requestPermission(badge: false);
      if (permission.authorizationStatus != AuthorizationStatus.authorized &&
          permission.authorizationStatus != AuthorizationStatus.provisional) {
        return null;
      }
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        for (var attempt = 0; attempt < 10; attempt++) {
          if (await messaging.getAPNSToken() != null) break;
          if (attempt == 9) return null;
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
      }
      final registered = Completer<String>();
      final listener = messaging.onRegistered.listen((installation) {
        if (!registered.isCompleted) registered.complete(installation);
      });
      try {
        await messaging
            .register(vapidKey: kIsWeb ? config.webPushKey : null)
            .timeout(const Duration(seconds: 10));
        return await registered.future.timeout(const Duration(seconds: 5));
      } finally {
        await listener.cancel();
      }
    } on Exception {
      return null;
    } on UnsupportedError {
      return null;
    }
  }
}
