import 'package:ds_protocol/ds_protocol.dart';

/// 需要弹窗询问用户的入站外设会话筛选（纯函数，便于单测）。
///
/// 挑出「对端发起、本机尚未决策」会话里**第一条还没问过**的会话。已经问过
/// （无论用户同意还是拒绝）的会话 ID 记在 [asked] 里，不重复骚扰用户；
/// 没有待决策会话时返回 null。
PeripheralStreamSession? firstPendingInboundSession(
  List<PeripheralStreamSession> sessions,
  Set<String> asked,
) {
  for (final session in sessions) {
    if (session.consent != PeripheralConsent.pending) continue;
    if (session.peerId == null) continue;
    if (asked.contains(session.sessionId)) continue;
    return session;
  }
  return null;
}
