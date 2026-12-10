import '../../monitor.dart';

typedef DeviceGroups = ({
  List<Monitor> available,
  List<Monitor> confirming,
  List<Monitor> offline,
  List<Monitor> needsPairing,
  List<Monitor> needsPermission,
  int onlineCount,
  int offlineCount,
});

bool retainsOnlinePosition(Monitor device) =>
    device.confirming && device.lastConfirmedConnection == Connection.online;

DeviceGroups groupDevices(Iterable<Monitor> devices) {
  final available = <Monitor>[];
  final confirming = <Monitor>[];
  final offline = <Monitor>[];
  final needsPairing = <Monitor>[];
  final needsPermission = <Monitor>[];
  var onlineCount = 0;
  var offlineCount = 0;

  for (final device in devices) {
    if (device.online) {
      onlineCount++;
      available.add(device);
    } else if (retainsOnlinePosition(device)) {
      available.add(device);
    } else if (device.confirming &&
        device.lastConfirmedConnection == Connection.offline) {
      offline.add(device);
    } else if (device.confirming) {
      confirming.add(device);
    } else if (device.invalid) {
      needsPairing.add(device);
    } else if (device.accessRevoked) {
      needsPermission.add(device);
    } else if (device.connection == Connection.offline) {
      offlineCount++;
      offline.add(device);
    }
  }

  return (
    available: available,
    confirming: confirming,
    offline: offline,
    needsPairing: needsPairing,
    needsPermission: needsPermission,
    onlineCount: onlineCount,
    offlineCount: offlineCount,
  );
}
