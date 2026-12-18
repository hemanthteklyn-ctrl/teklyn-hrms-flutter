import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/device_permission_service.dart';
import '../../widgets/first_run_components.dart';

class SelfieCameraPage extends StatefulWidget {
  const SelfieCameraPage({super.key});

  @override
  State<SelfieCameraPage> createState() => _SelfieCameraPageState();
}

class _SelfieCameraPageState extends State<SelfieCameraPage>
    with WidgetsBindingObserver {
  static const _faceDetector = MethodChannel('teklyn_hr/attendance_camera');
  CameraController? _camera;
  Uint8List? _photo;
  bool _busy = false;
  bool _closing = false;
  bool _askingPermission = false;
  static const _limit = Duration(seconds: 12);

  DevicePermissionService get _permissions =>
      context.read<DevicePermissionService?>() ??
      const DevicePermissionService();
  bool _foreground = true;
  bool _needsSettings = false;
  bool _faceError = false;
  String? _message;
  Future<void> _cameraWork = Future.value();
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleCamera(prompt: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (_foreground == active) return;
    _foreground = active;
    if (_photo != null || _closing || _askingPermission) return;
    if (!active || !_busy) _scheduleCamera();
  }

  Future<void> _release(CameraController? controller) async {
    if (controller == null) return;
    controller.removeListener(_cameraChanged);
    try {
      await controller.dispose().timeout(_limit);
    } catch (_) {
      debugPrint('Camera release failed.');
    }
  }

  void _cameraChanged() {
    if (_camera?.value.hasError != true || !mounted) return;
    final camera = _camera;
    setState(() {
      _camera = null;
      _message = 'Camera interrupted. Try again.';
    });
    _cameraWork = _cameraWork.then((_) => _release(camera));
  }

  void _scheduleCamera({bool prompt = false}) {
    final generation = ++_generation;
    final old = _camera;
    _camera = null;
    if (mounted) {
      setState(() {
        _message = null;
        _needsSettings = false;
        _faceError = false;
      });
    }
    _cameraWork = _cameraWork
        .then((_) async {
          await _release(old);
          if (!mounted ||
              generation != _generation ||
              !_foreground ||
              _photo != null) {
            return;
          }
          CameraController? next;
          try {
            _askingPermission = true;
            late final SetupPermissionStatus access;
            try {
              access = await _permissions
                  .cameraAccess(prompt: prompt)
                  .timeout(const Duration(seconds: 45));
            } finally {
              _askingPermission = false;
            }
            if (!mounted || generation != _generation || !_foreground) return;
            if (access != SetupPermissionStatus.allowed) {
              setState(() {
                _needsSettings = access != SetupPermissionStatus.request;
                _message = 'Allow camera access to take your check-in selfie.';
              });
              return;
            }
            final cameras = await availableCameras().timeout(_limit);
            if (!mounted || generation != _generation || !_foreground) return;
            final front = cameras
                .where(
                  (camera) => camera.lensDirection == CameraLensDirection.front,
                )
                .firstOrNull;
            if (front == null) {
              throw CameraException(
                'no_front_camera',
                'A front-facing camera is required.',
              );
            }
            next = CameraController(
              front,
              ResolutionPreset.medium,
              enableAudio: false,
            );
            await next.initialize().timeout(_limit);
            if (!mounted || generation != _generation) {
              await _release(next);
              return;
            }
            setState(() {
              _camera = next;
              next!.addListener(_cameraChanged);
              _needsSettings = false;
              if (!_faceError) _message = null;
            });
          } on CameraException catch (error) {
            await _release(next);
            if (!mounted || generation != _generation) return;
            setState(() {
              _needsSettings = error.code.startsWith('CameraAccess');
              _message = _needsSettings
                  ? 'Camera access is needed for your check-in photo.'
                  : error.code == 'no_front_camera'
                  ? 'Front camera unavailable. Check-in requires a front camera.'
                  : 'Camera unavailable. Close other camera apps and try again.';
            });
          } catch (_) {
            await _release(next);
            if (mounted && generation == _generation) {
              setState(() => _message = 'Couldn’t open the camera.');
            }
          }
        })
        .catchError((Object _) {
          if (mounted && generation == _generation) {
            setState(() => _message = 'Couldn’t open the camera.');
          }
        });
  }

  Future<void> _takePhoto() async {
    final camera = _camera;
    if (_busy || !_foreground || camera == null || _closing) return;
    final generation = _generation;
    setState(() {
      _busy = true;
      _message = null;
      _faceError = false;
    });
    XFile? photo;
    try {
      photo = await camera.takePicture().timeout(_limit);
      if (!mounted || generation != _generation || camera != _camera) return;
      final count = await _faceDetector
          .invokeMethod<int>('faceCount', photo.path)
          .timeout(_limit);
      if (!mounted || generation != _generation || camera != _camera) return;
      if (count == 1) {
        final bytes = await photo.readAsBytes().timeout(_limit);
        if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
          throw const FormatException('Capture is empty or too large.');
        }
        if (!mounted || generation != _generation || camera != _camera) return;
        setState(() => _photo = bytes);
        _scheduleCamera();
      } else {
        setState(() {
          _faceError = true;
          _message = count == 0
              ? 'No face detected. Move into better light and retake.'
              : count == null
              ? 'Couldn’t check the photo. Retake to try again.'
              : 'More than one face detected. Retake with just you in the frame.';
        });
      }
    } on TimeoutException {
      if (mounted && generation == _generation) {
        _scheduleCamera();
        _message = 'Capture timed out. Please try again.';
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(
          () => _message = 'Couldn’t check the photo. Retake to try again.',
        );
      }
    } finally {
      if (photo != null && photo.path.isNotEmpty) {
        try {
          await File(photo.path).delete();
        } on FileSystemException {
          // The platform may already have cleaned up the capture.
        }
      }
      if (mounted) {
        setState(() => _busy = false);
        if (_foreground && _photo == null && _camera == null) _scheduleCamera();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    final camera = _camera;
    unawaited(_release(camera));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final camera = _camera;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: CloseButton(onPressed: () => Navigator.of(context).pop()),
        title: Text(photo == null ? 'Selfie check-in' : 'Confirm selfie'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xFF202B3A)),
                  if (photo != null)
                    Image.memory(
                      photo,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    )
                  else if (camera != null)
                    Center(child: CameraPreview(camera))
                  else if (_message == null)
                    const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
                  if (photo == null && camera != null)
                    IgnorePointer(
                      child: Center(
                        child: FractionallySizedBox(
                          widthFactor: .63,
                          heightFactor: .58,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _faceError
                                    ? Colors.redAccent
                                    : Colors.greenAccent,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Container(
                      margin: const EdgeInsets.all(18),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xDF111827),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        photo != null
                            ? 'Face detected'
                            : _message ?? 'Center your face in the frame',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: photo != null
                  ? Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {
                              setState(() => _photo = null);
                              _scheduleCamera();
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                            ),
                            child: const Text('Retake'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FirstRunButton(
                            label: 'Use Photo',
                            showArrow: false,
                            onPressed: _busy
                                ? null
                                : () {
                                    if (_closing) return;
                                    _closing = true;
                                    Navigator.of(context).pop(photo);
                                  },
                          ),
                        ),
                      ],
                    )
                  : camera != null
                  ? Center(
                      child: IconButton.filled(
                        tooltip: 'Take selfie',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                        ),
                        icon: _busy
                            ? const SizedBox.square(
                                dimension: 28,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                ),
                              )
                            : const Icon(Icons.camera_alt_outlined, size: 31),
                        onPressed: _busy ? null : _takePhoto,
                      ),
                    )
                  : _message != null
                  ? TextButton(
                      onPressed: _needsSettings
                          ? () async {
                              final opened = await _permissions.openSettings();
                              if (mounted && !opened) {
                                setState(
                                  () => _message = 'Open device Settings to enable camera access.',
                                );
                              }
                            }
                          : () => _scheduleCamera(prompt: true),
                      child: Text(
                        _needsSettings ? 'Open Settings' : 'Try again',
                      ),
                    )
                  : const SizedBox(height: 45),
            ),
          ],
        ),
      ),
    );
  }
}
