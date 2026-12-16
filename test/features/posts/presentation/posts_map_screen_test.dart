import 'package:evasion/core/config/business_rules.dart';
import 'package:evasion/core/errors/app_failure.dart';
import 'package:evasion/core/map/map_view.dart';
import 'package:evasion/core/models/geo_point.dart';
import 'package:evasion/features/moderation/domain/report.dart';
import 'package:evasion/features/posts/domain/post.dart';
import 'package:evasion/features/posts/presentation/map/post_card.dart';
import 'package:evasion/features/posts/presentation/map/posts_map_screen.dart';
import 'package:evasion/l10n/generated/app_localizations_fr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_location_service.dart';
import '../../../helpers/fake_map_view.dart';
import '../../../helpers/fake_moderation_repository.dart';
import '../../../helpers/fake_posts_repository.dart';
import '../../../helpers/pump_evasion_app.dart';
import 'map_feed_controller_test.dart' show lausanne, post, switzerland;

void main() {
  late FakePostsRepository posts;
  late FakeLocationService location;
  late FakeMapView map;
  late FakeModerationRepository moderation;

  setUp(() {
    posts = FakePostsRepository();
    location = FakeLocationService();
    map = FakeMapView();
    moderation = FakeModerationRepository();
  });

  Future<void> openMap(WidgetTester tester) async {
    await pumpEvasionApp(
      tester,
      posts: posts,
      location: location,
      map: map,
      moderation: moderation,
    );
  }

  Future<void> showArea(WidgetTester tester, GeoBounds area) async {
    map.showArea(area);
    await tester.pumpAndSettle();
  }

  test('time left is said in the largest whole unit', () {
    final l10n = AppLocalizationsFr();
    final now = DateTime(2026, 11, 26, 12);

    expect(
      timeLeft(l10n, now.add(const Duration(days: 3)), now),
      'encore 3 jours',
    );
    expect(
      timeLeft(l10n, now.add(const Duration(hours: 5)), now),
      'encore 5 h',
    );
    expect(
      timeLeft(l10n, now.add(const Duration(minutes: 20)), now),
      'encore 20 min',
    );
    expect(
      timeLeft(l10n, now.add(const Duration(seconds: 10)), now),
      'encore 1 min',
    );
  });

  testWidgets('the map fills the screen above the tabs', (tester) async {
    await openMap(tester);

    // It once took only the width of the title.
    final screen = tester.getSize(find.byType(PostsMapScreen));
    expect(tester.getSize(find.byKey(FakeMapView.key)).width, screen.width);
  });

  testWidgets('opens on the campus, then moves to the phone', (tester) async {
    await openMap(tester);

    expect(map.props!.initialCenter, BusinessRules.mapDefaultCenter);
    expect(map.props!.focus, testPosition);
    expect(map.props!.showUserLocation, isTrue);
  });

  testWidgets('without the location, stays on the campus', (tester) async {
    location.error = const LocationFailure(LocationProblem.denied);

    await openMap(tester);

    expect(map.props!.focus, isNull);
    expect(map.props!.showUserLocation, isFalse);
  });

  testWidgets('shows the posts of the area, blurred ones as areas', (
    tester,
  ) async {
    posts.othersPosts.addAll([
      post('blurred'),
      post('exact', precision: PostPrecision.exact),
    ]);
    await openMap(tester);

    await showArea(tester, lausanne);

    final shapes = {for (final marker in map.markers) marker.id: marker.shape};
    expect(shapes['blurred'], isA<MapArea>());
    expect(shapes['exact'], isA<MapPoint>());
  });

  testWidgets('zoomed out too far, asks to zoom in', (tester) async {
    await openMap(tester);

    await showArea(tester, switzerland);

    expect(find.text('Zoome pour voir les posts'), findsOneWidget);
    expect(posts.requestedAreas, isEmpty);
  });

  testWidgets('a tap shows the post, and pins it', (tester) async {
    posts.othersPosts.add(
      post('p1').copyWith(caption: 'Soleil sur les quais', authorName: 'Léa'),
    );
    await openMap(tester);
    await showArea(tester, lausanne);

    map.tapMarker('p1');
    await tester.pumpAndSettle();

    expect(find.text('Soleil sur les quais'), findsOneWidget);
    expect(find.text('Léa'), findsOneWidget);
    expect(find.textContaining('encore'), findsOneWidget);
    expect(map.props!.selectedId, 'p1');

    await tester.tap(find.byTooltip('Épingler'));
    await tester.pumpAndSettle();
    expect(posts.pins, {'p1'});
    expect(find.byTooltip("Retirer l'épingle"), findsOneWidget);

    map.tapEmpty();
    await tester.pumpAndSettle();
    expect(find.byType(PostCard), findsNothing);
  });

  Finder sendButton() => find.widgetWithText(FilledButton, 'Envoyer');

  bool canSend(WidgetTester tester) =>
      tester.widget<FilledButton>(sendButton()).onPressed != null;

  Future<void> openReport(WidgetTester tester) async {
    await openMap(tester);
    await showArea(tester, lausanne);
    map.tapMarker('p1');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Signaler'));
    await tester.pumpAndSettle();
  }

  testWidgets('a post reported leaves the map', (tester) async {
    posts.posts.addAll([post('p1'), post('p2')]);
    await openReport(tester);

    expect(find.text('Signaler ce post'), findsOneWidget);
    // The reasons for a post: no fake profile.
    expect(find.text('Faux profil ou usurpation'), findsNothing);
    expect(canSend(tester), isFalse);

    await tester.tap(find.text('Spam ou arnaque'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Précisions (facultatif)'),
      'Une pub pour un casino',
    );
    await tester.pumpAndSettle();
    await tester.tap(sendButton());
    await tester.pumpAndSettle();

    expect(moderation.reports.single, (
      target: ReportTarget.post,
      targetId: 'p1',
      reason: ReportReason.spam,
      details: 'Une pub pour un casino',
    ));
    expect(find.text('Signaler ce post'), findsNothing);
    expect(find.byType(PostCard), findsNothing);
    expect(map.props!.markers.map((marker) => marker.id), ['p2']);
    expect(find.textContaining('Merci, on va regarder.'), findsOneWidget);
  });

  testWidgets('a report refused says why and keeps the post', (tester) async {
    posts.posts.add(post('p1'));
    moderation.failure = const LimitReachedFailure();
    await openReport(tester);

    await tester.tap(find.text('Contenu inapproprié'));
    await tester.pumpAndSettle();
    await tester.tap(sendButton());
    await tester.pumpAndSettle();

    expect(find.textContaining('beaucoup de signalements'), findsOneWidget);
    expect(find.text('Signaler ce post'), findsOneWidget);

    // Closed without sending: the post stays.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(PostCard), findsOneWidget);
    expect(moderation.reports, isEmpty);
  });

  testWidgets('the user cannot report their own post', (tester) async {
    posts.posts.add(post('p1').copyWith(authorId: testUser.id));
    await openMap(tester);
    await showArea(tester, lausanne);
    map.tapMarker('p1');
    await tester.pumpAndSettle();

    expect(find.byType(PostCard), findsOneWidget);
    expect(find.byTooltip('Signaler'), findsNothing);
  });
}
