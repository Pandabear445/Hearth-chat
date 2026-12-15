// M6's seam for calls (M4 spec §9): the conversation header's call button and a voice channel row's join control.
// M4 returns null for both, so voice channels show disabled and the header has no call button.
import 'package:flutter/widgets.dart';

import '../../app/contracts/nav.dart';

abstract class CallHook {
  Widget? headerButton(ConversationRef c);

  /// [channel]: the voice channel's id and name (LISTS draws the row and asks for the trailing control).
  Widget? voiceChannelRow(({String serverId, String channelId, String name}) channel);
}

class NoCalls implements CallHook {
  const NoCalls();
  @override
  Widget? headerButton(ConversationRef c) => null;
  @override
  Widget? voiceChannelRow(({String serverId, String channelId, String name}) channel) => null;
}
