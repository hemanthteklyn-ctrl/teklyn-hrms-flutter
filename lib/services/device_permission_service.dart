import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart' show Geolocator;
import 'package:permission_handler/permission_handler.dart';

enum SetupPermission {
  location,
  preciseLocation,
  camera,
  notifications,
  battery,
}

enum SetupPermissionStatus {
  allowed,
  request,
  settings,
  restricted,
  unavailable,
}

class DevicePermissionService {
  const DevicePermissionService();

  static const _platform = MethodChannel('teklyn_hr/device_setup');

  bool get supportsSetup =>
      !kIsWeb && (isAndroid || defaultTargetPlatform == TargetPlatform.iOS);
  bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<Map<SetupPermission, SetupPermissionStatus>> readStatuses() async {
    if (!supportsSetup) {
      return {
        for (final permission in SetupPermission.values)
          permission: SetupPermissionStatus.unavailable,
      };
    }
    final results = await Future.wait([
      isAndroid
          ? _platform.invokeMapMethod<String, bool>('status')
          : Future<Map<String, bool>?>.value(const {}),
      Permission.locationWhenInUse.status,
      Permission.locationAlways.status,
      Permission.camera.status,
      Permission.notification.status,
      isAndroid ? Geolocator.isLocationServiceEnabled() : Future.value(true),
    ]);
    final device = results[0] as Map<String, bool>? ?? const {};
    final foreground = results[1] as PermissionStatus;
    final background = results[2] as PermissionStatus;
    final camera = results[3] as PermissionStatus;
    final notifications = results[4] as PermissionStatus;
    final foregroundStatus = _translate(foreground);
    return {
      SetupPermission.location: !foreground.isGranted
          ? foregroundStatus
          : results[5] == false
          ? SetupPermissionStatus.settings
          : _translate(
              background,
              settingsOnly: device['backgroundInSettings'] == true,
            ),
      SetupPermission.preciseLocation: !foreground.isGranted
          ? foregroundStatus
          : !isAndroid || device['preciseLocation'] == true
          ? SetupPermissionStatus.allowed
          : SetupPermissionStatus.settings,
      SetupPermission.camera: _translate(camera),
      SetupPermission.notifications: _translate(
        notifications,
        settingsOnly: device['notificationsInSettings'] == true,
      ),
      SetupPermission.battery: device['batteryReady'] == true
          ? SetupPermissionStatus.allowed
          : SetupPermissionStatus.settings,
    };
  }

  Future<SetupPermissionStatus> cameraAccess({required bool prompt}) async {
    final status = await Permission.camera.status;
    if (prompt && status.isDenied) {
      return _translate(await Permission.camera.request());
    }
    return _translate(status);
  }

  Future<void> request(SetupPermission permission) async {
    if (!supportsSetup) return;
    final statuses = await readStatuses();
    switch (statuses[permission]) {
      case SetupPermissionStatus.request:
        final foreground = await Permission.locationWhenInUse.isGranted;
        final nativePermission = switch (permission) {
          SetupPermission.location =>
            foreground
                ? Permission.locationAlways
                : Permission.locationWhenInUse,
          SetupPermission.preciseLocation => Permission.locationWhenInUse,
          SetupPermission.camera => Permission.camera,
          SetupPermission.notifications => Permission.notification,
          SetupPermission.battery => null,
        };
        await nativePermission?.request();
      case SetupPermissionStatus.settings:
        if (permission == SetupPermission.location && isAndroid) {
          if (!await Geolocator.isLocationServiceEnabled()) {
            await Geolocator.openLocationSettings();
          } else if (await Permission.locationWhenInUse.isGranted &&
              !await Permission.locationAlways.isGranted) {
            final result = await Permission.locationAlways.request();
            if (!result.isGranted) {
              await openSettings();
            }
          } else {
            await openSettings();
          }
        } else if (permission == SetupPermission.battery) {
          await openBatterySettings();
        } else {
          await openSettings();
        }
      default:
        break;
    }
  }

  Future<bool> openSettings() =>
      supportsSetup ? openAppSettings() : Future.value(false);

  Future<bool> openBatterySettings() async {
    if (isAndroid &&
        await _platform.invokeMethod<bool>('openBatterySettings') == true) {
      return true;
    }
    return openSettings();
  }

  Future<bool> openEmailApp() async =>
      isAndroid && await _platform.invokeMethod<bool>('openEmailApp') == true;

  SetupPermissionStatus _translate(
    PermissionStatus status, {
    bool settingsOnly = false,
  }) {
    if (status.isGranted || status.isProvisional) {
      return SetupPermissionStatus.allowed;
    }
    if (status.isRestricted) return SetupPermissionStatus.restricted;
    if (status.isPermanentlyDenied || settingsOnly) {
      return SetupPermissionStatus.settings;
    }
    return SetupPermissionStatus.request;
  }
}
