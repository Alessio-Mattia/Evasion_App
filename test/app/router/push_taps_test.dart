import 'package:evasion/features/auth/presentation/sign_in_email_screen.dart';
import 'package:evasion/features/chat/presentation/conversation/conversation_screen.dart';
import 'package:evasion/features/chat/presentation/messaging_screen.dart';
import 'package:evasion/features/posts/presentation/map/posts_map_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_auth_repository.dart';
import '../../helpers/fake_messages_repository.dart';
import '../../helpers/fake_push_messaging.dart';
import '../../helpers/pump_evasion_app.dart';

void main() {
  late FakeMessagesRepository messages;
  late FakePushMessaging push;

  setUp(() {
    messages = FakeMessagesRepository()..friends['noe'] = 'Noé';
    messages.receive('noe', 'Tu es là ?');
    push = FakePushMessaging();
  });

  const fromNoe = {'type': 'message', 'conversation_id': 'conversation-noe'};

  testWidgets('a notification that launched the app opens its page', (
    tester,
  ) async {
    push.launchedFrom(fromNoe);

    await pumpEvasionApp(tester, messages: messages, push: push);

    expect(find.byType(ConversationScreen), findsOneWidget);
    expect(find.text('Tu es là ?'), findsOneWidget);
  });

  testWidgets('a notification tapped while the app runs opens its page, '
      'and back leads to the messages', (tester) async {
    await pumpEvasionApp(tester, messages: messages, push: push);
    expect(find.byType(PostsMapScreen), findsOneWidget);

    push.tap(fromNoe);
    await tester.pumpAndSettle();
    expect(find.byType(ConversationScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ConversationScreen), findsNothing);
    expect(find.byType(MessagingScreen), findsOneWidget);
  });

  testWidgets('a notification of a kind unknown leaves the app as it is', (
    tester,
  ) async {
    await pumpEvasionApp(tester, messages: messages, push: push);

    push.tap({'type': 'post_expiring_soon'});
    await tester.pumpAndSettle();

    expect(find.byType(PostsMapScreen), findsOneWidget);
  });

  testWidgets('signed out, a notification only opens the app', (tester) async {
    await pumpEvasionApp(
      tester,
      authRepository: FakeAuthRepository(),
      messages: messages,
      push: push,
    );

    push.tap(fromNoe);
    await tester.pumpAndSettle();

    expect(find.byType(SignInEmailScreen), findsOneWidget);
  });
}
