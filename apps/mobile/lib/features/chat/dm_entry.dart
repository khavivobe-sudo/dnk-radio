import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_exception.dart';
import '../../core/app_services.dart';
import '../../core/state/auth_state.dart';
import '../../core/widgets/common.dart';
import 'conversations_page.dart';
import 'dm_api.dart';
import 'dm_chat_page.dart';
import 'dm_models.dart';

/// Opens (or creates) the 1:1 conversation with [userId] and pushes the chat.
///
/// Privacy failures (`MESSAGE_BLOCKED`, `BLOCKED`) are surfaced as friendly
/// Vietnamese copy from the DM contract.
Future<void> openDmWithUser(
  BuildContext context, {
  required String userId,
  String? displayName,
}) async {
  Haptics.tap();
  final api = context.api;
  final myId = context.read<AuthState>().user?.id;
  try {
    final result = await DmApi(api).getOrCreate(userId);
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            DmChatPage(conversation: result.conversation, myId: myId),
      ),
    );
  } on ApiException catch (error) {
    if (!context.mounted) return;
    showSnack(context, dmErrorText(error.code, error.friendly), isError: true);
  }
}

/// Opens the chat from a notification payload (`data.conversationId`).
Future<void> openDmWithConversationId(
  BuildContext context,
  String conversationId,
) async {
  Haptics.tap();
  final api = context.api;
  final myId = context.read<AuthState>().user?.id;
  try {
    final conversation = await DmApi(api).conversation(conversationId);
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DmChatPage(conversation: conversation, myId: myId),
      ),
    );
  } on ApiException catch (error) {
    if (!context.mounted) return;
    showSnack(context, dmErrorText(error.code, error.friendly), isError: true);
  }
}

/// Opens the inbox.
Future<void> openDmInbox(BuildContext context) {
  Haptics.tap();
  return Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const ConversationsPage()));
}
