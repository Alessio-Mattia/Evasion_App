abstract final class AppRoutes {
  static const String map = '/map';
  static const String crossings = '/crossings';
  static const String userIdParameter = 'userId';
  static const String crossingParameter = 'crossing';

  /// The profile of [userId], opened from their crossing [crossingId], which
  /// it recalls.
  static String crossingProfile(String userId, String crossingId) => Uri(
    path: '$crossings/profile/$userId',
    queryParameters: {crossingParameter: crossingId},
  ).toString();
  static const String messages = '/messages';
  static const String tabParameter = 'tab';

  /// The private tab of the messages, where the invitations to groups are.
  static const String groupInvitations = '$messages?$tabParameter=private';
  static const String conversationIdParameter = 'conversationId';

  /// The conversation [conversationId], in the messages tab.
  static String conversation(String conversationId) =>
      '$messages/conversation/$conversationId';

  /// The user's friends, to write to one.
  static const String friends = '$messages/friends';

  /// The profile of [userId], opened from the list of friends.
  static String friendProfile(String userId) => '$friends/profile/$userId';

  /// The user's matches, and the likes they gave.
  static const String likes = '$messages/likes';

  /// The profile of [userId], opened from the likes and matches.
  static String likeProfile(String userId) => '$likes/profile/$userId';

  /// The profile of [userId], opened from their conversation.
  static String conversationProfile(String conversationId, String userId) =>
      '${conversation(conversationId)}/profile/$userId';

  static const String groupIdParameter = 'groupId';

  /// The page of the private group [groupId], opened from its chat.
  static String groupPage(String conversationId, String groupId) =>
      '${conversation(conversationId)}/group/$groupId';

  /// Choosing friends to invite to the group [groupId], given the ids of
  /// its members as `extra`. Pops the ids of those chosen.
  static String groupInvite(String conversationId, String groupId) =>
      '${groupPage(conversationId, groupId)}/invite';

  /// The profile of [userId], a member of the group [groupId].
  static String groupMemberProfile(
    String conversationId,
    String groupId,
    String userId,
  ) => '${groupPage(conversationId, groupId)}/profile/$userId';

  /// Connecting with someone met in person by QR code, over the tabs.
  static const String connect = '/connect';

  /// The profile of [userId], just connected with, in the messages tab: the
  /// connect screen is left behind.
  static String newFriendProfile(String userId) => '$messages/friend/$userId';

  /// Whether [path] is a page the user only passes through, such as the
  /// profile of a new friend: once the user leaves its tab, the tab opens
  /// on its root again instead of on that page.
  static bool isPassingPage(String path) =>
      path.startsWith('$messages/friend/');

  /// The user's notifications, over the tabs.
  static const String notifications = '/notifications';

  /// Creating a post, over the tabs. Pops `true` once published.
  static const String newPost = '/new-post';

  /// Picking the place of a new post on the map, given the place chosen
  /// before as `extra`. Pops the place chosen.
  static const String choosePlace = '/new-post/place';

  /// Choosing the friends who can see a new post, given those chosen
  /// before as `extra`. Pops the ids of those chosen.
  static const String chooseAudience = '/new-post/audience';

  /// Creating a private group, over the tabs.
  static const String newGroup = '/new-group';

  /// Choosing the friends invited to a new group, given those chosen before
  /// as `extra`. Pops the ids of those chosen.
  static const String newGroupFriends = '/new-group/friends';
  static const String profile = '/profile';
  static const String settings = '/profile/settings';
  static const String deleteAccount = '/profile/settings/delete-account';

  /// The people the user blocked, to unblock them.
  static const String blockedPeople = '/profile/settings/blocked';
  static const String editProfile = '/profile/edit';
  static const String pageTypeParameter = 'type';

  /// Screen creating a page of the template [type] (`PageType.code`).
  static String newProfilePage(String type) => '$profile/pages/new/$type';

  static const String pageIdParameter = 'pageId';

  /// Screen editing the profile page [pageId].
  static String editProfilePage(String pageId) => '$profile/pages/$pageId';

  static const String startup = '/startup';
  static const String onboarding = '/onboarding';

  static const String signIn = '/sign-in';
  static const String signInCode = '/sign-in/code';
  static const String emailParameter = 'email';

  /// Code screen for [email], passed in the address so that it survives a
  /// rebuild of the route.
  static String signInCodeFor(String email) => Uri(
    path: signInCode,
    queryParameters: {emailParameter: email},
  ).toString();
}
