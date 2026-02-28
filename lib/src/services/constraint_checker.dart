import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import '../domain/models.dart';

class ConstraintSnapshot {
  const ConstraintSnapshot({
    required this.connectivityResults,
    required this.batteryState,
  });

  final List<ConnectivityResult> connectivityResults;
  final BatteryState batteryState;

  bool get onWifi {
    return connectivityResults.contains(ConnectivityResult.wifi) ||
        connectivityResults.contains(ConnectivityResult.ethernet);
  }

  bool get isCharging {
    return batteryState == BatteryState.charging ||
        batteryState == BatteryState.full;
  }
}

class DeviceConstraintChecker {
  DeviceConstraintChecker({Connectivity? connectivity, Battery? battery})
    : _connectivity = connectivity ?? Connectivity(),
      _battery = battery ?? Battery();

  final Connectivity _connectivity;
  final Battery _battery;

  Future<ConstraintSnapshot> snapshot() async {
    final List<ConnectivityResult> connectivityResults = await _connectivity
        .checkConnectivity();
    final BatteryState batteryState = await _battery.batteryState;

    return ConstraintSnapshot(
      connectivityResults: connectivityResults,
      batteryState: batteryState,
    );
  }

  Future<bool> passes(BackupSettings settings) async {
    final ConstraintSnapshot current = await snapshot();

    if (settings.wifiOnly && !current.onWifi) {
      return false;
    }

    if (settings.requireCharging && !current.isCharging) {
      return false;
    }

    return true;
  }
}
