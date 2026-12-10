import 'monitor.dart';

class FollowEntry {
  const FollowEntry(
    this.address, {
    bool live = false,
    bool completion = false,
    this.toolLive = false,
    this.toolCompletion = false,
    this.seen,
    this.baselineOrder = -1,
    this.baselineOpen = const {},
    this.pending = const {},
    this.pendingActivity = const {},
  })  : sessionLive = live,
        sessionCompletion = completion;

  factory FollowEntry.from(Json json) => FollowEntry(
        SessionAddress.from(json['address'] as Json),
        live: json['live'] == true,
        completion: json['completion'] == true,
        toolLive: json['toolLive'] == true,
        toolCompletion: json['toolCompletion'] == true,
        seen: (json['seen'] as List?)?.whereType<String>().toSet(),
        baselineOrder: json['baselineOrder'] as int? ?? -1,
        baselineOpen:
            (json['baselineOpen'] as List?)?.whereType<String>().toSet() ?? {},
        pending: (json['pending'] as List?)?.whereType<String>().toSet() ?? {},
        pendingActivity: {
          for (final data
              in (json['pendingActivity'] as List? ?? []).whereType<Json>())
            data['id'] as String: TurnActivity.from(data),
        },
      );

  final SessionAddress address;
  final bool sessionLive, sessionCompletion, toolLive, toolCompletion;
  bool get live => sessionLive || toolLive;
  bool get completion => sessionCompletion || toolCompletion;
  // Null means completion notifications are still waiting for their first baseline.
  final Set<String>? seen;
  final int baselineOrder;
  final Set<String> baselineOpen;
  final Set<String> pending;
  final Map<String, TurnActivity> pendingActivity;

  bool get enabled => live || completion;

  FollowEntry settings(
      {bool? live,
      bool? completion,
      bool? fromToolLive,
      bool? fromToolCompletion}) {
    final inherited = fromToolCompletion ?? toolCompletion;
    final manual = completion ?? sessionCompletion;
    final completed = manual || inherited;
    return FollowEntry(
      address,
      live: live ?? sessionLive,
      completion: manual,
      toolLive: fromToolLive ?? toolLive,
      toolCompletion: inherited,
      seen: completed ? seen : null,
      baselineOrder: completed ? baselineOrder : -1,
      baselineOpen: completed ? baselineOpen : const {},
      pending: completed ? pending : const {},
      pendingActivity: completed ? pendingActivity : const {},
    );
  }

  FollowEntry observe(List<TurnActivity> turns, {DateTime? since}) {
    if (!completion) return this;
    final completed = turns.where(
      (turn) => turn.status == TaskStatus.completed,
    );
    final baseline = seen;
    if (baseline == null) {
      final first = {
        if (since != null)
          for (final turn in completed)
            if (turn.updatedAt?.isAfter(since) == true) turn.id: turn,
      };
      return FollowEntry(
        address,
        live: sessionLive,
        completion: sessionCompletion,
        toolLive: toolLive,
        toolCompletion: toolCompletion,
        seen: completed.map((turn) => turn.id).toSet(),
        pending: first.keys.toSet(),
        pendingActivity: first,
        baselineOrder: turns.fold(
          -1,
          (last, turn) => turn.order > last ? turn.order : last,
        ),
        baselineOpen: turns
            .where((turn) => turn.status != TaskStatus.completed)
            .map((turn) => turn.id)
            .toSet(),
      );
    }
    final newTurns = completed
        .where(
          (turn) =>
              !baseline.contains(turn.id) &&
              (turn.order > baselineOrder || baselineOpen.contains(turn.id)),
        )
        .toList();
    if (newTurns.isEmpty) return this;
    return FollowEntry(
      address,
      live: sessionLive,
      completion: sessionCompletion,
      toolLive: toolLive,
      toolCompletion: toolCompletion,
      seen: {...baseline, ...newTurns.map((turn) => turn.id)},
      baselineOrder: baselineOrder,
      baselineOpen: {...baselineOpen}
        ..removeAll(newTurns.map((turn) => turn.id)),
      pending: {...pending, ...newTurns.map((turn) => turn.id)},
      pendingActivity: {
        ...pendingActivity,
        for (final turn in newTurns) turn.id: turn,
      },
    );
  }

  FollowEntry acknowledge(Set<String> ids) => FollowEntry(
        address,
        live: sessionLive,
        completion: sessionCompletion,
        toolLive: toolLive,
        toolCompletion: toolCompletion,
        seen: seen,
        baselineOrder: baselineOrder,
        baselineOpen: baselineOpen,
        pending: {...pending}..removeAll(ids),
        pendingActivity: {...pendingActivity}
          ..removeWhere((id, _) => ids.contains(id)),
      );

  Json toJson() => {
        'address': address.toJson(),
        'live': sessionLive,
        'completion': sessionCompletion,
        if (toolLive) 'toolLive': true,
        if (toolCompletion) 'toolCompletion': true,
        if (seen != null) 'seen': seen!.toList(),
        if (seen != null) 'baselineOrder': baselineOrder,
        if (baselineOpen.isNotEmpty) 'baselineOpen': baselineOpen.toList(),
        if (pending.isNotEmpty) 'pending': pending.toList(),
        if (pendingActivity.isNotEmpty)
          'pendingActivity':
              pendingActivity.values.map((turn) => turn.toJson()).toList(),
      };
}
