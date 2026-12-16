import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase settings of the current environment, from `env/<environment>.json`
/// through `--dart-define-from-file`. Firebase only sends the push
/// notifications; without these values the app runs without them, as on the
/// local Supabase stack.
class FirebaseConfig {
  const FirebaseConfig({
    required this.projectId,
    required this.messagingSenderId,
    required this.androidApiKey,
    required this.androidAppId,
    required this.iosApiKey,
    required this.iosAppId,
  });

  /// Reads the values injected at build time by `--dart-define-from-file`.
  factory FirebaseConfig.fromEnvironment() => const FirebaseConfig(
    projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
    messagingSenderId: String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
    androidApiKey: String.fromEnvironment('FIREBASE_ANDROID_API_KEY'),
    androidAppId: String.fromEnvironment('FIREBASE_ANDROID_APP_ID'),
    iosApiKey: String.fromEnvironment('FIREBASE_IOS_API_KEY'),
    iosAppId: String.fromEnvironment('FIREBASE_IOS_APP_ID'),
  );

  final String projectId;
  final String messagingSenderId;
  final String androidApiKey;
  final String androidAppId;
  final String iosApiKey;
  final String iosAppId;

  /// The options to start Firebase with on [platform], or null when this
  /// environment has none for it.
  FirebaseOptions? optionsFor(TargetPlatform platform) {
    final (apiKey, appId) = switch (platform) {
      TargetPlatform.android => (androidApiKey, androidAppId),
      TargetPlatform.iOS => (iosApiKey, iosAppId),
      _ => ('', ''),
    };
    if ([apiKey, appId, projectId, messagingSenderId].any((v) => v.isEmpty)) {
      return null;
    }
    return FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: messagingSenderId,
      projectId: projectId,
    );
  }
}
