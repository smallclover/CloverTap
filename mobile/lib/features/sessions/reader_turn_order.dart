import '../../monitor.dart';

typedef ReaderTurn = ({String id, int order, DateTime? time});

String followupTurnId(String id) => 'followup/$id';

List<ReaderTurn> readerTurnOrder(
  List<ReaderTurn> turns,
  Iterable<FollowupTimelineMessage> outgoing,
) {
  final idToIndex = {
    for (final (index, turn) in turns.indexed) turn.id: index,
  };
  final localAfter = <int, List<FollowupTimelineMessage>>{};
  for (final message in outgoing) {
    final sentAt = message.createdAt;
    final anchor = idToIndex[message.previousTurnId] ??
        (sentAt == null
            ? turns.length - 1
            : turns
                .lastIndexWhere((turn) => turn.time?.isAfter(sentAt) != true));
    (localAfter[anchor] ??= []).add(message);
  }
  final ordered = <ReaderTurn>[];
  var offset = 0;
  void appendLocal(int index, int order) {
    for (final message
        in localAfter[index] ?? const <FollowupTimelineMessage>[]) {
      ordered.add((
        id: followupTurnId(message.id),
        order: order + offset++,
        time: message.createdAt,
      ));
    }
  }

  appendLocal(-1, turns.firstOrNull?.order ?? 0);
  for (final (index, turn) in turns.indexed) {
    ordered.add((id: turn.id, order: turn.order + offset, time: turn.time));
    appendLocal(index, turn.order + 1);
  }
  return ordered;
}
