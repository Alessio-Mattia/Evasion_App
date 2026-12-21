import 'package:evasion/app/app.dart';
import 'package:evasion/app/app_overrides.dart';
import 'package:evasion/app/config/app_environment.dart';
import 'package:evasion/core/map/map_view.dart';
import 'package:evasion/core/push/push_messaging.dart';
import 'package:evasion/core/scanner/scanner_view.dart';
import 'package:evasion/core/services/location_service.dart';
import 'package:evasion/core/services/photo_picker.dart';
import 'package:evasion/core/storage/storage_images.dart';
import 'package:evasion/features/auth/data/supabase_auth_repository.dart';
import 'package:evasion/features/auth/domain/auth_repository.dart';
import 'package:evasion/features/chat/data/supabase_messages_repository.dart';
import 'package:evasion/features/connections/data/supabase_connections_repository.dart';
import 'package:evasion/features/connections/data/supabase_likes_repository.dart';
import 'package:evasion/features/encounters/data/supabase_encounters_repository.dart';
import 'package:evasion/features/groups/data/supabase_events_repository.dart';
import 'package:evasion/features/groups/data/supabase_groups_repository.dart';
import 'package:evasion/features/moderation/data/supabase_blocks_repository.dart';
import 'package:evasion/features/moderation/data/supabase_moderation_repository.dart';
import 'package:evasion/features/notifications/data/supabase_notifications_repository.dart';
import 'package:evasion/features/notifications/data/supabase_push_tokens_repository.dart';
import 'package:evasion/features/onboarding/data/supabase_onboarding_repository.dart';
import 'package:evasion/features/posts/data/supabase_posts_repository.dart';
import 'package:evasion/features/profile/data/supabase_profile_repository.dart';
import 'package:evasion/features/settings/data/supabase_settings_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_auth_repository.dart';
import 'fake_blocks_repository.dart';
import 'fake_connections_repository.dart';
import 'fake_encounters_repository.dart';
import 'fake_events_repository.dart';
import 'fake_groups_repository.dart';
import 'fake_likes_repository.dart';
import 'fake_location_service.dart';
import 'fake_map_view.dart';
import 'fake_messages_repository.dart';
import 'fake_moderation_repository.dart';
import 'fake_notifications_repository.dart';
import 'fake_photo_picker.dart';
import 'fake_posts_repository.dart';
import 'fake_profile_repositories.dart';
import 'fake_push_messaging.dart';
import 'fake_push_tokens_repository.dart';
import 'fake_scanner_view.dart';
import 'fake_settings_repository.dart';
import 'fake_storage_images.dart';

/// Starts the app without Supabase. By default a user with a complete profile
/// is already signed in, so the app opens on the tabs; pass [authRepository]
/// or [profiles] to change that, and [settings] to control the settings.
/// [photoPicker] replaces the phone's gallery and camera, [storageImages]
/// the links to private photos, [location] the phone's position and [posts]
/// the posts, [map] the native map, [connections] the friends and QR codes, [likes] the likes,
/// [scanner] the camera reading them, [messages] the conversations, and
/// [events] and [groups] the events and private groups, [moderation] the
/// reports, [blocks] the people blocked, [push] the phone's push
/// notifications (none by default, as without Firebase), [pushTokens] the
/// devices registered for them and [notifications] the notifications kept
/// in the app.
Future<void> pumpEvasionApp(
  WidgetTester tester, {
  AuthRepository? authRepository,
  FakeProfileStore? profiles,
  FakeSettingsRepository? settings,
  FakePhotoPicker? photoPicker,
  FakeStorageImages? storageImages,
  FakeLocationService? location,
  FakePostsRepository? posts,
  FakeMapView? map,
  FakeEncountersRepository? encounters,
  FakeConnectionsRepository? connections,
  FakeLikesRepository? likes,
  FakeScannerView? scanner,
  FakeMessagesRepository? messages,
  FakeEventsRepository? events,
  FakeGroupsRepository? groups,
  FakeModerationRepository? moderation,
  FakeBlocksRepository? blocks,
  FakePushMessaging? push,
  FakePushTokensRepository? pushTokens,
  FakeNotificationsRepository? notifications,
}) async {
  final store = profiles ?? FakeProfileStore(completeProfile(testUser.id));
  await tester.pumpWidget(
    ProviderScope(
      // The app retries failed loads after a delay; tests check each failure
      // as it is, without timers left running.
      retry: (_, _) => null,
      overrides: [
        appEnvironmentProvider.overrideWithValue(AppEnvironment.dev),
        authRepositoryProvider.overrideWithValue(
          authRepository ?? FakeAuthRepository(signedInUser: testUser),
        ),
        profileRepositoryProvider.overrideWithValue(store),
        onboardingRepositoryProvider.overrideWithValue(store),
        settingsRepositoryProvider.overrideWithValue(
          settings ?? FakeSettingsRepository(),
        ),
        photoPickerProvider.overrideWithValue(photoPicker ?? FakePhotoPicker()),
        storageImagesProvider.overrideWithValue(
          storageImages ?? FakeStorageImages(),
        ),
        locationServiceProvider.overrideWithValue(
          location ?? FakeLocationService(),
        ),
        postsRepositoryProvider.overrideWithValue(
          posts ?? FakePostsRepository(),
        ),
        encountersRepositoryProvider.overrideWithValue(
          encounters ?? FakeEncountersRepository(),
        ),
        connectionsRepositoryProvider.overrideWithValue(
          connections ?? FakeConnectionsRepository(),
        ),
        likesRepositoryProvider.overrideWithValue(
          likes ?? FakeLikesRepository(),
        ),
        messagesRepositoryProvider.overrideWithValue(
          messages ?? FakeMessagesRepository(),
        ),
        eventsRepositoryProvider.overrideWithValue(
          events ?? FakeEventsRepository(),
        ),
        groupsRepositoryProvider.overrideWithValue(
          groups ?? FakeGroupsRepository(),
        ),
        moderationRepositoryProvider.overrideWithValue(
          moderation ?? FakeModerationRepository(),
        ),
        blocksRepositoryProvider.overrideWithValue(
          blocks ?? FakeBlocksRepository(me: testUser.id),
        ),
        pushMessagingProvider.overrideWithValue(push),
        pushTokensRepositoryProvider.overrideWithValue(
          pushTokens ?? FakePushTokensRepository(),
        ),
        notificationsRepositoryProvider.overrideWithValue(
          notifications ?? FakeNotificationsRepository(),
        ),
        ...appOverrides,
        // The camera cannot run in widget tests either.
        scannerViewBuilderProvider.overrideWithValue(
          (scanner ?? FakeScannerView()).builder,
        ),
        // The native Mapbox map cannot run in widget tests.
        mapViewBuilderProvider.overrideWithValue(
          (map ?? FakeMapView()).builder,
        ),
      ],
      child: const EvasionApp(),
    ),
  );
  await tester.pumpAndSettle();
}
