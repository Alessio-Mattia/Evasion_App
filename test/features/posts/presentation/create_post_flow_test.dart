import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/services/photo_picker.dart';
import 'package:evasion/features/connections/presentation/connect/connect_screen.dart';
import 'package:evasion/features/connections/presentation/friends/friends_picker_screen.dart';
import 'package:evasion/features/posts/domain/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_connections_repository.dart';
import '../../../helpers/fake_location_service.dart';
import '../../../helpers/fake_photo_picker.dart';
import '../../../helpers/fake_posts_repository.dart';
import '../../../helpers/pump_evasion_app.dart';

void main() {
  late FakePostsRepository posts;
  late FakeLocationService location;
  late FakePhotoPicker picker;
  late FakeConnectionsRepository connections;

  setUp(() {
    posts = FakePostsRepository();
    location = FakeLocationService();
    picker = FakePhotoPicker();
    connections = FakeConnectionsRepository()
      ..friends.addAll([
        testFriend(id: 'zoe', name: 'Zoé'),
        testFriend(id: 'noe', name: 'Noé'),
        testFriend(id: 'lea', name: 'Léa'),
      ]);
  });

  Future<void> openForm(WidgetTester tester) async {
    await pumpEvasionApp(
      tester,
      posts: posts,
      location: location,
      photoPicker: picker,
      connections: connections,
    );
    await tester.tap(find.byTooltip('Créer un post'));
    await tester.pumpAndSettle();
  }

  /// The test window is smaller than a phone: the form scrolls, and only
  /// builds what is near the screen.
  Future<void> show(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) await show(tester, finder);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> choosePhoto(WidgetTester tester) async {
    await tapVisible(tester, find.text('Ajouter une photo'));
    await tapVisible(tester, find.text('Choisir dans ma galerie'));
  }

  Finder publishButton() => find.widgetWithText(FilledButton, 'Publier');

  bool canPublish(WidgetTester tester) =>
      tester.widget<FilledButton>(publishButton()).onPressed != null;

  testWidgets('needs a photo, then publishes and goes home', (tester) async {
    await openForm(tester);
    expect(canPublish(tester), isFalse);

    await choosePhoto(tester);
    // Portrait 4:5, like the carousel pages.
    expect(picker.requestedShapes, [PhotoShape.portrait]);
    expect(canPublish(tester), isTrue);

    await tester.enterText(find.byType(TextField), 'Soleil sur les quais');
    await tapVisible(tester, publishButton());

    final (draft, position) = posts.createdDrafts.single;
    expect(position, testPosition);
    expect(draft.trimmedCaption, 'Soleil sur les quais');
    expect(draft.precision, PostPrecision.fuzzy);
    expect(draft.lifetime, const Duration(hours: 24));
    expect(find.text('Ton post est publié.'), findsOneWidget);
    expect(find.text('Nouveau post'), findsNothing);
  });

  testWidgets('the exact point asks first', (tester) async {
    await openForm(tester);
    await choosePhoto(tester);

    await tapVisible(tester, find.text('Point exact'));
    expect(find.text("Montrer l'endroit exact ?"), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(find.textContaining('une zone d'), findsOneWidget);

    await tapVisible(tester, find.text('Point exact'));
    await tester.tap(find.text("Montrer l'endroit exact"));
    await tester.pumpAndSettle();
    expect(
      find.text("Les autres voient l'endroit exact de ton post."),
      findsOne,
    );

    await tapVisible(tester, publishButton());
    expect(posts.createdDrafts.single.$1.precision, PostPrecision.exact);
  });

  testWidgets('the lifetime can be chosen', (tester) async {
    await openForm(tester);
    await choosePhoto(tester);

    await tapVisible(tester, find.text('6 h'));
    await tapVisible(tester, publishButton());

    expect(posts.createdDrafts.single.$1.lifetime, const Duration(hours: 6));
  });

  bool chipSelected(WidgetTester tester, String label) => tester
      .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
      .selected;

  testWidgets('a post can be for friends only', (tester) async {
    await openForm(tester);
    await choosePhoto(tester);
    expect(
      find.text('Tout le monde peut le voir sur la carte.'),
      findsOneWidget,
    );

    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Amis'));
    expect(find.text('Seuls tes amis peuvent le voir.'), findsOneWidget);
    await tapVisible(tester, publishButton());

    final draft = posts.createdDrafts.single.$1;
    expect(draft.audience, PostAudience.friends);
    expect(draft.sentAudienceIds, isEmpty);
  });

  testWidgets('a post can be for some friends, searched by name', (
    tester,
  ) async {
    await openForm(tester);
    await choosePhoto(tester);

    await tapVisible(tester, find.widgetWithText(ChoiceChip, "Liste d'amis"));
    expect(find.byType(FriendsPickerScreen), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Valider'))
          .onPressed,
      isNull,
    );

    await tester.enterText(find.byType(TextField), 'LEA');
    await tester.pumpAndSettle();
    expect(find.text('Noé, 23'), findsNothing);
    await tester.tap(find.text('Léa, 23'));
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zoé, 23'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider (2)'));
    await tester.pumpAndSettle();

    expect(find.byType(FriendsPickerScreen), findsNothing);
    expect(chipSelected(tester, "Liste d'amis"), isTrue);
    expect(find.text('2 amis choisis'), findsOneWidget);
    await tapVisible(tester, publishButton());

    final draft = posts.createdDrafts.single.$1;
    expect(draft.audience, PostAudience.selected);
    // In alphabetical order.
    expect(draft.sentAudienceIds, ['lea', 'zoe']);
  });

  testWidgets('the friends chosen can be changed', (tester) async {
    await openForm(tester);
    await choosePhoto(tester);
    await tapVisible(tester, find.widgetWithText(ChoiceChip, "Liste d'amis"));
    await tester.tap(find.text('Noé, 23'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider (1)'));
    await tester.pumpAndSettle();
    expect(find.text('1 ami choisi'), findsOneWidget);

    await tapVisible(tester, find.text('Modifier'));
    // Noé is still checked.
    expect(
      tester
          .widget<CheckboxListTile>(
            find.ancestor(
              of: find.text('Noé, 23'),
              matching: find.byType(CheckboxListTile),
            ),
          )
          .value,
      isTrue,
    );
    await tester.tap(find.text('Léa, 23'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Valider (2)'));
    await tester.pumpAndSettle();
    await tapVisible(tester, publishButton());

    expect(posts.createdDrafts.single.$1.sentAudienceIds, ['lea', 'noe']);
  });

  testWidgets('leaving the friends unchosen keeps the audience', (
    tester,
  ) async {
    await openForm(tester);
    await tapVisible(tester, find.widgetWithText(ChoiceChip, "Liste d'amis"));
    await tester.tap(find.text('Noé, 23'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.byType(FriendsPickerScreen), findsNothing);
    expect(chipSelected(tester, 'Tout le monde'), isTrue);
    expect(chipSelected(tester, "Liste d'amis"), isFalse);
  });

  testWidgets('without friends, choosing some leads to the QR code', (
    tester,
  ) async {
    connections.friends.clear();
    await openForm(tester);
    await tapVisible(tester, find.widgetWithText(ChoiceChip, "Liste d'amis"));

    expect(find.textContaining("Tu n'as pas encore d'amis"), findsOneWidget);
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();

    expect(find.byType(ConnectScreen), findsOneWidget);
  });

  testWidgets('a location refused for good leads to the settings', (
    tester,
  ) async {
    location.error = const LocationFailure(LocationProblem.deniedForever);
    await openForm(tester);
    await choosePhoto(tester);

    await tapVisible(tester, publishButton());

    expect(posts.createdDrafts, isEmpty);
    expect(find.textContaining('Autorise la localisation'), findsOneWidget);
    await tester.tap(find.text('Réglages'));
    await tester.pumpAndSettle();
    expect(location.settingsOpened, 1);
    // The form is kept, to publish once allowed.
    expect(find.text('Nouveau post'), findsOneWidget);
  });

  testWidgets('a full quota says why and keeps the form', (tester) async {
    posts.failure = const LimitReachedFailure();
    await openForm(tester);
    await choosePhoto(tester);

    await tapVisible(tester, publishButton());

    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Nouveau post'), findsOneWidget);
    expect(canPublish(tester), isTrue);
  });
}
