import 'mobile_copy.dart';
import 'package:flutter/services.dart';

import 'monitor.dart';

class NoticeTarget {
  const NoticeTarget(
    this.device,
    this.tool,
    this.project,
    this.session,
    this.turn,
  );

  factory NoticeTarget.forSession(SessionAddress address, String? turn) =>
      NoticeTarget(
        address.host,
        address.tool,
        address.project,
        address.session,
        turn,
      );

  factory NoticeTarget.forTool(String device, String tool) =>
      NoticeTarget(device, tool, _toolOnly, _toolOnly, null);

  // Colons cannot occur in v2 project or session IDs.
  static const _toolOnly = ':tool';
  bool get isTool => project == _toolOnly && session == _toolOnly && turn == null;

  static NoticeTarget? from(Object? payload) {
    if (payload is! Map) return null;
    final device = payload['deviceId'];
    final tool = payload['toolId'];
    final project = payload['projectId'];
    final session = payload['sessionId'];
    final turn = payload['turnId'];
    if (device is! String ||
        tool is! String ||
        project is! String ||
        session is! String ||
        turn is! String ||
        turn.length > 512)
      return null;
    return NoticeTarget(
      device,
      tool,
      project,
      session,
      turn == _sessionOnly ? null : turn,
    );
  }

  static const _sessionOnly = 'clovertap-session';
  final String device, tool, project, session;
  final String? turn;

  SessionAddress get address => SessionAddress(device, tool, project, session);

  Json toJson() => {
    'deviceId': device,
    'toolId': tool,
    'projectId': project,
    'sessionId': session,
    'turnId': turn ?? _sessionOnly,
  };
}

class NoticeCapabilities {
  const NoticeCapabilities({
    this.enabled = false,
    this.runningEnabled = false,
    this.completedEnabled = false,
    this.promotedSupported = false,
    this.canPromote = false,
    this.promoted = false,
    this.watching = false,
    this.huaweiSettings = false,
    this.paused = false,
    this.reason,
  });

  factory NoticeCapabilities.from(Map<Object?, Object?>? data) =>
      NoticeCapabilities(
        enabled: data?['enabled'] == true,
        runningEnabled: data?['runningEnabled'] == true,
        completedEnabled: data?['completedEnabled'] == true,
        promotedSupported: data?['promotedSupported'] == true,
        canPromote: data?['canPromote'] == true,
        promoted: data?['promoted'] == true,
        watching: data?['watching'] == true,
        huaweiSettings: data?['huaweiSettings'] == true,
        paused: data?['paused'] == true,
        reason: data?['reason'] as String?,
      );

  final bool enabled,
      runningEnabled,
      completedEnabled,
      promotedSupported,
      canPromote,
      promoted,
      watching, huaweiSettings, paused;
  final String? reason;
}

abstract interface class FollowNotices {
  Future<NoticeCapabilities> capabilities();
  Future<NoticeCapabilities> requestPermission();
  Future<NoticeCapabilities> showRunning(
    NoticeTarget target, {
    required bool userInitiated,
    required bool confirmedRunning,
    int followedCount = 1,
    TaskStatus? status,
  });
  Future<NoticeCapabilities> showCompleted(NoticeTarget target);
  Future<void> clearRunning(NoticeTarget target);
  Future<void> openSettings({String? channel});
}

class AndroidFollowNotices implements FollowNotices {
  const AndroidFollowNotices();

  static const _channel = MethodChannel('clovertap/notifications');

  void listen({
    void Function()? onOpen,
    void Function(NoticeTarget, String?)? onStop,
  }) {
    _channel.setMethodCallHandler(
      onOpen == null && onStop == null
          ? null
          : (call) async {
              switch (call.method) {
                case 'openAvailable':
                  onOpen?.call();
                case 'watchStopped':
                  final target = NoticeTarget.from(call.arguments);
                  if (target != null) {
                    final reason = (call.arguments as Map)['reason'];
                    onStop?.call(target, reason is String ? reason : null);
                  }
              }
            },
    );
  }

  Future<NoticeTarget?> takeOpen() async {
    try {
      return NoticeTarget.from(
        await _channel.invokeMethod<Object?>('takeOpen'),
      );
    } on MissingPluginException {
      return null;
    }
  }

  Future<NoticeCapabilities> _capability(
    String method, [
    Json? arguments,
  ]) async {
    try {
      return NoticeCapabilities.from(
        await _channel.invokeMapMethod<Object?, Object?>(method, arguments),
      );
    } on MissingPluginException {
      return const NoticeCapabilities();
    }
  }

  @override
  Future<NoticeCapabilities> capabilities() => _capability('capabilities');

  @override
  Future<NoticeCapabilities> requestPermission() =>
      _capability('requestPermission');

  @override
  Future<NoticeCapabilities> showRunning(
    NoticeTarget target, {
    required bool userInitiated,
    required bool confirmedRunning,
    int followedCount = 1,
    TaskStatus? status,
  }) => _capability('showRunning', {
    ...target.toJson(),
    if (userInitiated) 'userInitiated': true,
    'confirmedRunning': confirmedRunning,
    'followedCount': followedCount,
    'toolWatch': target.isTool,
    'title': MobileCopy.clovertapLiveUpdates.current,
    'body': switch (status) {
      TaskStatus.running when confirmedRunning => MobileCopy.noticeTurnRunning.current,
      TaskStatus.completed => MobileCopy.noticeTurnCompleted.current,
      TaskStatus.failed => MobileCopy.noticeTurnFailed.current,
      TaskStatus.interrupted => MobileCopy.noticeTurnInterrupted.current,
      _ => MobileCopy.noticeTurnUnconfirmed.current,
    },
  });

  @override
  Future<NoticeCapabilities> showCompleted(NoticeTarget target) => _capability(
    'showCompleted',
    {...target.toJson(), 'title': MobileCopy.clovertapTurnCompleted.current, 'body': MobileCopy.openCompletedTurn.current},
  );

  @override
  Future<void> clearRunning(NoticeTarget target) =>
      _void('clearRunning', target.toJson());

  @override
  Future<void> openSettings({String? channel}) =>
      _void('openSettings', channel == null ? null : {'channel': channel});

  Future<void> _void(String method, [Json? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // The reader remains usable on platforms without Android notifications.
    }
  }
}
