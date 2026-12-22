import 'package:evasion/app/router/app_routes.dart';
import 'package:evasion/features/chat/presentation/conversations_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

/// Opens the chat [conversationId] of a group just created or joined, once
/// the conversations know it; the messages when it is not known. Joins the
/// groups and the chat, which do not know each other.
Future<void> openGroupChat(
  BuildContext context,
  Ref ref,
  String userId,
  String? conversationId,
) async {
  final conversations = conversationsControllerProvider(userId);
  if (ref.exists(conversations)) {
    await ref.read(conversations.notifier).refresh();
  }
  if (!context.mounted) return;
  context.go(
    conversationId == null
        ? AppRoutes.messages
        : AppRoutes.conversation(conversationId),
  );
}

/// Loads the conversations again, once a group changed: its name, or the
/// user left it.
Future<void> refreshChats(Ref ref, String userId) async {
  final conversations = conversationsControllerProvider(userId);
  if (ref.exists(conversations)) {
    await ref.read(conversations.notifier).refresh();
  }
}
