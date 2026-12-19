import 'package:evasion/app/app.dart';
import 'package:evasion/app/app_overrides.dart';
import 'package:evasion/app/config/app_environment.dart';
import 'package:evasion/app/config/supabase_config.dart';
import 'package:evasion/app/theme/app_fonts.dart';
import 'package:evasion/core/map/map_config.dart';
import 'package:evasion/core/push/firebase_config.dart';
import 'package:evasion/core/push/push_messaging.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> bootstrap(AppEnvironment environment) async {
  assert(
    appFlavor == environment.name,
    'Entry point "${environment.name}" launched with native flavor '
    '"$appFlavor": pass the matching --flavor.',
  );

  WidgetsFlutterBinding.ensureInitialized();
  AppFonts.registerLicenses();
  MapConfig.fromEnvironment().apply();

  final supabaseConfig = SupabaseConfig.fromEnvironment();
  await Supabase.initialize(
    url: supabaseConfig.url,
    publishableKey: supabaseConfig.publishableKey,
  );

  // Only for the push notifications, when the environment has Firebase: if
  // it fails to start (a wrong value in env/*.json), the app runs without.
  final hasPush = await _startFirebase(
    FirebaseConfig.fromEnvironment().optionsFor(defaultTargetPlatform),
  );

  runApp(
    ProviderScope(
      overrides: [
        appEnvironmentProvider.overrideWithValue(environment),
        if (hasPush)
          pushMessagingProvider.overrideWithValue(
            FirebasePushMessaging(FirebaseMessaging.instance),
          ),
        ...appOverrides,
      ],
      child: const EvasionApp(),
    ),
  );
}

/// Starts Firebase with [options]. Returns whether it runs.
Future<bool> _startFirebase(FirebaseOptions? options) async {
  if (options == null) return false;
  try {
    await Firebase.initializeApp(options: options);
    return true;
  } on Exception catch (error) {
    debugPrint('Firebase did not start, no push notifications: $error');
    return false;
  }
}
