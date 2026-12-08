import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_screen.dart';
import 'package:evasion/features/connections/presentation/connect/connect_screen.dart';
import 'package:evasion/features/connections/presentation/friends/friend_tile.dart';
import 'package:evasion/features/connections/presentation/friends/friends_screen.dart';
import 'package:evasion/features/profile/domain/public_profile.dart';
import 'package:evasion/features/profile/presentation/other_profile/other_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_connections_repository.dart';
import '../../../helpers/fake_messages_repository.dart';
import '../../../helpers/fake_profile_repositories.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakeConnectionsRepository connections;
  late FakeMessagesRepository messages;
  late FakeProfileStore profiles;

  /// Makes [name] a friend, for both the friends list and the messages.
  void befriend(String id, String name) {
    connections.friends.add(testFriend(id: id, name: name));
    messages.friends[id] = name;
  }

  setUp(() {
    connections = FakeConnectionsRepository();
    messages = FakeMessagesRepository();
    profiles = FakeProfileStore(completeProfile(testUser.id))
      ..others['noe'] = const PublicProfile(
        id: 'noe',
        displayName: 'Noé',
        age: 22,
        isStudentVerified: true,
      );
  });

  /// Opens the messages tab, then the friends list.
  Future<void> openFriends(WidgetTester tester) async {
    await pumpEvasionApp(
      tester,
      connections: connections,
      messages: messages,
      profiles: profiles,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Messages'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Écrire à un ami'));
    await tester.pumpAndSettle();
  }

  /// Lets an open conversation mark itself as read and the list reload,
  /// then leaves the app, which stops their timers.
  Future<void> closeApp(WidgetTester tester) async {
    await tester.pump(
      BusinessRules.markAsReadDelay + BusinessRules.conversationsReloadDelay,
    );
    await tester.pumpWidget(const SizedBox());
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(TextField),
      ),
      query,
    );
    await tester.pumpAndSettle();
  }

  Future<void> openMenuOf(WidgetTester tester, String nameAndAge) async {
    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text(nameAndAge),
          matching: find.byType(FriendTile),
        ),
        matching: find.byTooltip('Options'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('friends are in alphabetical order, whatever the accents', (
    tester,
  ) async {
    befriend('zoe', 'Zoé');
    befriend('emile', 'émile');
    befriend('noe', 'Noé');
    befriend('lea', 'Léa');

    await openFriends(tester);

    final names = [
      for (final tile in tester.widgetList<FriendTile>(find.byType(FriendTile)))
        tile.friend.displayName,
    ];
    expect(names, ['émile', 'Léa', 'Noé', 'Zoé']);
  });

  testWidgets('the search ignores case and accents', (tester) async {
    befriend('noe', 'Noé');
    befriend('lea', 'Léa');

    await openFriends(tester);
    await search(tester, 'LEA');

    expect(find.text('Léa, 23'), findsOneWidget);
    expect(find.text('Noé, 23'), findsNothing);

    await search(tester, ' xyz ');

    expect(find.byType(FriendTile), findsNothing);
    expect(find.text("Aucun ami ne s'appelle « xyz »"), findsOneWidget);
  });

  testWidgets('a friend opens the conversation already there', (tester) async {
    befriend('noe', 'Noé');
    final id = await messages.openConversation('noe');
    messages.receive('noe', 'Salut !');

    await openFriends(tester);
    await tester.tap(find.text('Noé, 23'));
    await tester.pumpAndSettle();

    expect(find.byType(ConversationScreen), findsOneWidget);
    expect(find.text('Salut !'), findsOneWidget);
    expect(messages.conversations, {'noe': id});

    // The friends list made way for the conversation: back is the list
    // of conversations.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(FriendsScreen), findsNothing);
    expect(find.byTooltip('Écrire à un ami'), findsOneWidget);

    await closeApp(tester);
  });

  testWidgets('a conversation left empty is not listed', (tester) async {
    befriend('lea', 'Léa');

    await openFriends(tester);
    await tester.tap(find.text('Léa, 23'));
    await tester.pumpAndSettle();

    expect(messages.conversations.keys, ['lea']);
    expect(find.byType(ConversationScreen), findsOneWidget);
    // Its header knows who it is with.
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Léa')),
      findsOneWidget,
    );

    // Back without writing: no empty conversation in the list.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Léa'), findsNothing);

    // Opened again, then written to: now it is.
    await tester.tap(find.byTooltip('Écrire à un ami'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Léa, 23'));
    await tester.pumpAndSettle();
    expect(messages.conversations.keys, ['lea']);
    await tester.enterText(find.byType(TextField), 'Salut !');
    await tester.pump();
    await tester.tap(find.byTooltip('Envoyer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Léa'), findsOneWidget);
    expect(find.text('Toi : Salut !'), findsOneWidget);

    await closeApp(tester);
  });

  testWidgets('a conversation that cannot open says why', (tester) async {
    befriend('noe', 'Noé');

    await openFriends(tester);
    messages.failure = const NetworkFailure();
    await tester.tap(find.text('Noé, 23'));
    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.byType(FriendsScreen), findsOneWidget);
  });

  testWidgets('the menu opens the profile of the friend', (tester) async {
    befriend('noe', 'Noé');

    await openFriends(tester);
    await openMenuOf(tester, 'Noé, 23');
    await tester.tap(find.text('Voir le profil'));
    await tester.pumpAndSettle();

    expect(find.byType(OtherProfileScreen), findsOneWidget);
    expect(find.text('Noé, 22'), findsOneWidget);
  });

  testWidgets('removing a friend asks first', (tester) async {
    befriend('noe', 'Noé');
    befriend('lea', 'Léa');
    await messages.openConversation('noe');

    await openFriends(tester);
    await openMenuOf(tester, 'Noé, 23');
    await tester.tap(find.text('Retirer de mes amis'));
    await tester.pumpAndSettle();

    expect(find.text('Retirer Noé de tes amis ?'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(connections.friends, hasLength(2));
    expect(find.text('Noé, 23'), findsOneWidget);

    final fetches = messages.fetches;
    await openMenuOf(tester, 'Noé, 23');
    await tester.tap(find.text('Retirer de mes amis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retirer'));
    await tester.pumpAndSettle();

    expect(connections.friends.map((friend) => friend.userId), ['lea']);
    expect(find.text('Noé, 23'), findsNothing);
    expect(find.text('Léa, 23'), findsOneWidget);
    // The conversations reload, to show that Noé can no longer be written to.
    expect(messages.fetches, greaterThan(fetches));
  });

  testWidgets('without friends, the list leads to the QR code', (tester) async {
    await openFriends(tester);

    expect(find.textContaining("Tu n'as pas encore d'amis"), findsOneWidget);
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();

    expect(find.byType(ConnectScreen), findsOneWidget);
  });

  testWidgets('a list that cannot load can be loaded again', (tester) async {
    befriend('noe', 'Noé');
    connections.failure = const NetworkFailure();

    await openFriends(tester);
    expect(find.byType(FriendTile), findsNothing);

    connections.failure = null;
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();

    expect(find.text('Noé, 23'), findsOneWidget);
  });
}
