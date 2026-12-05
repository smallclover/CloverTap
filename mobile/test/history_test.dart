import 'package:agent_monitor/monitor.dart';
import 'package:flutter_test/flutter_test.dart';

Json turn(int order, String text) => {
  'id': 'turn-$order',
  'order': order,
  'status': 'lastRunning',
  'messages': [
    {'id': 'reply', 'role': 'assistant', 'phase': 'final', 'text': text},
  ],
};

Json page(
  String epoch,
  int rev,
  List<Json> turns, {
  bool reset = false,
  bool? hasEarlier,
}) => {
  'epoch': epoch,
  'revision': rev,
  'reset': reset,
  if (hasEarlier != null) 'hasEarlier': hasEarlier,
  'turns': turns,
};

void main() {
  test(
    'resume updates existing turns and keeps message IDs local to their turns',
    () {
      final history = History();
      history.apply(
        page('epoch', 1, [turn(2, 'first')], reset: true, hasEarlier: true),
        historyPage: false,
      );
      expect(history.cursor, 'epoch.1');
      history.apply(
        page('epoch', 4, [turn(2, 'updated'), turn(3, 'catch-up')]),
        historyPage: false,
      );
      history.apply(
        page('epoch', 4, [turn(2, 'updated'), turn(3, 'catch-up')]),
        historyPage: false,
      );
      history.apply(
        page('epoch', 1, [turn(1, 'earlier')], hasEarlier: false),
        historyPage: true,
      );
      expect(history.turns.map((item) => item.messages.single.text), [
        'earlier',
        'updated',
        'catch-up',
      ]);
      expect(history.cursor, 'epoch.4');
      expect(history.hasEarlier, false);

      history.apply(
        page('new-epoch', 1, [turn(1, 'replacement')], reset: true),
        historyPage: false,
      );
      history.apply(
        page('epoch', 4, [turn(3, 'old history')]),
        historyPage: true,
      );
      expect(history.turns.single.messages.single.text, 'replacement');
      expect(history.cursor, 'new-epoch.1');
    },
  );
}
