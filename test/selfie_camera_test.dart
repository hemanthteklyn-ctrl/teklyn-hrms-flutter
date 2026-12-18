import 'dart:async';
import 'dart:convert';

import 'package:attendence_poc/screens/attendance/selfie_camera_page.dart';
import 'package:attendence_poc/services/device_permission_service.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Access extends DevicePermissionService {
  _Access(this.status);
  SetupPermissionStatus status;
  bool opened = false;

  @override
  Future<SetupPermissionStatus> cameraAccess({required bool prompt}) async =>
      status;
  @override
  Future<bool> openSettings() async => opened = true;
}

class _Camera extends CameraPlatform {
  int captures = 0;
  int released = 0;
  final errors = StreamController<CameraErrorEvent>.broadcast();
  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 90,
    ),
  ];
  @override
  Future<int> createCameraWithSettings(
    CameraDescription description,
    MediaSettings settings,
  ) async => 1;
  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}
  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        const CameraInitializedEvent(
          1,
          640,
          480,
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      );
  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) => errors.stream;
  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream.empty();
  @override
  Widget buildPreview(int cameraId) => const Text('Front preview');
  @override
  Future<void> dispose(int cameraId) async {
    released++;
  }

  @override
  Future<XFile> takePicture(int cameraId) async {
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    return XFile.fromData(Uint8List.fromList([...pixel, ++captures]));
  }
}

void main() {
  testWidgets(
    'camera denial blocks capture and permanent denial offers settings',
    (tester) async {
      final access = _Access(SetupPermissionStatus.request);
      await tester.pumpWidget(
        Provider<DevicePermissionService>.value(
          value: access,
          child: const MaterialApp(home: SelfieCameraPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Take selfie'), findsNothing);
      access.status = SetupPermissionStatus.settings;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Settings'));
      expect(access.opened, isTrue);
      expect(find.text('Use Photo'), findsNothing);
    },
  );

  testWidgets(
    'retake releases the first preview and returns only the second photo',
    (tester) async {
      final original = CameraPlatform.instance;
      final camera = _Camera();
      CameraPlatform.instance = camera;
      addTearDown(() => CameraPlatform.instance = original);
      const channel = MethodChannel('teklyn_hr/attendance_camera');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => 1,
      );
      Uint8List? result;
      await tester.pumpWidget(
        Provider<DevicePermissionService>.value(
          value: _Access(SetupPermissionStatus.allowed),
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<Uint8List>(
                    MaterialPageRoute(builder: (_) => const SelfieCameraPage()),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      for (var i = 1; i <= 2; i++) {
        expect(find.text('Front preview'), findsOneWidget);
        await tester.tap(find.byTooltip('Take selfie'));
        await tester.pumpAndSettle();
        expect(camera.released, i);
        expect(result, isNull);
        await tester.tap(find.text(i == 1 ? 'Retake' : 'Use Photo'));
        await tester.pumpAndSettle();
      }
      expect(result?.last, 2);
    },
  );
}
