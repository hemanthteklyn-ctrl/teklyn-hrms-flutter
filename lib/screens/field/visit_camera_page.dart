import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../models/attendance.dart';
import '../../models/field_work.dart';
import '../../services/attendance_device.dart';
import '../../widgets/first_run_components.dart';

class VisitCameraPage extends StatefulWidget {
  const VisitCameraPage({
    super.key,
    required this.device,
    required this.number,
  });
  final AttendanceDevice device;
  final int number;

  @override
  State<VisitCameraPage> createState() => _VisitCameraPageState();
}

class _VisitCameraPageState extends State<VisitCameraPage>
    with WidgetsBindingObserver {
  final _caption = TextEditingController();
  CameraController? _camera;
  Uint8List? _bytes;
  DateTime? _capturedAt;
  AttendanceFix? _fix;
  LocationProblem? _locationProblem;
  String? _error;
  bool _busy = true;
  bool _cameraPermission = false;
  bool _foreground = true;
  Future<void> _cameraWork = Future.value();
  int _cameraGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _caption.dispose();
    _releaseCamera();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _foreground = false;
      _releaseCamera();
    } else if (state == AppLifecycleState.resumed) {
      _foreground = true;
      if (_bytes == null && _camera == null) unawaited(_open());
    }
  }

  void _releaseCamera() {
    _cameraGeneration++;
    final camera = _camera;
    _camera = null;
    _cameraWork = _cameraWork
        .then((_) async {
          await camera?.dispose();
        })
        .catchError((Object _) {});
  }

  Future<void> _open() {
    _releaseCamera();
    final generation = _cameraGeneration;
    return _cameraWork = _cameraWork.then((_) async {
      if (!mounted ||
          !_foreground ||
          generation != _cameraGeneration ||
          _bytes != null) {
        return;
      }
      await _initializeCamera(generation);
    });
  }

  Future<void> _initializeCamera(int generation) async {
    setState(() {
      _busy = true;
      _error = null;
      _cameraPermission = false;
    });
    CameraController? controller;
    try {
      if (kIsWeb ||
          (defaultTargetPlatform != TargetPlatform.android &&
              defaultTargetPlatform != TargetPlatform.iOS)) {
        throw UnsupportedError(
          'Use the Android or iOS app to capture visit photos.',
        );
      }
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw UnsupportedError('No camera is available on this device.');
      }
      final camera =
          cameras
              .where((item) => item.lensDirection == CameraLensDirection.back)
              .firstOrNull ??
          cameras.first;
      controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted || generation != _cameraGeneration) {
        await controller.dispose();
        return;
      }
      setState(() => _camera = controller);
    } on CameraException catch (error) {
      await controller?.dispose();
      if (mounted && generation == _cameraGeneration) {
        setState(() {
          _cameraPermission = error.code.startsWith('CameraAccess');
          _error = _cameraPermission
              ? 'Allow camera access to take a visit photo.'
              : 'Couldn’t start the camera.';
        });
      }
    } catch (error) {
      await controller?.dispose();
      if (mounted && generation == _cameraGeneration) {
        setState(
          () => _error = error is UnsupportedError
              ? error.message
              : 'Couldn’t start the camera.',
        );
      }
    } finally {
      if (mounted && generation == _cameraGeneration) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _capture() async {
    final camera = _camera;
    if (_busy || camera == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _locationProblem = null;
    });
    try {
      final image = await camera.takePicture();
      final at = DateTime.now();
      final bytes = await image.readAsBytes();
      if (bytes.length < 3 ||
          bytes.length > 5 * 1024 * 1024 ||
          bytes[0] != 0xff ||
          bytes[1] != 0xd8) {
        throw const FormatException(
          'The camera needs to produce a JPEG of up to 5 MB.',
        );
      }
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _capturedAt = at;
        _fix = null;
      });
      _releaseCamera();
      await _locate();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is FormatException
              ? error.message
              : 'Couldn’t capture the photo. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _locate() async {
    final captured = _capturedAt;
    if (captured == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _locationProblem = null;
    });
    try {
      final fix = await widget.device.locate(requestPermission: true);
      if (!mounted) return;
      if (!fix.accuracy.isFinite ||
          fix.accuracy < 0 ||
          fix.accuracy > 200 ||
          fix.capturedAt.difference(captured).inSeconds.abs() > 60) {
        setState(
          () => _error =
              'An accurate location is needed at capture. Retake the photo.',
        );
      } else {
        setState(() => _fix = fix);
      }
    } on LocationProblem catch (problem) {
      if (mounted) {
        setState(() {
          _locationProblem = problem;
          _error = 'Location access is needed to geotag this photo.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Couldn’t get your location. Try again or retake the photo.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _retake() {
    setState(() {
      _bytes = null;
      _capturedAt = null;
      _fix = null;
      _error = null;
      _locationProblem = null;
      _caption.clear();
    });
    if (_camera == null) unawaited(_open());
  }

  void _accept() {
    final bytes = _bytes;
    final fix = _fix;
    final captured = _capturedAt;
    if (bytes == null || fix == null || captured == null) return;
    Navigator.pop(
      context,
      CapturedVisitPhoto(
        id: const Uuid().v4(),
        bytes: bytes,
        capturedAt: captured,
        fix: fix,
        caption: _caption.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final bytes = _bytes;
    final fix = _fix;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        centerTitle: true,
        title: Text(
          bytes == null
              ? 'Visit photo · ${widget.number}/10'
              : 'Photo ${widget.number} of 10',
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (bytes != null)
                    Image.memory(bytes, fit: BoxFit.contain)
                  else if (camera != null && camera.value.isInitialized)
                    Center(child: CameraPreview(camera))
                  else if (_busy)
                    const Center(child: CircularProgressIndicator()),
                  if (fix != null)
                    PositionedDirectional(
                      start: 14,
                      bottom: 14,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: FirstRunColors.successSurface,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Text(
                            'Geo-tagged · ${DateFormat.Hm().format(_capturedAt!)} · ±${fix.accuracy.round()} m',
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_error case final message?)
              Padding(
                padding: const EdgeInsets.all(9),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            if (_cameraPermission)
              TextButton(
                onPressed: () => widget.device.openLocationSettings(
                  LocationProblem.settings,
                ),
                child: const Text('Open app settings'),
              ),
            if (_locationProblem case final problem?)
              TextButton(
                onPressed: () => widget.device.openLocationSettings(problem),
                child: const Text('Open location settings'),
              ),
            if (bytes == null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: camera == null
                    ? TextButton(
                        onPressed: _busy ? null : _open,
                        child: const Text('Retry camera'),
                      )
                    : IconButton(
                        tooltip: 'Take photo',
                        onPressed: _busy ? null : _capture,
                        icon: const Icon(
                          Icons.radio_button_checked,
                          size: 62,
                          color: Colors.white,
                        ),
                      ),
              )
            else
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    if (fix == null)
                      TextButton(
                        onPressed: _busy ? null : _locate,
                        child: const Text('Retry location'),
                      ),
                    TextField(
                      controller: _caption,
                      maxLength: 200,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        hintText: 'Add a caption (optional)',
                        hintStyle: TextStyle(color: Colors.white60),
                        counterStyle: TextStyle(color: Colors.white60),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _busy ? null : _retake,
                            child: const Text('Retake'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FirstRunButton(
                            label: 'Use photo',
                            onPressed: fix == null || _busy ? null : _accept,
                            showArrow: false,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
