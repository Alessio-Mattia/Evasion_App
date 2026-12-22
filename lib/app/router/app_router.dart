import 'package:evasion/app/router/access_redirect.dart';
import 'package:evasion/app/router/access_status.dart';
import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/app/router/app_shell.dart';
import 'package:evasion/app/router/block_refresh.dart';
import 'package:evasion/app/router/chat_members.dart';
import 'package:evasion/app/router/group_chat.dart';
import 'package:evasion/app/router/notification_route.dart';
import 'package:evasion/app/router/other_profile_route.dart';
import 'package:evasion/app/startup/startup_screen.dart';
import 'package:evasion/core/models/geo_point.dart';
import 'package:evasion/features/auth/presentation/current_user.dart';
import 'package:evasion/features/auth/presentation/delete_account/delete_account_button.dart';
import 'package:evasion/features/auth/presentation/delete_account/delete_account_screen.dart';
import 'package:evasion/features/auth/presentation/sign_in_code_screen.dart';
import 'package:evasion/features/auth/presentation/sign_in_email_screen.dart';
import 'package:evasion/features/auth/presentation/sign_out_button.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_screen.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:evasion/features/chat/presentation/messaging_screen.dart';
import 'package:evasion/features/connections/presentation/connect/connect_screen.dart';
import 'package:evasion/features/connections/presentation/friends/friends_picker_screen.dart';
import 'package:evasion/features/connections/presentation/friends/friends_screen.dart';
import 'package:evasion/features/connections/presentation/likes/likes_screen.dart';
import 'package:evasion/features/encounters/presentation/crossing_note.dart';
import 'package:evasion/features/encounters/presentation/crossings_screen.dart';
import 'package:evasion/features/groups/presentation/create_group/create_group_screen.dart';
import 'package:evasion/features/groups/presentation/group_page/group_page_screen.dart';
import 'package:evasion/features/groups/presentation/groups_controller.dart';
import 'package:evasion/features/groups/presentation/invitations/group_invitations.dart';
import 'package:evasion/features/moderation/domain/report.dart';
import 'package:evasion/features/moderation/presentation/blocks/blocked_people_button.dart';
import 'package:evasion/features/moderation/presentation/blocks/blocked_people_screen.dart';
import 'package:evasion/features/moderation/presentation/report/report_sheet.dart';
import 'package:evasion/features/notifications/presentation/notifications_button.dart';
import 'package:evasion/features/notifications/presentation/notifications_screen.dart';
import 'package:evasion/features/onboarding/presentation/onboarding_screen.dart';
import 'package:evasion/features/posts/presentation/create_post/create_post_screen.dart';
import 'package:evasion/features/posts/presentation/map/posts_map_screen.dart';
import 'package:evasion/features/posts/presentation/place_picker/place_picker_screen.dart';
import 'package:evasion/features/profile/domain/page_draft.dart';
import 'package:evasion/features/profile/presentation/editor/edit_page_screen.dart';
import 'package:evasion/features/profile/presentation/editor/new_page_screen.dart';
import 'package:evasion/features/profile/presentation/own_profile.dart';
import 'package:evasion/features/profile/presentation/profile_edit/edit_profile_screen.dart';
import 'package:evasion/features/profile/presentation/profile_screen.dart';
import 'package:evasion/features/settings/presentation/invisible_notice.dart';
import 'package:evasion/features/settings/presentation/settings_button.dart';
import 'package:evasion/features/settings/presentation/settings_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_router.g.dart';

@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  // The router is built once; this notifier makes it re-run its redirect
  // whenever the access status changes (sign-in, profile loaded, onboarding
  // done, sign-out).
  final status = ValueNotifier(ref.read(accessStatusProvider));
  ref.listen(accessStatusProvider, (_, next) => status.value = next);

  final router = GoRouter(
    initialLocation: AppRoutes.map,
    refreshListenable: status,
    redirect: (context, state) =>
        accessRedirect(status: status.value, location: state.matchedLocation),
    routes: [
      GoRoute(
        path: AppRoutes.startup,
        builder: (context, state) => const StartupScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (context, state) => OnboardingScreen(
          // Reading the profile again moves a now complete user to the app.
          onProfileSaved: () => ref.invalidate(ownProfileProvider),
        ),
      ),
      GoRoute(
        path: AppRoutes.signIn,
        builder: (context, state) => const SignInEmailScreen(),
        routes: [
          GoRoute(
            path: 'code',
            // Without an email there is no code to check: back to step one.
            redirect: (context, state) =>
                state.uri.queryParameters[AppRoutes.emailParameter] == null
                ? AppRoutes.signIn
                : null,
            builder: (context, state) => SignInCodeScreen(
              email: state.uri.queryParameters[AppRoutes.emailParameter]!,
            ),
          ),
        ],
      ),
      // Over the tabs, without the tab bar, like in the design canvas.
      GoRoute(
        path: AppRoutes.newPost,
        builder: (context, state) => switch (ref.read(currentUserProvider)) {
          final user? => CreatePostScreen(userId: user.id),
          // Only while signing out: the redirect then leaves the app.
          null => const SizedBox.shrink(),
        },
        routes: [
          GoRoute(
            path: 'place',
            builder: (context, state) =>
                PlacePickerScreen(initialPlace: state.extra as GeoPoint?),
          ),
          GoRoute(
            path: 'audience',
            builder: (context, state) => FriendsPickerScreen(
              initialIds: state.extra as List<String>? ?? const [],
              onConnect: () => context.push(AppRoutes.connect),
            ),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.newGroup,
        builder: (context, state) => switch (ref.read(currentUserProvider)) {
          final user? => CreateGroupScreen(
            onCreated: (conversationId) =>
                openGroupChat(context, ref, user.id, conversationId),
          ),
          null => const SizedBox.shrink(),
        },
        routes: [
          GoRoute(
            path: 'friends',
            builder: (context, state) => FriendsPickerScreen(
              initialIds: state.extra as List<String>? ?? const [],
              onConnect: () => context.push(AppRoutes.connect),
            ),
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.notifications,
        builder: (context, state) => switch (ref.read(currentUserProvider)) {
          final user? => NotificationsScreen(
            userId: user.id,
            routeOf: routeForNotification,
          ),
          null => const SizedBox.shrink(),
        },
      ),
      GoRoute(
        path: AppRoutes.connect,
        builder: (context, state) => ConnectScreen(
          // Leaves the connect screen for good: back never shows the
          // connection message again.
          onOpenProfile: (userId) =>
              context.go(AppRoutes.newFriendProfile(userId)),
        ),
      ),
      // indexedStack keeps each tab alive, so its state survives tab switches.
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => AppShell(
          navigationShell: navigationShell,
          currentPath: state.uri.path,
        ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.map,
                builder: (context, state) =>
                    switch (ref.read(currentUserProvider)) {
                      final user? => PostsMapScreen(
                        userId: user.id,
                        notificationsButton: NotificationsButton(
                          userId: user.id,
                          onPressed: () =>
                              context.push(AppRoutes.notifications),
                        ),
                        onReport: (postId) => showReportSheet(
                          context,
                          target: ReportTarget.post,
                          targetId: postId,
                        ),
                      ),
                      null => const SizedBox.shrink(),
                    },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.crossings,
                builder: (context, state) =>
                    const CrossingsScreen(visibilityNotice: InvisibleNotice()),
                routes: [
                  GoRoute(
                    path: 'profile/:${AppRoutes.userIdParameter}',
                    builder: (context, state) => otherProfileScreen(
                      context,
                      ref,
                      state.pathParameters[AppRoutes.userIdParameter]!,
                      afterBlock: AppRoutes.crossings,
                      meetingNote: switch (state.uri.queryParameters[AppRoutes
                          .crossingParameter]) {
                        final id? => CrossingNote(crossingId: id),
                        null => null,
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.messages,
                builder: (context, state) => switch (ref.read(
                  currentUserProvider,
                )) {
                  // Opened anew on the private tab when a link asks for it.
                  final user? => MessagingScreen(
                    key: ValueKey(state.uri.query),
                    userId: user.id,
                    privateHeader: GroupInvitations(
                      onAccepted: (conversationId) =>
                          openGroupChat(context, ref, user.id, conversationId),
                    ),
                    onNewGroup: () => context.push(AppRoutes.newGroup),
                    onRefresh: () =>
                        ref.read(groupsControllerProvider.notifier).refresh(),
                  ),
                  // Only while signing out: the redirect then leaves the tabs.
                  null => const SizedBox.shrink(),
                },
                routes: [
                  GoRoute(
                    path: 'friends',
                    builder: (context, state) => switch (ref.read(
                      currentUserProvider,
                    )) {
                      final user? => FriendsScreen(
                        // The list of friends gives way to the conversation:
                        // back returns to the messages.
                        onWrite: (friendId) async {
                          final id = await ref
                              .read(
                                conversationsControllerProvider(user.id)
                                    .notifier,
                              )
                              .open(friendId);
                          if (context.mounted) {
                            context.pushReplacement(AppRoutes.conversation(id));
                          }
                        },
                        onOpenProfile: (friendId) =>
                            context.push(AppRoutes.friendProfile(friendId)),
                        onConnect: () => context.push(AppRoutes.connect),
                        // The conversation becomes read only.
                        onRemoved: () => ref
                            .read(
                              conversationsControllerProvider(user.id).notifier,
                            )
                            .refresh(),
                      ),
                      null => const SizedBox.shrink(),
                    },
                    routes: [
                      GoRoute(
                        path: 'profile/:${AppRoutes.userIdParameter}',
                        builder: (context, state) => otherProfileScreen(
                          context,
                          ref,
                          state.pathParameters[AppRoutes.userIdParameter]!,
                          afterBlock: AppRoutes.friends,
                        ),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'likes',
                    builder: (context, state) => LikesScreen(
                      onOpenProfile: (friendId) =>
                          context.push(AppRoutes.likeProfile(friendId)),
                    ),
                    routes: [
                      GoRoute(
                        path: 'profile/:${AppRoutes.userIdParameter}',
                        builder: (context, state) => otherProfileScreen(
                          context,
                          ref,
                          state.pathParameters[AppRoutes.userIdParameter]!,
                          afterBlock: AppRoutes.likes,
                        ),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'conversation/:${AppRoutes.conversationIdParameter}',
                    builder: (context, state) {
                      final conversationId = state
                          .pathParameters[AppRoutes.conversationIdParameter]!;
                      return switch (ref.read(currentUserProvider)) {
                        final user? => ConversationScreen(
                          userId: user.id,
                          conversationId: conversationId,
                          loadMembers: (party) => chatMembersOf(ref, party),
                          onOpenProfile: (friendId) => context.push(
                            AppRoutes.conversationProfile(
                              conversationId,
                              friendId,
                            ),
                          ),
                          onOpenGroup: (groupId) => context.push(
                            AppRoutes.groupPage(conversationId, groupId),
                          ),
                          onReport: (messageId) => showReportSheet(
                            context,
                            target: ReportTarget.message,
                            targetId: messageId,
                          ),
                        ),
                        null => const SizedBox.shrink(),
                      };
                    },
                    routes: [
                      GoRoute(
                        path: 'profile/:${AppRoutes.userIdParameter}',
                        builder: (context, state) => otherProfileScreen(
                          context,
                          ref,
                          state.pathParameters[AppRoutes.userIdParameter]!,
                          // The conversation is gone with the friendship.
                          afterBlock: AppRoutes.messages,
                        ),
                      ),
                      GoRoute(
                        path: 'group/:${AppRoutes.groupIdParameter}',
                        builder: (context, state) {
                          final conversationId =
                              state.pathParameters[AppRoutes
                                  .conversationIdParameter]!;
                          final groupId =
                              state.pathParameters[AppRoutes.groupIdParameter]!;
                          return switch (ref.read(currentUserProvider)) {
                            final user? => GroupPageScreen(
                              groupId: groupId,
                              userId: user.id,
                              onOpenProfile: (memberId) => context.push(
                                AppRoutes.groupMemberProfile(
                                  conversationId,
                                  groupId,
                                  memberId,
                                ),
                              ),
                              onChooseFriends: (memberIds) =>
                                  context.push<List<String>>(
                                    AppRoutes.groupInvite(
                                      conversationId,
                                      groupId,
                                    ),
                                    extra: memberIds,
                                  ),
                              onChanged: () => refreshChats(ref, user.id),
                              onLeft: () async {
                                await refreshChats(ref, user.id);
                                if (context.mounted) {
                                  context.go(AppRoutes.messages);
                                }
                              },
                            ),
                            null => const SizedBox.shrink(),
                          };
                        },
                        routes: [
                          GoRoute(
                            path: 'invite',
                            builder: (context, state) => FriendsPickerScreen(
                              initialIds: const [],
                              hiddenIds:
                                  state.extra as List<String>? ?? const [],
                              onConnect: () => context.push(AppRoutes.connect),
                            ),
                          ),
                          GoRoute(
                            path: 'profile/:${AppRoutes.userIdParameter}',
                            builder: (context, state) => otherProfileScreen(
                              context,
                              ref,
                              state.pathParameters[AppRoutes.userIdParameter]!,
                              afterBlock: AppRoutes.groupPage(
                                state.pathParameters[AppRoutes
                                    .conversationIdParameter]!,
                                state.pathParameters[AppRoutes
                                    .groupIdParameter]!,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'friend/:${AppRoutes.userIdParameter}',
                    // Reached from the connect screen, which is gone: the
                    // tab bar leads elsewhere.
                    builder: (context, state) => otherProfileScreen(
                      context,
                      ref,
                      state.pathParameters[AppRoutes.userIdParameter]!,
                      afterBlock: AppRoutes.messages,
                      showBackButton: false,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.profile,
                builder: (context, state) => switch (ref.read(
                  currentUserProvider,
                )) {
                  final user? => ProfileScreen(
                    userId: user.id,
                    settingsButton: const SettingsButton(),
                  ),
                  // Only while signing out: the redirect then leaves the tabs.
                  null => const SizedBox.shrink(),
                },
                routes: [
                  GoRoute(
                    path: 'edit',
                    builder: (context, state) =>
                        switch (ref.read(currentUserProvider)) {
                          final user? => EditProfileScreen(userId: user.id),
                          null => const SizedBox.shrink(),
                        },
                  ),
                  GoRoute(
                    path: 'pages/new/:${AppRoutes.pageTypeParameter}',
                    builder: (context, state) {
                      final type = PageType.fromCode(
                        state.pathParameters[AppRoutes.pageTypeParameter]!,
                      );
                      final user = ref.read(currentUserProvider);
                      // An unknown template, or signing out: nothing to edit.
                      if (type == null || user == null) {
                        return const SizedBox.shrink();
                      }
                      return NewPageScreen(userId: user.id, type: type);
                    },
                  ),
                  GoRoute(
                    path: 'pages/:${AppRoutes.pageIdParameter}',
                    builder: (context, state) => switch (ref.read(
                      currentUserProvider,
                    )) {
                      final user? => EditPageScreen(
                        userId: user.id,
                        pageId:
                            state.pathParameters[AppRoutes.pageIdParameter]!,
                      ),
                      null => const SizedBox.shrink(),
                    },
                  ),
                  // Inside the profile tab, so that the tab bar stays visible.
                  GoRoute(
                    path: 'settings',
                    builder: (context, state) => const SettingsScreen(
                      signOutButton: SignOutButton(),
                      deleteAccountButton: DeleteAccountButton(),
                      blockedPeopleButton: BlockedPeopleButton(),
                    ),
                    routes: [
                      GoRoute(
                        path: 'blocked',
                        builder: (context, state) => BlockedPeopleScreen(
                          onUnblocked: () => refreshAfterBlockChange(ref),
                        ),
                      ),
                      GoRoute(
                        path: 'delete-account',
                        builder: (context, state) =>
                            const DeleteAccountScreen(),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    status.dispose();
  });
  return router;
}
