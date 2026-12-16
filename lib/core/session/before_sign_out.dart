import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'before_sign_out.g.dart';

/// Work done just before signing out, while the user still is. It must not
/// throw.
typedef BeforeSignOut = Future<void> Function();

/// Nothing by default. The app plugs in what features unknown to `auth` need,
/// such as forgetting this device for push notifications.
@Riverpod(keepAlive: true)
BeforeSignOut beforeSignOut(Ref ref) => () async {};
