import '../../monitor.dart';

typedef DeviceGroups = ({
  List<Monitor> available,
  List<Monitor> offline,
  int onlineCount,
  int offlineCount,
  int checkingCount,
});

bool retainsOnlinePosition(Monitor device) =>
    device.confirming && device.lastConfirmedConnection == Connection.online;

DeviceGroups groupDevices(Iterable<Monitor> devices) {
  final available = <Monitor>[];
  final offline = <Monitor>[];
  var onlineCount = 0;
  var offlineCount = 0;
  var checkingCount = 0;

  for (final device in devices) {
    if (device.online) {
      onlineCount++;
      available.add(device);
    } else if (retainsOnlinePosition(device)) {
      available.add(device);
      checkingCount++;
    } else if (device.connection == Connection.offline) {
      offline.add(device);
      offlineCount++;
    } else if (device.confirming) {
      checkingCount++;
    }
  }

  return (
    available: available,
    offline: offline,
    onlineCount: onlineCount,
    offlineCount: offlineCount,
    checkingCount: checkingCount,
  );
}
