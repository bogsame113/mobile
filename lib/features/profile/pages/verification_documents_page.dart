import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:veryfyd/features/auth/bloc/auth_bloc.dart';
import 'package:veryfyd/features/auth/bloc/auth_state.dart';
import 'package:veryfyd/features/profile/pages/verification_camera_capture_page.dart';
import 'package:veryfyd/features/profile/repositories/verification_repository.dart';
import 'package:veryfyd/features/profile/utils/manual_verification_video.dart';

typedef VideoDurationReader = Future<Duration> Function(File file);

class VerificationDocumentsPage extends StatefulWidget {
  const VerificationDocumentsPage({
    super.key,
    this.repository,
    this.imagePicker,
    this.videoDurationReader,
    this.initialDocumentType,
  });

  final VerificationRepository? repository;
  final ImagePicker? imagePicker;
  final VideoDurationReader? videoDurationReader;
  final String? initialDocumentType;

  @override
  State<VerificationDocumentsPage> createState() =>
      _VerificationDocumentsPageState();
}

class _VerificationDocumentsPageState extends State<VerificationDocumentsPage> {
  static const _background = Color(0xFF090D0F);
  static const _panel = Color(0xFF151A1D);
  static const _panelBorder = Color(0xFF2A3236);
  static const _yellow = Color(0xFFFFC629);

  late final VerificationRepository _repository =
      widget.repository ?? VerificationRepository();
  late final ImagePicker _picker = widget.imagePicker ?? ImagePicker();
  final List<TextEditingController> _cardDetails = [
    TextEditingController(),
    TextEditingController(),
  ];
  final TextEditingController _passportDetail = TextEditingController();
  final List<_BusinessAttachmentDraft> _businessDocuments = [
    _BusinessAttachmentDraft(),
  ];
  List<VerificationAttachment> _savedBusinessDocuments = const [];

  final List<VerificationDocument?> _cards = [null, null];
  final List<Map<String, File>> _cardPhotoFiles = [{}, {}];
  final Map<String, String> _cardUploadErrors = {};
  final Map<String, double> _cardUploadProgress = {};
  VerificationRecord? _record;
  GovernmentIdType? _firstCardType;
  GovernmentIdType? _secondCardType;
  VerificationDocument? _passport;
  File? _passportPhotoFile;
  String _videoFileId = '';
  String _manualVideoStatus = 'NOT_YET_STARTED';
  int _targetLevel = 2;
  int _step = -1;
  bool _returnToDocuments = false;
  bool _loading = true;
  bool _recordLoaded = false;
  bool _busy = false;
  bool _attested = false;
  String? _error;
  String? _uploadError;
  String? _uploadingDocument;

  @override
  void initState() {
    super.initState();
    if (widget.initialDocumentType != null) _step = -2;
    _loadRecord();
  }

  @override
  void dispose() {
    for (final controller in _cardDetails) {
      controller.dispose();
    }
    _passportDetail.dispose();
    for (final draft in _businessDocuments) {
      draft.dispose();
    }
    super.dispose();
  }

  Future<void> _loadRecord() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final record = await _repository.getMyDocuments();
      if (!mounted) return;
      setState(() {
        _record = record;
        _recordLoaded = true;
        for (final card in record.cards) {
          if (card.slot >= 1 && card.slot <= 2) {
            _cards[card.slot - 1] = card;
            _cardDetails[card.slot - 1].text = card.attachmentDetail;
            if (card.slot == 1) {
              _firstCardType = card.idType;
            }
            if (card.slot == 2) {
              _secondCardType = card.idType;
            }
          }
        }
        _passport = record.passport.isUploaded ? record.passport : null;
        _passportDetail.text = record.passport.attachmentDetail;
        _videoFileId = record.manualVideoFileId;
        _manualVideoStatus = record.manualVideoStatus;
        _savedBusinessDocuments = record.attachments;
        _setBusinessDraftsForLevel(_targetLevel);
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = _loadErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _loadErrorMessage(Object error) {
    if (error is DioException) {
      final statusCode = error.response?.statusCode;
      final correlationId =
          error.response?.headers.value('x-correlation-id') ??
          error.response?.headers.value('x-request-id');
      final reference =
          correlationId == null || correlationId.isEmpty
              ? ''
              : ' Reference: $correlationId.';

      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return 'Loading your verification documents timed out. Please retry.$reference';
      }
      if (statusCode != null) {
        return 'Unable to load your verification documents (HTTP $statusCode). Please retry.$reference';
      }
    }
    return 'Unable to load verification details. Please retry.';
  }

  void _setBusinessDraftsForLevel(int level) {
    for (final draft in _businessDocuments) {
      draft.dispose();
    }
    _businessDocuments.clear();
    final saved =
        _savedBusinessDocuments
            .where((attachment) => attachment.targetLevel == level)
            .toList()
          ..sort((a, b) => a.position.compareTo(b.position));
    if (saved.isEmpty) {
      _businessDocuments.add(_BusinessAttachmentDraft());
      return;
    }
    for (final attachment in saved) {
      _businessDocuments.add(
        _BusinessAttachmentDraft()
          ..attachment = attachment
          ..documentType = attachment.documentType
          ..detail.text = attachment.attachmentDetail,
      );
    }
  }

  Future<ImageSource?> _chooseImageSource() =>
      showModalBottomSheet<ImageSource>(
        context: context,
        backgroundColor: _panel,
        builder:
            (context) => SafeArea(
              child: Wrap(
                children: [
                  ListTile(
                    leading: const Icon(
                      Icons.camera_alt_outlined,
                      color: Colors.white,
                    ),
                    title: const Text(
                      'Take a Photo',
                      style: TextStyle(color: Colors.white),
                    ),
                    onTap: () => Navigator.pop(context, ImageSource.camera),
                  ),
                  ListTile(
                    leading: const Icon(
                      Icons.photo_library_outlined,
                      color: Colors.white,
                    ),
                    title: const Text(
                      'Choose from Gallery',
                      style: TextStyle(color: Colors.white),
                    ),
                    onTap: () => Navigator.pop(context, ImageSource.gallery),
                  ),
                ],
              ),
            ),
      );

  Future<XFile?> _pickIdCardPhoto() async {
    final source = await _chooseImageSource();
    if (!mounted || source == null) return null;
    if (source == ImageSource.camera) {
      return VerificationCameraCapturePage.capture(
        context,
        mode: VerificationCaptureMode.idCard,
      );
    }
    return _picker.pickImage(source: ImageSource.gallery, imageQuality: 90);
  }

  Future<void> _uploadCard(int slot, String side) async {
    if (_busy) return;
    final type = slot == 1 ? _firstCardType : _secondCardType;
    final detail = _cardDetails[slot - 1].text.trim();
    if (type == null || detail.isEmpty) {
      _message('Select an ID type and enter its number first.');
      return;
    }
    final image = await _pickIdCardPhoto();
    if (!mounted || image == null) return;
    final uploadKey = '$slot:$side';
    final imageFile = File(image.path);
    setState(() {
      _busy = true;
      _uploadingDocument = uploadKey;
      _cardUploadErrors.remove(uploadKey);
      _cardUploadProgress[uploadKey] = 0;
    });
    try {
      final uploaded = await _repository.uploadGovernmentIdCard(
        slot: slot,
        side: side,
        idType: type,
        attachmentDetail: detail,
        file: File(image.path),
        onSendProgress: (sent, total) {
          if (mounted && total > 0) {
            setState(() => _cardUploadProgress[uploadKey] = sent / total);
          }
        },
      );
      if (!mounted) return;
      setState(() {
        final merged = uploaded.mergeImagesFrom(_cards[slot - 1]);
        _cards[slot - 1] = merged;
        _cardPhotoFiles[slot - 1][side] = imageFile;
        _mergeUploadedDocument(merged);
      });
      _message(
        _returnToDocuments
            ? 'ID $side saved. Complete both sides, then tap Save and Return.'
            : 'ID $side saved.',
      );
    } catch (error) {
      if (_isBaseSlotConflict(error)) {
        final message = _uploadErrorMessage(error, 'ID $side');
        if (mounted) setState(() => _cardUploadErrors[uploadKey] = message);
        _message(message);
        // Refresh persisted sides without overwriting either card's draft details.
        try {
          final record = await _repository.getMyDocuments();
          if (!mounted) return;
          setState(() {
            _record = record;
            for (final card in record.cards) {
              if (card.slot >= 1 && card.slot <= 2) {
                _cards[card.slot - 1] = card;
                _cardPhotoFiles[card.slot - 1].clear();
              }
            }
          });
        } catch (_) {
          // The upload error remains visible and saved local state stays intact.
        }
      } else {
        final message = _uploadErrorMessage(error, 'ID $side');
        if (mounted) setState(() => _cardUploadErrors[uploadKey] = message);
        _message(message);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _uploadingDocument = null;
          _cardUploadProgress.remove(uploadKey);
        });
      }
    }
  }

  Future<void> _uploadPassport() async {
    final detail = _passportDetail.text.trim();
    if (detail.isEmpty) {
      _message('Enter your passport number first.');
      return;
    }
    final source = await _chooseImageSource();
    if (source == null) return;
    final image = await _picker.pickImage(source: source, imageQuality: 90);
    if (image == null) return;
    final imageFile = File(image.path);
    setState(() {
      _busy = true;
      _uploadingDocument = 'Passport photo';
      _uploadError = null;
      _passportPhotoFile = imageFile;
    });
    try {
      final uploaded = await _repository.uploadPassportCard(
        attachmentDetail: detail,
        file: File(image.path),
      );
      if (mounted) {
        setState(() {
          _passport = uploaded;
          _mergeUploadedDocument(uploaded);
        });
        _message(
          _returnToDocuments
              ? 'Passport saved. Tap Save and Return to finish.'
              : 'Passport saved.',
        );
      }
    } catch (error) {
      if (_isBaseSlotConflict(error)) {
        _message('This document was already saved.');
        await _completeDirectBaseUpload(refreshEvenWhenStayingInWizard: true);
      } else {
        final message = _uploadErrorMessage(error, 'Passport');
        if (mounted) setState(() => _uploadError = message);
        _message(message);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _uploadingDocument = null;
        });
      }
    }
  }

  void _mergeUploadedDocument(VerificationDocument document) {
    final record = _record;
    if (record == null) return;
    final documents = [
      ...record.documents.where(
        (item) =>
            item.documentType != document.documentType ||
            item.slot != document.slot,
      ),
      document,
    ];
    _record = VerificationRecord(
      documents: documents,
      attachments: record.attachments,
      manualVideoFileId: record.manualVideoFileId,
      manualVideoStatus: record.manualVideoStatus,
      targetLevel: record.targetLevel,
      submissions: record.submissions,
    );
  }

  String _uploadErrorMessage(Object error, String documentName) {
    if (error is DioException) {
      final statusCode = error.response?.statusCode;
      final body = error.response?.data;
      final detail =
          body is Map
              ? (body['detail'] ?? body['message'] ?? body['error'])?.toString()
              : null;
      if (statusCode != null) {
        final reason =
            detail?.trim().isNotEmpty == true ? ': ${detail!.trim()}' : '';
        return '$documentName upload failed (HTTP $statusCode)$reason';
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return '$documentName upload timed out. Check your connection and retry.';
      }
    }
    if (error is FormatException) return error.message;
    return '$documentName upload failed. Check your connection and retry.';
  }

  Future<void> _uploadBusinessDocument(int index) async {
    final draft = _businessDocuments[index];
    final type = draft.documentType;
    final detail = draft.detail.text.trim();
    final targetLevel = _targetLevel;
    final position = index + 1;
    if (type == null || detail.isEmpty) {
      _message('Select a document type and enter its attachment detail.');
      return;
    }
    final source = await _chooseImageSource();
    if (source == null) return;
    final image = await _picker.pickImage(source: source, imageQuality: 90);
    if (image == null) return;
    setState(() => _busy = true);
    try {
      final uploaded = await _repository.uploadBusinessDocument(
        targetLevel: targetLevel,
        position: position,
        documentType: type,
        attachmentDetail: detail,
        file: File(image.path),
      );
      if (mounted) {
        setState(() {
          draft.attachment = uploaded;
          _savedBusinessDocuments = [
            ..._savedBusinessDocuments.where(
              (item) =>
                  item.targetLevel != targetLevel || item.position != position,
            ),
            uploaded,
          ];
        });
      }
    } catch (_) {
      _message('Document upload failed. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Duration> _readVideoDuration(File file) async {
    if (widget.videoDurationReader != null) {
      return widget.videoDurationReader!(file);
    }
    final controller = VideoPlayerController.file(file);
    try {
      await controller.initialize();
      return controller.value.duration;
    } finally {
      await controller.dispose();
    }
  }

  Future<void> _recordVideo() async {
    final picked = await VerificationCameraCapturePage.capture(
      context,
      mode: VerificationCaptureMode.videoSelfie,
    );
    if (picked == null) return;
    final file = File(picked.path);
    late final Duration duration;
    try {
      duration = await _readVideoDuration(file);
    } catch (_) {
      _message('Unable to check that video. Please record it again.');
      return;
    }
    if (!isManualVerificationVideoDurationAllowed(duration)) {
      _message('Video must be between 10 and 30 seconds. Record it again.');
      return;
    }
    setState(() => _busy = true);
    try {
      final video = await _repository.uploadManualVideo(file);
      if (!mounted) return;
      setState(() {
        _videoFileId = video.fileId;
        _manualVideoStatus = video.status;
      });
      await _completeDirectBaseUpload();
    } catch (error) {
      if (_isBaseSlotConflict(error)) {
        _message('This document was already saved.');
        await _completeDirectBaseUpload(refreshEvenWhenStayingInWizard: true);
      } else {
        _message('Video upload failed. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _isBaseSlotConflict(Object error) =>
      error is DioException && error.response?.statusCode == 409;

  Future<void> _completeDirectBaseUpload({
    bool refreshEvenWhenStayingInWizard = false,
  }) async {
    if (!mounted) return;
    if (_returnToDocuments) {
      setState(() {
        _returnToDocuments = false;
        _step = -2;
      });
    } else if (!refreshEvenWhenStayingInWizard) {
      return;
    }
    await _loadRecord();
  }

  Future<void> _submit() async {
    if (!_attested || !_allRequiredDocumentsPresent || _busy) return;
    setState(() {
      _busy = true;
      _step = 9;
    });
    try {
      await _repository.submitVerificationLevel(_targetLevel, confirmed: true);
      await _loadRecord();
      if (mounted) setState(() => _step = 10);
    } catch (error) {
      if (error is DioException && error.response?.statusCode == 409) {
        if (mounted) {
          setState(() {
            _returnToDocuments = false;
            _step = -2;
          });
        }
        await _loadRecord();
        _message(verificationSubmitErrorMessage(error));
      } else {
        if (mounted) setState(() => _step = 8);
        _message(verificationSubmitErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _next() {
    if (_returnToDocuments && const {2, 4, 5, 6, 7}.contains(_step)) {
      setState(() {
        _returnToDocuments = false;
        _step = -2;
        _uploadError = null;
      });
      return;
    }
    if (_step == 1 && _firstCardType != null) {
      setState(() => _step = 2);
    } else if (_step == 2 && _cardReady(0)) {
      setState(() => _step = 3);
    } else if (_step == 3 &&
        _secondCardType != null &&
        _secondCardType != _firstCardType) {
      setState(() => _step = 4);
    } else if (_step == 4 && _cardReady(1)) {
      setState(() => _step = 5);
    } else if (_step == 5 && _videoFileId.isNotEmpty) {
      setState(() => _step = _targetLevel >= 3 ? 6 : 8);
    } else if (_step == 6 && (_passport?.isUploaded ?? false)) {
      setState(() => _step = _targetLevel >= 4 ? 7 : 8);
    } else if (_step == 7 && _hasRequiredBusinessDocuments) {
      setState(() => _step = 8);
    }
  }

  bool get _hasRequiredBusinessDocuments =>
      _businessDocuments.isNotEmpty &&
      _businessDocuments.length <= 5 &&
      _businessDocuments.every(
        (draft) =>
            draft.attachment?.fileId.isNotEmpty == true &&
            draft.documentType != null &&
            draft.detail.text.trim().isNotEmpty,
      );

  bool get _allRequiredDocumentsPresent =>
      _cards.length == 2 &&
      _cardReady(0) && _cardReady(1) &&
      _firstCardType != null &&
      _secondCardType != null &&
      _firstCardType != _secondCardType &&
      _cardDetails.every((detail) => detail.text.trim().isNotEmpty) &&
      _videoFileId.isNotEmpty &&
      (_targetLevel < 3 ||
          ((_passport?.isUploaded ?? false) &&
              _passportDetail.text.trim().isNotEmpty)) &&
      (_targetLevel < 4 || _hasRequiredBusinessDocuments);

  int _currentUserLevel(BuildContext context) {
    try {
      final state = BlocProvider.of<AuthBloc>(context, listen: false).state;
      if (state is AuthAuthenticatedState) {
        return state.userLevel.clamp(0, 5).toInt();
      }
    } on ProviderNotFoundException {
      // Keep the screen usable in isolated routes and widget previews.
    }
    return 1;
  }

  int _nextLevelFor(BuildContext context) =>
      _currentUserLevel(context) < 2 ? 2 : _currentUserLevel(context) + 1;

  bool _hasPendingApplication(BuildContext context) {
    final submission = _record?.submissions[_nextLevelFor(context)];
    return submission?.status.toUpperCase() == 'PENDING';
  }

  void _startApplication(BuildContext context) {
    final targetLevel = _nextLevelFor(context);
    setState(() {
      _targetLevel = targetLevel;
      _setBusinessDraftsForLevel(targetLevel);
      _attested = false;
      _returnToDocuments = false;
      _step = 1;
    });
  }

  void _openMissingRequirement(BuildContext context, int step) {
    _openRequirementStep(step, _nextLevelFor(context));
  }

  void _openRequirementStep(int step, int targetLevel) {
    setState(() {
      _targetLevel = targetLevel;
      _setBusinessDraftsForLevel(targetLevel);
      _attested = false;
      _returnToDocuments = true;
      _step = step;
    });
  }

  void _back() {
    if (_returnToDocuments) {
      setState(() {
        _returnToDocuments = false;
        _step = -2;
      });
      return;
    }
    if (_step == -2 || _step == 1) {
      setState(() => _step = -1);
      return;
    }
    if (_step <= 0) return;
    if (_step == 8) {
      setState(
        () => _step = _targetLevel >= 4 ? 7 : (_targetLevel >= 3 ? 6 : 5),
      );
    } else if (_step == 7) {
      setState(() => _step = 6);
    } else if (_step == 6) {
      setState(() => _step = 5);
    } else {
      setState(() => _step -= 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _background,
        foregroundColor: Colors.white,
        title: Text(
          _step == 10
              ? 'Verification Under Review'
              : _step == -2
              ? 'My Documents'
              : 'Verification Center',
        ),
        leading:
            _step == -1 || _step == 9 || _step == 10
                ? null
                : IconButton(
                  onPressed: _back,
                  icon: const Icon(Icons.arrow_back),
                ),
      ),
      body:
          _step == -1
              ? _verificationDashboard(context)
              : _step == -2
              ? _myDocuments(context)
              : _step == 9
              ? _submittingView()
              : _step == 10
              ? _underReviewView()
              : _flowView(),
    );
  }

  Widget _flowView() {
    final content = switch (_step) {
      1 => _cardTypePicker(1),
      2 => _cardUpload(1),
      3 => _cardTypePicker(2),
      4 => _cardUpload(2),
      5 => _videoStep(),
      6 => _passportStep(),
      7 => _businessDocumentsStep(),
      _ => _reviewStep(),
    };
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [content],
          ),
        ),
        if (_step >= 1 && _step <= 4)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              child: _primaryButton(
                _returnToDocuments && _step != 1 && _step != 3
                    ? 'Save and Return'
                    : 'Next',
                _canContinue && !_busy ? _next : null,
              ),
            ),
          ),
      ],
    );
  }

  bool get _canContinue => switch (_step) {
    1 => _firstCardType != null,
    2 => _cardReady(0),
    3 => _secondCardType != null && _secondCardType != _firstCardType,
    4 => _cardReady(1),
    5 => _videoFileId.isNotEmpty,
    6 => _passport?.isUploaded == true,
    7 => _hasRequiredBusinessDocuments,
    _ => false,
  };

  Widget _verificationDashboard(BuildContext context) {
    final level = _currentUserLevel(context);
    final verified = level >= 2;
    final features = const [
      'Create and view posts',
      'Comment and react',
      'Connect with users',
      'Join communities',
      'Use messaging (standard)',
    ];
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: verified ? const Color(0xFF0D2019) : _panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: verified ? const Color(0xFF1D573A) : _panelBorder,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    verified ? Icons.verified_rounded : Icons.shield_outlined,
                    color: verified ? const Color(0xFF4CD779) : _yellow,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      verified
                          ? (level == 2
                              ? 'Verified (Basic Access)'
                              : 'Verified · Level $level')
                          : 'Level $level · Standard Access',
                      style: TextStyle(
                        color: verified ? const Color(0xFF4CD779) : _yellow,
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                verified
                    ? 'Your current account level is $level.'
                    : 'Complete Level 2 verification with two valid government '
                        'IDs and a video to unlock basic access.',
                style: const TextStyle(color: Colors.white70, height: 1.4),
              ),
              const SizedBox(height: 20),
              const Text(
                'Basic Access Features',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              for (final feature in features)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        verified ? Icons.check_circle : Icons.lock_outline,
                        color:
                            verified ? const Color(0xFF4CD779) : Colors.white38,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        feature,
                        style: TextStyle(
                          color: verified ? Colors.white70 : Colors.white38,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => setState(() => _step = -2),
                  icon: const Icon(Icons.folder_open_outlined),
                  label: const Text('View My Documents'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: _panelBorder),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _myDocuments(BuildContext context) {
    final currentLevel = _currentUserLevel(context);
    final nextLevel = _nextLevelFor(context);
    final pending = _hasPendingApplication(context);
    final nextSubmission = _record?.submissions[nextLevel];
    final rejected = nextSubmission?.status.toUpperCase() == 'FAILED';
    final rejectionRemarks = nextSubmission?.remarks.trim() ?? '';
    final canUploadNext = _recordLoaded && currentLevel < 5 && !pending;
    final canUploadBaseSlot = _recordLoaded && !_loading && _error == null;
    final lookupUnavailable = !_loading && _error != null;
    final placeholder =
        lookupUnavailable ? 'Status unavailable' : 'Checking status…';
    final cards = {
      for (final card in _cards.whereType<VerificationDocument>())
        card.slot: card,
    };
    final savedBusinessDocuments = [..._savedBusinessDocuments]..sort((a, b) {
      final levelOrder = a.targetLevel.compareTo(b.targetLevel);
      return levelOrder != 0 ? levelOrder : a.position.compareTo(b.position);
    });
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              _panelCard(
                children: [
                  _SectionTitle(
                    title: 'My Documents',
                    subtitle:
                        'Level $currentLevel verification status and saved files.',
                  ),
                  if (rejected) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Rejected',
                      style: TextStyle(
                        color: Colors.redAccent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (rejectionRemarks.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        rejectionRemarks,
                        key: const Key('verification-rejection-remarks'),
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  ],
                  const SizedBox(height: 10),
                  for (var slot = 1; slot <= 2; slot++)
                    for (final side in ['front', 'back'])
                    _documentStatusRow(
                      'Government ID $slot · ${side == 'front' ? 'Front' : 'Back'}',
                      _recordLoaded
                          ? cards[slot]?.idType?.label ?? 'Not uploaded'
                          : placeholder,
                      uploaded:
                          _recordLoaded && cards[slot]?.imageForSide(side) != null,
                      detail:
                          _recordLoaded
                              ? cards[slot]?.attachmentDetail ?? ''
                              : '',
                      status: cards[slot]?.status ?? '',
                      imageUrl: cards[slot]?.imageForSide(side)?.imageUrl ?? '',
                      checking: _loading,
                      unavailable: lookupUnavailable,
                      onRetry: lookupUnavailable ? _loadRecord : null,
                      onUpload:
                          canUploadBaseSlot &&
                                  (cards[slot]?.imageForSide(side) == null ||
                                      _isFailedVerificationStatus(
                                        cards[slot]?.status,
                                      ) || rejected)
                              ? () => _openRequirementStep(slot == 1 ? 1 : 3, 2)
                              : null,
                      highlighted:
                          widget.initialDocumentType ==
                          'identification_card_$slot',
                    ),
                  _documentStatusRow(
                    'Passport',
                    _recordLoaded ? 'Passport' : placeholder,
                    uploaded: _recordLoaded && _passport?.isUploaded == true,
                    detail:
                        _recordLoaded ? _passport?.attachmentDetail ?? '' : '',
                    status: _passport?.status ?? '',
                    imageUrl: _passport?.imageUrl ?? '',
                    checking: _loading,
                    unavailable: lookupUnavailable,
                    onRetry: lookupUnavailable ? _loadRecord : null,
                    onUpload:
                        canUploadBaseSlot &&
                                (_passport?.isUploaded != true ||
                                    _isFailedVerificationStatus(
                                      _passport?.status,
                                    ))
                            ? () => _openRequirementStep(6, 3)
                            : null,
                    highlighted: widget.initialDocumentType == 'passport',
                  ),
                  _documentStatusRow(
                    'Manual video',
                    _recordLoaded ? 'Identity video' : placeholder,
                    uploaded: _recordLoaded && _videoFileId.isNotEmpty,
                    status: _manualVideoStatus,
                    checking: _loading,
                    unavailable: lookupUnavailable,
                    onRetry: lookupUnavailable ? _loadRecord : null,
                    onUpload:
                        canUploadBaseSlot &&
                                (_videoFileId.isEmpty ||
                                    _isFailedVerificationStatus(
                                      _manualVideoStatus,
                                    ))
                            ? () => _openRequirementStep(5, 2)
                            : null,
                    highlighted: widget.initialDocumentType == 'video_selfie',
                  ),
                  if (_recordLoaded) ...[
                    for (final document in savedBusinessDocuments)
                      _documentStatusRow(
                        'Level ${document.targetLevel} · Business document ${document.position}',
                        document.documentType?.label ?? 'Document',
                        uploaded: document.fileId.isNotEmpty,
                        detail: document.attachmentDetail,
                        status: document.status,
                        imageUrl: document.imageUrl,
                        onUpload:
                            document.fileId.isNotEmpty ||
                                    document.targetLevel != nextLevel ||
                                    nextLevel < 4 ||
                                    !canUploadNext
                                ? null
                                : () => _openMissingRequirement(context, 7),
                      ),
                    if (currentLevel < 5 &&
                        nextLevel >= 4 &&
                        !savedBusinessDocuments.any(
                          (document) =>
                              document.targetLevel == nextLevel &&
                              document.fileId.isNotEmpty,
                        ))
                      _documentStatusRow(
                        'Level $nextLevel business document',
                        'One document is required (up to five allowed)',
                        uploaded: false,
                        onUpload:
                            canUploadNext
                                ? () => _openMissingRequirement(context, 7)
                                : null,
                      ),
                  ],
                ],
              ),
            ],
          ),
        ),
        if (_recordLoaded && currentLevel < 5)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: pending ? null : () => _startApplication(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _yellow,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(
                    pending
                        ? 'Level $nextLevel Application Under Review'
                        : rejected
                        ? 'Correct Level $nextLevel Application'
                        : 'Apply for Level Up · Level $nextLevel',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _documentStatusRow(
    String title,
    String type, {
    required bool uploaded,
    String detail = '',
    String status = '',
    String imageUrl = '',
    VoidCallback? onUpload,
    bool checking = false,
    bool unavailable = false,
    VoidCallback? onRetry,
    bool highlighted = false,
  }) {
    final rejected = _isFailedVerificationStatus(status);
    return ListTile(
      selected: highlighted,
      selectedTileColor: _yellow.withValues(alpha: 0.12),
      selectedColor: _yellow,
      shape:
          highlighted
              ? RoundedRectangleBorder(
                side: const BorderSide(color: _yellow, width: 1),
                borderRadius: BorderRadius.circular(9),
              )
              : null,
      onTap:
          uploaded && imageUrl.isNotEmpty
              ? () => _showDocumentImage(title, imageUrl)
              : null,
      contentPadding: EdgeInsets.zero,
      leading:
          uploaded && imageUrl.isNotEmpty
              ? ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.network(
                  imageUrl,
                  width: 44,
                  height: 44,
                  fit: BoxFit.cover,
                  errorBuilder:
                      (_, _, _) => Icon(
                        rejected ? Icons.cancel_outlined : Icons.check_circle,
                        color:
                            rejected
                                ? Colors.redAccent
                                : uploaded
                                ? const Color(0xFF4CD779)
                                : Colors.white54,
                      ),
                ),
              )
              : Icon(
                rejected
                    ? Icons.cancel_outlined
                    : uploaded
                    ? Icons.check_circle
                    : Icons.description_outlined,
                color:
                    rejected
                        ? Colors.redAccent
                        : uploaded
                        ? const Color(0xFF4CD779)
                        : Colors.white54,
              ),
      title: Text(
        title,
        style: TextStyle(
          color: highlighted ? _yellow : Colors.white,
          fontWeight: highlighted ? FontWeight.w700 : FontWeight.normal,
        ),
      ),
      subtitle: Text(
        [type, if (detail.isNotEmpty) detail].join(' · '),
        style: const TextStyle(color: Colors.white60),
      ),
      trailing:
          checking
              ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: _yellow,
                ),
              )
              : unavailable
              ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Unavailable',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  TextButton(onPressed: onRetry, child: const Text('Retry')),
                ],
              )
              : onUpload != null
              ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    rejected ? 'Rejected' : 'Missing',
                    style: TextStyle(
                      color: rejected ? Colors.redAccent : Colors.white54,
                      fontSize: 12,
                    ),
                  ),
                  TextButton(
                    onPressed: onUpload,
                    child: Text(uploaded ? 'Re-upload' : 'Upload'),
                  ),
                ],
              )
              : Text(
                uploaded ? _documentStatusLabel(status) : 'Missing',
                style: TextStyle(
                  color:
                      rejected
                          ? Colors.redAccent
                          : uploaded
                          ? const Color(0xFF4CD779)
                          : Colors.white54,
                  fontSize: 12,
                ),
              ),
    );
  }

  Future<void> _showDocumentImage(
    String title,
    String imageUrl,
  ) => showDialog<void>(
    context: context,
    builder:
        (context) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 600,
            height: 420,
            child: InteractiveViewer(
              child: Image.network(
                imageUrl,
                fit: BoxFit.contain,
                errorBuilder:
                    (_, _, _) => const Center(
                      child: Text(
                        'Unable to load image. Refresh My Documents and try again.',
                      ),
                    ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                await _loadRecord();
              },
              child: const Text('Refresh My Documents'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
  );

  String _documentStatusLabel(String status) {
    final normalized = status.trim().toLowerCase().replaceAll('_', ' ');
    if (normalized.isEmpty || normalized == 'not yet started') {
      return 'Uploaded';
    }
    if (normalized == 'failed') return 'Rejected';
    return '${normalized[0].toUpperCase()}${normalized.substring(1)}';
  }

  bool _isFailedVerificationStatus(String? status) =>
      status?.trim().toUpperCase() == 'FAILED';

  Widget _cardTypePicker(int slot) {
    final selected = slot == 1 ? _firstCardType : _secondCardType;
    return _panelCard(
      children: [
        _SectionTitle(
          title: slot == 1 ? 'Primary ID Type' : 'Secondary ID Type',
          subtitle: 'Select a Philippine government-issued ID.',
        ),
        const SizedBox(height: 12),
        RadioGroup<GovernmentIdType>(
          groupValue: selected,
          onChanged: (value) {
            if (value == null || (slot == 2 && value == _firstCardType)) return;
            setState(() {
              if (slot == 1) {
                if (_firstCardType != value) _resetCardUpload(0);
                _firstCardType = value;
              } else {
                if (_secondCardType != value) _resetCardUpload(1);
                _secondCardType = value;
              }
            });
          },
          child: Column(
            children: [
              for (final type in level2GovernmentIdTypes)
                RadioListTile<GovernmentIdType>(
                  value: type,
                  activeColor: _yellow,
                  title: Text(
                    type.label,
                    style: const TextStyle(color: Colors.white),
                  ),
                  subtitle:
                      slot == 2 && type == _firstCardType
                          ? const Text(
                            'Choose a different type for your second card',
                            style: TextStyle(color: Colors.orangeAccent),
                          )
                          : null,
                ),
            ],
          ),
        ),
      ],
    );
  }

  bool _cardReady(int index) =>
      _cards[index]?.isUploaded == true &&
      _cards[index]?.idType == (index == 0 ? _firstCardType : _secondCardType) &&
      _cards[index]?.attachmentDetail == _cardDetails[index].text.trim();

  bool _canUploadCardSide(VerificationDocument? card, String side) {
    if (_busy) return false;
    if (card?.imageForSide(side) == null) return true;
    if (card?.status.toUpperCase() == 'VERIFIED') return false;
    return _isFailedVerificationStatus(card?.status) ||
        (_record?.submissions.values.any(
          (submission) => submission.status.toUpperCase() == 'FAILED',
        ) ?? false);
  }

  Widget _cardUpload(int slot) {
    final type = slot == 1 ? _firstCardType : _secondCardType;
    final index = slot - 1;
    final card = _cards[index];
    return _panelCard(
      children: [
        _SectionTitle(
          title: slot == 1 ? 'Upload Primary ID' : 'Upload Secondary ID',
          subtitle: type?.label ?? '',
        ),
        const SizedBox(height: 10),
        const Text(
          'Upload clear photos of the front and back. Make sure all details are visible.',
          style: TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 14),
        _detailField(_cardDetails[index], 'ID Number'),
        for (final side in ['front', 'back']) ...[
          const SizedBox(height: 16),
          Text(side == 'front' ? 'Front' : 'Back',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _uploadButton(
            label: _uploadingDocument == '$slot:$side'
                ? 'Uploading $side...'
                : card?.imageForSide(side) != null
                ? 'Replace $side photo'
                : 'Take $side photo or choose from gallery',
            onPressed: _canUploadCardSide(card, side) ? () => _uploadCard(slot, side) : null,
          ),
          if (_uploadingDocument == '$slot:$side') ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: _cardUploadProgress['$slot:$side'], color: _yellow),
          ],
          if (_cardPhotoFiles[index][side] != null ||
              card?.imageForSide(side)?.imageUrl.isNotEmpty == true) ...[
            const SizedBox(height: 12),
            _verificationImagePreview(
              localFile: _cardPhotoFiles[index][side],
              imageUrl: card?.imageForSide(side)?.imageUrl ?? '',
            ),
          ],
          const SizedBox(height: 8),
          if (card?.imageForSide(side) != null)
            _SavedBadge(label: '$side photo saved')
          else
            Text('Missing $side photo', style: const TextStyle(color: Colors.white60)),
          if (_cardUploadErrors['$slot:$side'] != null) ...[
            const SizedBox(height: 8),
            Text(_cardUploadErrors['$slot:$side']!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
          ],
        ],
      ],
    );
  }

  Widget _videoStep() => _panelCard(
    children: [
      const _SectionTitle(
        title: 'Manual Video Verification',
        subtitle: 'Record a short video for identity review.',
      ),
      const SizedBox(height: 12),
      for (final instruction in const [
        'Show your face clearly',
        'Follow the on-screen instructions',
        'Be in a well-lit area',
        'Video should be 10–30 seconds',
      ])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              const Icon(Icons.check_circle, color: _yellow, size: 19),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  instruction,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 14),
      _uploadButton(
        label: _videoFileId.isEmpty ? 'Record Video' : 'Record Video Again',
        onPressed: _busy ? null : _recordVideo,
        icon: Icons.videocam_outlined,
      ),
      if (_videoFileId.isNotEmpty) ...[
        const SizedBox(height: 10),
        const _SavedBadge(label: 'Video uploaded for review'),
        const SizedBox(height: 12),
        _primaryButton(
          _returnToDocuments ? 'Save and Return' : 'Next',
          _busy ? null : _next,
        ),
      ],
    ],
  );

  Widget _passportStep() => _panelCard(
    children: [
      const _SectionTitle(
        title: 'Passport Card',
        subtitle: 'Level 3 requires an additional passport photo.',
      ),
      const SizedBox(height: 12),
      const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.badge_outlined, color: _yellow),
        title: Text('Passport', style: TextStyle(color: Colors.white)),
        subtitle: Text(
          'Document type is set to Passport',
          style: TextStyle(color: Colors.white60),
        ),
      ),
      _detailField(
        _passportDetail,
        'Passport Number',
        onChanged: () {
          _passport = null;
          _passportPhotoFile = null;
          _uploadError = null;
        },
      ),
      const SizedBox(height: 12),
      _uploadButton(
        label:
            _busy && _uploadingDocument == 'Passport photo'
                ? 'Uploading photo...'
                : _passport?.isUploaded == true
                ? 'Replace Passport Photo'
                : 'Take a Photo or Choose from Gallery',
        onPressed: _busy ? null : _uploadPassport,
      ),
      if (_busy && _uploadingDocument == 'Passport photo') ...[
        const SizedBox(height: 10),
        const LinearProgressIndicator(color: _yellow),
        const SizedBox(height: 4),
        const Text(
          'Uploading your photo. Save and Return will be available when it is saved.',
          style: TextStyle(color: Colors.white60, fontSize: 12),
        ),
      ],
      if (_passportPhotoFile != null ||
          _passport?.imageUrl.trim().isNotEmpty == true) ...[
        const SizedBox(height: 12),
        _verificationImagePreview(
          localFile: _passportPhotoFile,
          imageUrl: _passport?.imageUrl ?? '',
        ),
      ],
      if (_uploadError != null && _step == 6) ...[
        const SizedBox(height: 8),
        Text(
          _uploadError!,
          style: const TextStyle(color: Colors.redAccent, fontSize: 12),
        ),
      ],
      if (_passport?.isUploaded == true) ...[
        const SizedBox(height: 10),
        const _SavedBadge(label: 'Passport photo and number saved'),
        const SizedBox(height: 12),
        _primaryButton(
          _returnToDocuments ? 'Save and Return' : 'Next',
          _busy ? null : _next,
        ),
      ],
    ],
  );

  Widget _businessDocumentsStep() => _panelCard(
    children: [
      const _SectionTitle(
        title: 'Business Documents',
        subtitle: 'Add one required document. You can add up to five.',
      ),
      const SizedBox(height: 12),
      for (var index = 0; index < _businessDocuments.length; index++)
        _businessDocumentCard(index),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed:
            _businessDocuments.length >= 5 || _busy
                ? null
                : () => setState(
                  () => _businessDocuments.add(_BusinessAttachmentDraft()),
                ),
        icon: const Icon(Icons.add),
        label: Text(
          _businessDocuments.length >= 5
              ? 'Maximum of five documents'
              : 'Add another document',
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: _yellow),
        ),
      ),
      if (_hasRequiredBusinessDocuments) ...[
        const SizedBox(height: 12),
        _primaryButton(
          _returnToDocuments ? 'Save and Return' : 'Next',
          _busy ? null : _next,
        ),
      ],
    ],
  );

  Widget _businessDocumentCard(int index) {
    final draft = _businessDocuments[index];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1215),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: _panelBorder),
      ),
      child: Column(
        children: [
          DropdownButtonFormField<BusinessDocumentType>(
            initialValue: draft.documentType,
            dropdownColor: _panel,
            decoration: const InputDecoration(
              labelText: 'Document Type',
              labelStyle: TextStyle(color: Colors.white70),
            ),
            items:
                BusinessDocumentType.values
                    .map(
                      (type) => DropdownMenuItem(
                        value: type,
                        child: Text(type.label),
                      ),
                    )
                    .toList(),
            onChanged:
                (value) => setState(() {
                  draft.documentType = value;
                  _invalidateBusinessDraft(draft);
                }),
          ),
          if (index > 0)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _busy ? null : () => _removeBusinessDocument(index),
                icon: const Icon(Icons.remove_circle_outline),
                label: const Text('Remove document'),
                style: TextButton.styleFrom(foregroundColor: Colors.white70),
              ),
            ),
          const SizedBox(height: 8),
          _detailField(
            draft.detail,
            'Attachment Detail',
            onChanged: () => _invalidateBusinessDraft(draft),
          ),
          const SizedBox(height: 8),
          _uploadButton(
            label:
                draft.attachment?.fileId.isNotEmpty == true
                    ? 'Replace Document Photo'
                    : 'Upload Document Photo',
            onPressed: _busy ? null : () => _uploadBusinessDocument(index),
          ),
          if (draft.attachment?.fileId.isNotEmpty == true)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: _SavedBadge(label: 'Document saved'),
            ),
        ],
      ),
    );
  }

  void _resetCardUpload(int index) {
    _cards[index] = null;
    _cardPhotoFiles[index].clear();
    _uploadError = null;
    _cardDetails[index].clear();
  }

  void _invalidateBusinessDraft(_BusinessAttachmentDraft draft) {
    final previous = draft.attachment;
    if (previous != null) {
      _savedBusinessDocuments =
          _savedBusinessDocuments
              .where((item) => item.id != previous.id)
              .toList();
    }
    draft.attachment = null;
  }

  Future<void> _removeBusinessDocument(int index) async {
    if (index <= 0 || index >= _businessDocuments.length || _busy) return;
    final draft = _businessDocuments[index];
    final attachment = draft.attachment;
    if (attachment != null && attachment.id.isNotEmpty) {
      setState(() => _busy = true);
      try {
        await _repository.deleteBusinessDocument(attachment.id);
        if (!mounted) return;
        _savedBusinessDocuments =
            _savedBusinessDocuments
                .where((item) => item.id != attachment.id)
                .map(
                  (item) =>
                      item.targetLevel == attachment.targetLevel &&
                              item.position > attachment.position
                          ? item.copyWith(position: item.position - 1)
                          : item,
                )
                .toList();
      } catch (_) {
        _message('Unable to remove this document. Please try again.');
        return;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    if (!mounted) return;
    setState(() {
      draft.dispose();
      _businessDocuments.removeAt(index);
    });
  }

  Widget _reviewStep() => _panelCard(
    children: [
      _SectionTitle(
        title: 'Review & Submit Level $_targetLevel',
        subtitle: 'Check your information before submitting.',
      ),
      const SizedBox(height: 12),
      for (var index = 0; index < 2; index++)
        _reviewLine('Card ${index + 1}', _cardSummary(index)),
      _reviewLine(
        'Manual Video',
        _videoFileId.isEmpty ? 'Not uploaded' : 'Recorded and uploaded',
      ),
      if (_targetLevel >= 3)
        _reviewLine(
          'Passport',
          _passport?.isUploaded == true
              ? 'Passport · ${_passportDetail.text}'
              : 'Not uploaded',
        ),
      if (_targetLevel >= 4)
        for (var index = 0; index < _businessDocuments.length; index++)
          _reviewLine(
            'Business Document ${index + 1}',
            _businessSummary(_businessDocuments[index]),
          ),
      const SizedBox(height: 12),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: _attested,
        activeColor: _yellow,
        checkColor: Colors.black,
        title: const Text(
          'I confirm all information and documents are true and correct.',
          style: TextStyle(color: Colors.white, fontSize: 13),
        ),
        onChanged: (value) => setState(() => _attested = value ?? false),
      ),
      const SizedBox(height: 10),
      _primaryButton(
        'Submit Level $_targetLevel Verification',
        _attested && _allRequiredDocumentsPresent && !_busy ? _submit : null,
      ),
    ],
  );

  String _cardSummary(int index) {
    final type = index == 0 ? _firstCardType : _secondCardType;
    final card = _cards[index];
    final sides = [
      for (final side in ['front', 'back'])
        '$side ${card?.imageForSide(side) != null ? 'saved' : 'missing'}',
    ].join(', ');
    return '${type?.label ?? card?.idType?.label ?? 'Government ID'} · ${_cardDetails[index].text} · $sides';
  }

  String _businessSummary(_BusinessAttachmentDraft draft) {
    if (draft.attachment?.fileId.isNotEmpty != true) return 'Not uploaded';
    return '${draft.documentType?.label ?? 'Document'} · ${draft.detail.text}';
  }

  Widget _reviewLine(String title, String subtitle) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.description_outlined, color: _yellow),
    title: Text(title, style: const TextStyle(color: Colors.white)),
    subtitle: Text(subtitle, style: const TextStyle(color: Colors.white60)),
    trailing: IconButton(
      onPressed: _back,
      icon: const Icon(Icons.edit_outlined, color: Colors.white70),
    ),
  );

  Widget _submittingView() => const Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.send_rounded, color: _yellow, size: 74),
        SizedBox(height: 18),
        Text(
          'Submitting Your Verification',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        SizedBox(height: 10),
        CircularProgressIndicator(color: _yellow),
      ],
    ),
  );

  Widget _underReviewView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.schedule_rounded, color: _yellow, size: 82),
          const SizedBox(height: 18),
          const Text(
            'Verification Under Review',
            style: TextStyle(
              color: Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Your Level $_targetLevel verification has been submitted successfully. We will notify you when the review is complete.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, height: 1.4),
          ),
          const SizedBox(height: 22),
          OutlinedButton(
            onPressed: () => setState(() => _step = -1),
            child: const Text('Back to Verification Center'),
          ),
        ],
      ),
    ),
  );

  Widget _panelCard({required List<Widget> children}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: _panel,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _panelBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );

  Widget _detailField(
    TextEditingController controller,
    String label, {
    VoidCallback? onChanged,
  }) => TextField(
    controller: controller,
    style: const TextStyle(color: Colors.white),
    decoration: InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.white70),
      enabledBorder: const OutlineInputBorder(
        borderSide: BorderSide(color: _panelBorder),
      ),
      focusedBorder: const OutlineInputBorder(
        borderSide: BorderSide(color: _yellow),
      ),
    ),
    onChanged: (_) => setState(() => onChanged?.call()),
  );

  Widget _verificationImagePreview({
    required File? localFile,
    required String imageUrl,
  }) {
    Widget image;
    if (localFile != null) {
      image = Image.file(
        localFile,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _remotePreviewOrPlaceholder(imageUrl),
      );
    } else if (imageUrl.trim().isNotEmpty) {
      image = Image.network(
        imageUrl,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => _remotePreviewOrPlaceholder(imageUrl),
      );
    } else {
      image = _remotePreviewOrPlaceholder(imageUrl);
    }
    return Container(
      height: 180,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF0D1215),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: _panelBorder),
      ),
      child: image,
    );
  }

  Widget _remotePreviewOrPlaceholder(String imageUrl) {
    if (imageUrl.trim().isNotEmpty) {
      return const Center(
        child: Text(
          'Preview unavailable. The saved document remains attached.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white54),
        ),
      );
    }
    return const Center(
      child: Text(
        'Could not preview this photo.',
        style: TextStyle(color: Colors.white54),
      ),
    );
  }

  Widget _uploadButton({
    required String label,
    required VoidCallback? onPressed,
    IconData icon = Icons.camera_alt_outlined,
  }) => SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(48),
        side: const BorderSide(color: Color(0xFF667177)),
      ),
    ),
  );

  Widget _primaryButton(String label, VoidCallback? onPressed) => SizedBox(
    width: double.infinity,
    height: 52,
    child: ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: _yellow,
        foregroundColor: Colors.black,
        disabledBackgroundColor: const Color(0xFF4A4E51),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
      child:
          _busy
              ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.black,
                ),
              )
              : Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
    ),
  );
}

class _BusinessAttachmentDraft {
  final TextEditingController detail = TextEditingController();
  BusinessDocumentType? documentType;
  VerificationAttachment? attachment;

  void dispose() => detail.dispose();
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        subtitle,
        style: const TextStyle(color: Colors.white70, height: 1.35),
      ),
    ],
  );
}

class _SavedBadge extends StatelessWidget {
  const _SavedBadge({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(Icons.check_circle, color: Color(0xFF39C967), size: 18),
      const SizedBox(width: 8),
      Text(label, style: const TextStyle(color: Colors.white70)),
    ],
  );
}
