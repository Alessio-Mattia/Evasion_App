import 'package:evasion/features/notifications/domain/app_notification.dart';
import 'package:evasion/features/notifications/presentation/notification_text.dart';
import 'package:evasion/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr'));
  final l10n = lookupAppLocalizations(const Locale('fr'));

  String text(
    NotificationKind kind, {
    String? name = 'Noé',
    String? title = 'Pique-nique',
    RemovalReason? reason,
    DateTime? postCreatedAt,
  }) => notificationText(
    l10n,
    AppNotification(
      id: 'n1',
      kind: kind,
      createdAt: DateTime.utc(2026, 12, 21, 10),
      userId: name == null ? null : 'noe',
      displayName: name,
      groupTitle: title,
      removalReason: reason,
      postCreatedAt: postCreatedAt,
    ),
    locale: 'fr',
  );

  test('a match and its cancellation name the person', () {
    expect(text(NotificationKind.match), contains('Noé'));
    expect(text(NotificationKind.matchCancelled), contains('Noé'));
  });

  test('every kind about an event or a group names its title', () {
    for (final kind in NotificationKind.values) {
      if (!kind.isAboutEvent && !kind.isAboutPrivateGroup) continue;
      expect(text(kind), contains('« Pique-nique »'), reason: kind.code);
    }
  });

  test('without the person, blocked by the user, no name is given', () {
    for (final kind in [
      NotificationKind.eventRequest,
      NotificationKind.eventAccepted,
      NotificationKind.groupInvited,
    ]) {
      expect(text(kind), contains('Noé'), reason: kind.code);
      final anonymous = text(kind, name: null);
      expect(anonymous, isNot(contains('null')), reason: kind.code);
      expect(anonymous, contains('« Pique-nique »'), reason: kind.code);
    }
  });

  test('a cancelled event says nothing of a take-down', () {
    expect(
      text(NotificationKind.eventCancelled, name: null),
      '« Pique-nique » a été annulé',
    );
  });

  test('the organizer learns why their event was taken down', () {
    expect(
      text(
        NotificationKind.eventTakenDown,
        name: null,
        reason: RemovalReason.spam,
      ),
      contains('spam ou arnaque'),
    );
  });

  test('a post taken down gives its day, at the phone time, and why', () {
    // 23:30 UTC is already the next day in Switzerland.
    final createdAt = DateTime.utc(2026, 12, 11, 23, 30);
    final day = createdAt.toLocal().day;
    expect(
      text(
        NotificationKind.postTakenDown,
        name: null,
        title: null,
        reason: RemovalReason.harassment,
        postCreatedAt: createdAt,
      ),
      'Ton post du $day décembre a été retiré après des signalements : '
      'harcèlement ou menaces',
    );
  });

  test('a post without its date, or a reason missing, still reads', () {
    expect(
      text(NotificationKind.postTakenDown, name: null, title: null),
      'Un de tes posts a été retiré après des signalements : '
      "non-respect des règles de l'app",
    );
  });

  test('a title missing is said so', () {
    expect(
      text(NotificationKind.eventChanged, title: null),
      contains('« sans titre »'),
    );
  });
}
