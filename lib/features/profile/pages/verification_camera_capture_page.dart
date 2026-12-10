import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:veryfyd/core/config/runtime_flags.dart';
import 'package:veryfyd/features/profile/utils/face_alignment.dart';
import 'package:veryfyd/features/profile/utils/face_alignment_detector.dart';
import 'package:veryfyd/features/profile/utils/id_card_image_scanner.dart';

enum VerificationCaptureMode { idCard, videoSelfie }

/// Full-screen camera preview with framing guides for verification capture.
class VerificationCameraCapturePage extends StatefulWidget {
  const VerificationCameraCapturePage({super.key, required this.mode});

  final VerificationCaptureMode mode;

  static Future<XFile?> capture(
    BuildContext context, {
    required VerificationCaptureMode mode,
  }) => Navigator.of(context).push<XFile>(
    MaterialPageRoute<XFile>(
      builder: (_) => VerificationCameraCapturePage(mode: mode),
    ),
  );

  @override
  State<VerificationCameraCapturePage> createState() =>
      _VerificationCameraCapturePageState();
}

class _VerificationCameraCapturePageState
    extends State<VerificationCameraCapturePage>
    with WidgetsBindingObserver {
  static const _yellow = Color(0xFFFFC629);
  static const _minVideoDuration = Duration(seconds: 10);
  static const _maxVideoDuration = Duration(seconds: 30);
  static const _stopBeforeLimit = Duration(milliseconds: 300);

  CameraController? _controller;
  Timer? _recordingTimer;
  Stopwatch? _recordingClock;
  Duration _recordedDuration = Duration.zero;
  String? _cameraError;
  bool _initializing = true;
  bool _capturing = false;
  bool _recording = false;
  bool _startingRecording = false;
  bool _finishingRecording = false;
  bool _paused = false;
  bool _isClosing = false;
  int _cameraGeneration = 0;
  Future<void> _cameraLifecycleOperations = Future<void>.value();
  Future<void>? _recordingStartOperation;
  Completer<void>? _recordingFinishCompleted;
  bool _captureReturned = false;
  FaceAlignmentDetector? _faceDetector;
  FaceGuideState? _faceState;

  bool get _isVideo => widget.mode == VerificationCaptureMode.videoSelfie;

  String get _title => _isVideo ? 'Video Selfie' : 'Capture ID';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]),
    );
    _enqueueCameraLifecycleOperation(_initializeCamera);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _paused = true;
      _enqueueCameraLifecycleOperation(_suspendCamera);
    } else if (state == AppLifecycleState.resumed) {
      _paused = false;
      _enqueueCameraLifecycleOperation(() async {
        if (_controller == null) await _initializeCamera();
      });
    }
  }

  void _enqueueCameraLifecycleOperation(Future<void> Function() operation) {
    final next = _cameraLifecycleOperations.then((_) => operation());
    _cameraLifecycleOperations = next.catchError((Object _) {
      // The camera screen presents initialization errors and lets the user retry.
    });
  }

  Future<void> _initializeCamera() async {
    if (!mounted || _paused) return;
    final generation = ++_cameraGeneration;
    setState(() {
      _initializing = true;
      _cameraError = null;
    });

    CameraController? candidate;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('No camera is available.');
      final desiredDirection =
          _isVideo ? CameraLensDirection.front : CameraLensDirection.back;
      final camera = cameras.firstWhere(
        (item) => item.lensDirection == desiredDirection,
        orElse: () => cameras.first,
      );
      candidate = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: _isVideo,
        imageFormatGroup:
            _isVideo
                ? (Platform.isAndroid
                    ? ImageFormatGroup.yuv420
                    : ImageFormatGroup.bgra8888)
                : null,
      );
      await candidate.initialize();
      try {
        await candidate.lockCaptureOrientation(DeviceOrientation.portraitUp);
      } catch (_) {
        // The preview still works without the lock.
      }
      if (!mounted || _paused || generation != _cameraGeneration) {
        await candidate.dispose();
        return;
      }
      final controller = candidate;
      _controller = controller;
      candidate = null;
      setState(() => _initializing = false);
      if (_isVideo) await _startFaceGuide(controller);
    } catch (error) {
      try {
        await candidate?.dispose();
      } catch (_) {
        // Preserve the permission or camera initialization message.
      }
      if (!mounted || _paused || generation != _cameraGeneration) return;
      setState(() {
        _initializing = false;
        _cameraError = _cameraErrorMessage(error);
      });
    }
  }

  /// Starts the live face check. Best effort: any failure leaves the static
  /// guide, and recording never depends on it.
  Future<void> _startFaceGuide(CameraController controller) async {
    if (!RuntimeFlags.isEnabled(RuntimeFlags.faceGuide)) return;
    final detector =
        FaceAlignmentDetector(
            onState: (state) {
              if (mounted && _faceState != state) {
                setState(() => _faceState = state);
              }
            },
            onUnavailable: () {
              if (mounted) setState(() => _faceState = null);
            },
          )
          ..rotation =
              Platform.isIOS ? 0 : controller.description.sensorOrientation;
    _faceDetector = detector;
    try {
      await controller.startImageStream(detector.onFrame);
    } catch (_) {
      detector.stop();
      if (identical(_faceDetector, detector)) _faceDetector = null;
    }
  }

  void _stopFaceGuide() {
    _faceDetector?.stop();
    _faceDetector = null;
    _faceState = null;
  }

  /// Stops the face check, then records exactly as before. The check runs
  /// only before recording, so the recording never depends on it.
  Future<void> _startRecording(CameraController controller) async {
    _stopFaceGuide();
    if (controller.value.isStreamingImages) {
      try {
        await controller.stopImageStream();
      } catch (_) {
        // Recording still works with the stream running.
      }
    }
    await controller.startVideoRecording();
  }

  String _cameraErrorMessage(Object error) {
    if (error is CameraException &&
        (error.code.contains('Denied') || error.code.contains('Restricted'))) {
      return _isVideo
          ? 'Allow camera and microphone access to record your video selfie.'
          : 'Allow camera access to capture your ID.';
    }
    return 'The camera could not start. Check camera permissions and try again.';
  }

  Future<void> _suspendCamera() async {
    ++_cameraGeneration;
    _recordingTimer?.cancel();
    _recordingTimer = null;
    try {
      await _recordingStartOperation;
      await _recordingFinishCompleted?.future;
    } catch (_) {
      // Continue releasing the camera after an interrupted start.
    }
    final controller = _controller;
    _controller = null;
    _stopFaceGuide();
    if (controller != null) {
      try {
        if (controller.value.isStreamingImages) {
          await controller.stopImageStream();
        }
        if (controller.value.isRecordingVideo) {
          await controller.stopVideoRecording();
        }
      } catch (_) {
        // The interrupted recording is discarded when the app leaves camera.
      }
      try {
        await controller.dispose();
      } catch (_) {
        // Continue updating the screen state after a camera teardown error.
      }
    }
    if (!mounted) return;
    setState(() {
      _initializing = false;
      _recording = false;
      _finishingRecording = false;
      _recordedDuration = Duration.zero;
      _recordingClock = null;
    });
  }

  Future<void> _takePhoto() async {
    final controller = _controller;
    if (controller == null || _capturing) return;
    setState(() => _capturing = true);
    try {
      final photo = await controller.takePicture();
      if (!mounted) return;
      if (_isVideo) {
        Navigator.of(context).pop(photo);
        return;
      }

      final scannedPhoto = await IdCardImageScanner.scan(File(photo.path));
      if (!mounted) return;
      if (scannedPhoto != null) {
        Navigator.of(
          context,
        ).pop(XFile(scannedPhoto.path, mimeType: 'image/jpeg'));
        return;
      }

      setState(() => _capturing = false);
      final useOriginal = await showDialog<bool>(
        context: context,
        builder:
            (dialogContext) => AlertDialog(
              title: const Text('Could not crop the ID'),
              content: const Text(
                'Keep all four card edges visible and try again, or use the original photo with its background.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Retake'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  child: const Text('Use original'),
                ),
              ],
            ),
      );
      if (mounted && useOriginal == true) Navigator.of(context).pop(photo);
    } catch (_) {
      if (mounted) _showMessage('Unable to take the photo. Please try again.');
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _toggleRecording() async {
    if (_recording) {
      if (_recordedDuration >= _minVideoDuration) {
        await _finishRecording();
      }
      return;
    }

    final controller = _controller;
    if (controller == null || _capturing || _startingRecording || _isClosing) {
      return;
    }
    setState(() {
      _startingRecording = true;
      _capturing = true;
    });
    final startOperation = _startRecording(controller);
    _recordingStartOperation = startOperation;
    try {
      await startOperation;
      if (!mounted ||
          !identical(controller, _controller) ||
          _paused ||
          _isClosing) {
        if (controller.value.isRecordingVideo) {
          await controller.stopVideoRecording();
        }
        return;
      }
      _recordingClock = Stopwatch()..start();
      setState(() {
        _startingRecording = false;
        _capturing = false;
        _recording = true;
        _recordedDuration = Duration.zero;
      });
      _recordingTimer?.cancel();
      _recordingTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        final elapsed = _recordingClock?.elapsed ?? Duration.zero;
        if (!mounted) return;
        setState(() => _recordedDuration = elapsed);
        if (elapsed >= _maxVideoDuration - _stopBeforeLimit) {
          unawaited(_finishRecording());
        }
      });
    } catch (_) {
      if (mounted) _showMessage('Unable to start recording. Please try again.');
      if (mounted &&
          identical(controller, _controller) &&
          !_paused &&
          !_isClosing) {
        unawaited(_startFaceGuide(controller));
      }
    } finally {
      _recordingStartOperation = null;
      if (mounted && _startingRecording) {
        setState(() {
          _startingRecording = false;
          _capturing = false;
        });
      }
    }
  }

  Future<void> _finishRecording() async {
    final controller = _controller;
    if (!_recording || _finishingRecording || controller == null) return;
    final completed = Completer<void>();
    _recordingFinishCompleted = completed;
    _finishingRecording = true;
    _recordingTimer?.cancel();
    _recordingTimer = null;
    _recordingClock?.stop();
    final duration = _recordingClock?.elapsed ?? _recordedDuration;
    setState(() {
      _capturing = true;
      _recording = false;
    });
    try {
      final video = await controller.stopVideoRecording();
      if (!mounted) return;
      if (duration < _minVideoDuration) {
        _showMessage('Record at least 10 seconds for a clear video selfie.');
        setState(() {
          _capturing = false;
          _finishingRecording = false;
          _recordedDuration = Duration.zero;
          _recordingClock = null;
        });
        return;
      }
      _captureReturned = true;
      Navigator.of(context).pop(video);
    } catch (_) {
      if (mounted) _showMessage('Unable to save the video. Please try again.');
    } finally {
      if (mounted && _finishingRecording) {
        setState(() {
          _capturing = false;
          _finishingRecording = false;
        });
      }
      _recordingFinishCompleted = null;
      if (!completed.isCompleted) completed.complete();
    }
  }

  Future<void> _close() async {
    if (_isClosing) return;
    _isClosing = true;
    if (mounted) setState(() {});
    _recordingTimer?.cancel();
    _recordingTimer = null;
    _recordingClock?.stop();
    _recording = false;
    _finishingRecording = true;
    _faceDetector?.stop();
    try {
      await _recordingStartOperation;
    } catch (_) {
      // A failed start should not prevent closing the camera.
    }
    final recordingFinish = _recordingFinishCompleted;
    if (recordingFinish != null) await recordingFinish.future;
    if (!mounted || _captureReturned) return;
    final controller = _controller;
    if (controller != null && controller.value.isRecordingVideo) {
      try {
        await controller.stopVideoRecording();
      } catch (_) {
        // A canceled recording is discarded.
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _formattedDuration(Duration duration) {
    final seconds = duration.inSeconds;
    final tenths = (duration.inMilliseconds % 1000) ~/ 100;
    return '00:${seconds.toString().padLeft(2, '0')}.$tenths';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(SystemChrome.setPreferredOrientations(const []));
    _faceDetector?.stop();
    _recordingTimer?.cancel();
    final controller = _controller;
    _controller = null;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return PopScope<XFile>(
      canPop:
          (!_recording && !_startingRecording && !_finishingRecording) ||
          _isClosing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_isClosing) unawaited(_close());
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF090D0F),
        appBar: AppBar(
          backgroundColor: const Color(0xFF090D0F),
          foregroundColor: Colors.white,
          title: Text(_title),
          leading: IconButton(
            tooltip: 'Cancel',
            onPressed: _close,
            icon: const Icon(Icons.close),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(child: _buildCameraPreview(controller)),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                child: _buildCaptureControls(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCameraPreview(CameraController? controller) {
    if (_initializing) {
      return const Center(child: CircularProgressIndicator(color: _yellow));
    }
    if (_cameraError != null) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.no_photography_outlined,
              color: Colors.white70,
              size: 40,
            ),
            const SizedBox(height: 14),
            Text(
              _cameraError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 18),
            OutlinedButton(
              onPressed:
                  () => _enqueueCameraLifecycleOperation(_initializeCamera),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final area = constraints.biggest;
        _faceDetector
          ?..area = area
          ..oval = faceOvalRect(area);
        // The plugin's aspect ratio is landscape; the preview is portrait.
        final previewWidth = area.width;
        final previewHeight = previewWidth * controller.value.aspectRatio;
        return Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: previewWidth,
                  height: previewHeight,
                  child: CameraPreview(controller),
                ),
              ),
            ),
            IgnorePointer(
              child: VerificationCaptureGuide(
                mode: widget.mode,
                faceState: _faceState,
                recordingProgress:
                    _recording
                        ? (_recordedDuration.inMilliseconds /
                                _minVideoDuration.inMilliseconds)
                            .clamp(0.0, 1.0)
                        : null,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCaptureControls() {
    if (_isVideo && _recording) {
      final canStop = _recordedDuration >= _minVideoDuration;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${_formattedDuration(_recordedDuration)}  ·  ${canStop ? 'Ready to finish' : 'Record at least 10 seconds'}',
            style: const TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: canStop && !_capturing ? _toggleRecording : null,
              icon: const Icon(Icons.stop_circle_outlined),
              label: Text(canStop ? 'Stop and Use Video' : 'Recording…'),
              style: FilledButton.styleFrom(
                backgroundColor: _yellow,
                foregroundColor: Colors.black,
                disabledBackgroundColor: Colors.white24,
                disabledForegroundColor: Colors.white70,
                padding: const EdgeInsets.symmetric(vertical: 15),
              ),
            ),
          ),
        ],
      );
    }

    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed:
            _controller == null || _capturing
                ? null
                : _isVideo
                ? _toggleRecording
                : _takePhoto,
        icon: Icon(
          _capturing
              ? Icons.hourglass_top
              : _isVideo
              ? Icons.fiber_manual_record
              : Icons.camera_alt_outlined,
        ),
        label: Text(
          _capturing
              ? 'Saving…'
              : _isVideo
              ? 'Start Video Selfie'
              : 'Take Photo',
        ),
        style: FilledButton.styleFrom(
          backgroundColor: _yellow,
          foregroundColor: Colors.black,
          padding: const EdgeInsets.symmetric(vertical: 15),
        ),
      ),
    );
  }
}

/// The guide is drawn over the live camera image without cropping the capture.
class VerificationCaptureGuide extends StatelessWidget {
  const VerificationCaptureGuide({
    super.key,
    required this.mode,
    this.faceState,
    this.recordingProgress,
  });

  final VerificationCaptureMode mode;

  /// The live face check result; null when it is off or unavailable.
  final FaceGuideState? faceState;

  /// Share of the minimum recording done, 0 to 1; null when not recording.
  final double? recordingProgress;

  bool get _isVideo => mode == VerificationCaptureMode.videoSelfie;

  @override
  Widget build(BuildContext context) {
    final message =
        _isVideo
            ? faceGuideMessage(faceState)
            : 'Fit the full ID inside the frame. Keep all details visible.';
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(
          painter: _VerificationGuidePainter(
            mode,
            faceState: faceState,
            recordingProgress: recordingProgress,
          ),
        ),
        Positioned(
          top: 16,
          left: 14,
          right: 14,
          child: Center(
            child: Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.68),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    message,
                    key: ValueKey(message),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _VerificationGuidePainter extends CustomPainter {
  const _VerificationGuidePainter(
    this.mode, {
    this.faceState,
    this.recordingProgress,
  });

  static const _yellow = Color(0xFFFFC629);
  final VerificationCaptureMode mode;
  final FaceGuideState? faceState;
  final double? recordingProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final maskPath =
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size);
    if (mode == VerificationCaptureMode.idCard) {
      final guideRect = _guideRect(size);
      maskPath.addRRect(
        RRect.fromRectAndRadius(guideRect, const Radius.circular(14)),
      );
      canvas.drawPath(
        maskPath,
        Paint()..color = Colors.black.withValues(alpha: 0.36),
      );
      final borderPaint =
          Paint()
            ..color = _yellow
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round;
      canvas.drawRRect(
        RRect.fromRectAndRadius(guideRect, const Radius.circular(14)),
        borderPaint,
      );
      _drawCornerGuides(canvas, guideRect, borderPaint);
      return;
    }

    final oval = faceOvalRect(size);
    maskPath.addOval(oval);
    canvas.drawPath(
      maskPath,
      Paint()..color = Colors.black.withValues(alpha: 0.36),
    );
    canvas.drawOval(
      oval,
      Paint()
        ..color =
            recordingProgress == null
                ? faceGuideColor(faceState)
                : const Color(0xB3FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    final progress = recordingProgress;
    if (progress != null && progress > 0) {
      canvas.drawArc(
        oval,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..color = _yellow
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  Rect _guideRect(Size size) {
    final width = size.width * 0.94;
    final height = width / 1.586;
    final boundedHeight =
        height > size.height * 0.9 ? size.height * 0.9 : height;
    final boundedWidth =
        boundedHeight == height ? width : boundedHeight * 1.586;
    return Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.56),
      width: boundedWidth,
      height: boundedHeight,
    );
  }

  void _drawCornerGuides(Canvas canvas, Rect rect, Paint paint) {
    const length = 24.0;
    final path =
        Path()
          ..moveTo(rect.left, rect.top + length)
          ..lineTo(rect.left, rect.top)
          ..lineTo(rect.left + length, rect.top)
          ..moveTo(rect.right - length, rect.top)
          ..lineTo(rect.right, rect.top)
          ..lineTo(rect.right, rect.top + length)
          ..moveTo(rect.right, rect.bottom - length)
          ..lineTo(rect.right, rect.bottom)
          ..lineTo(rect.right - length, rect.bottom)
          ..moveTo(rect.left + length, rect.bottom)
          ..lineTo(rect.left, rect.bottom)
          ..lineTo(rect.left, rect.bottom - length);
    canvas.drawPath(path, paint..strokeWidth = 4);
  }

  @override
  bool shouldRepaint(_VerificationGuidePainter oldDelegate) =>
      oldDelegate.mode != mode ||
      oldDelegate.faceState != faceState ||
      oldDelegate.recordingProgress != recordingProgress;
}
